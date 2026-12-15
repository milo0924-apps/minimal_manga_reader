import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/network/web_proxy.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/reader_settings.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';
import 'nhentai_source.dart';

/// Dark Manga source adapter for 紳士漫畫 (`https://www.wnacg.com`).
class WnacgSource extends MangaSource {
  WnacgSource({
    String baseUrl = AppConstants.defaultWnacgBaseUrl,
    Dio? dio,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _dio = dio ??
            WebProxy.createDio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 20),
                responseType: ResponseType.plain,
                headers: const {
                  'User-Agent': AppConstants.mobileUserAgent,
                  'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
                },
              ),
            );

  String _baseUrl;
  final Dio _dio;

  @override
  String get id => 'wnacg';

  @override
  String get name => '紳士漫畫 (WNACG)';

  @override
  AppContentMode get contentMode => AppContentMode.darkManga;

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) => _baseUrl = _normalizeBaseUrl(value);

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Referer': '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'create_time_DESC', label: '最新更新'),
          SourceFilterOption(key: 'cate-1', label: '同人誌·漢化'),
          SourceFilterOption(key: 'cate-9', label: '單行本·漢化'),
          SourceFilterOption(key: 'cate-10', label: '雜誌短篇·漢化'),
        ],
        // Pin 畫師 (Artist), 社團 (Group), and 無修正 (Uncensored) at the very top.
        genreOptions: [
          SourceFilterOption(key: 'artist', label: '畫師'),
          SourceFilterOption(key: 'group', label: '社團'),
          SourceFilterOption(key: 'uncensored', label: '無修正'),
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: 'cate-1', label: '同人誌·漢化'),
          SourceFilterOption(key: 'cate-9', label: '單行本·漢化'),
          SourceFilterOption(key: 'cate-10', label: '雜誌短篇·漢化'),
          SourceFilterOption(key: 'cate-5', label: '同人誌'),
          SourceFilterOption(key: 'cate-6', label: '單行本'),
          SourceFilterOption(key: 'cate-2', label: 'CG畫集'),
          SourceFilterOption(key: 'cate-22', label: '3D漫畫'),
          SourceFilterOption(key: 'cate-3', label: 'Cosplay'),
        ],
        initialSortKey: 'create_time_DESC',
        initialGenreKey: '',
        showFiltersDuringSearch: true,
      );

  Map<String, String> get _htmlHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
        'Referer': '$_baseUrl/',
      };

  Future<String> _getHtml(String url) async {
    final resp = await _dio.get<String>(
      url,
      options: Options(headers: _htmlHeaders, responseType: ResponseType.plain),
    );
    return resp.data ?? '';
  }

  /// Builds search query terms for wnacg, combining both Chinese `無修正` and
  /// English `uncensored` whenever the uncensored filter or keyword is used.
  static List<String> buildSearchTerms(
    String keyword, {
    SourceBrowseFilter filter = const SourceBrowseFilter(),
  }) {
    final trimmed = keyword.trim();
    final isUncensoredFilter = filter.genreKey == 'uncensored';
    final uncensoredPattern = RegExp(
      r'(無修正|无修正|無碼|无码|uncensored|uncersored)',
      caseSensitive: false,
    );

    if (trimmed.isEmpty) {
      if (isUncensoredFilter) {
        return const ['無修正', 'uncensored'];
      }
      return const [];
    }

    if (isUncensoredFilter || uncensoredPattern.hasMatch(trimmed)) {
      final base = trimmed
          .replaceAll(uncensoredPattern, ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (base.isEmpty) {
        return const ['無修正', 'uncensored'];
      }
      return ['$base 無修正', '$base uncensored'];
    }

    return [trimmed];
  }

  Future<List<Manga>> _searchSingleTerm(String term, {required int page}) async {
    final encoded = Uri.encodeQueryComponent(term);
    final url =
        '$_baseUrl/search/?q=$encoded&f=_all&s=create_time_DESC&syn=yes&p=$page';
    final html = await _getHtml(url);
    var items = parseAlbumListHtml(html, baseUrl: _baseUrl);

    if (items.isEmpty) {
      final tagUrl =
          '$_baseUrl/albums-index-page-$page-tag-${Uri.encodeComponent(term)}.html';
      try {
        final tagHtml = await _getHtml(tagUrl);
        items = parseAlbumListHtml(tagHtml, baseUrl: _baseUrl);
      } catch (_) {
        // Ignore tag fallback error when search simply had no matches.
      }
    }
    return items;
  }

  /// Interleaves and deduplicates multiple result lists by album ID so both
  /// Chinese (`無修正`) and English (`uncensored`) matches appear together.
  static List<Manga> mergeUniqueAlbums(List<List<Manga>> batches) {
    final merged = <Manga>[];
    final seen = <String>{};
    var maxLen = 0;
    for (final b in batches) {
      if (b.length > maxLen) maxLen = b.length;
    }
    for (var i = 0; i < maxLen; i++) {
      for (final batch in batches) {
        if (i < batch.length) {
          final item = batch[i];
          if (seen.add(item.id)) {
            merged.add(item);
          }
        }
      }
    }
    return merged;
  }

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    if (filter.genreKey == 'uncensored') {
      final terms = buildSearchTerms('', filter: filter);
      final batches = await Future.wait(
        terms.map((t) async {
          try {
            return await _searchSingleTerm(t, page: page);
          } catch (_) {
            return const <Manga>[];
          }
        }),
      );
      return mergeUniqueAlbums(batches);
    }

    String cate = '';
    if (filter.genreKey.startsWith('cate-')) {
      cate = filter.genreKey;
    } else if (filter.sortKey.startsWith('cate-')) {
      cate = filter.sortKey;
    }

    final String url;
    if (cate.isNotEmpty) {
      url = page <= 1
          ? '$_baseUrl/albums-index-$cate.html'
          : '$_baseUrl/albums-index-page-$page-$cate.html';
    } else {
      url = page <= 1
          ? '$_baseUrl/albums.html'
          : '$_baseUrl/albums-index-page-$page.html';
    }

    final html = await _getHtml(url);
    return parseAlbumListHtml(html, baseUrl: _baseUrl);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) {
    return searchMangaWithFilter(keyword, page: page);
  }

  @override
  Future<List<Manga>> searchMangaWithFilter(
    String keyword, {
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(filter: filter, page: page);
    }

    final terms = buildSearchTerms(trimmed, filter: filter);
    List<Manga> items;
    if (terms.length == 1) {
      items = await _searchSingleTerm(terms.first, page: page);
    } else {
      Object? primaryError;
      final batches = await Future.wait<List<Manga>>(
        List.generate(terms.length, (i) async {
          try {
            return await _searchSingleTerm(terms[i], page: page);
          } catch (e) {
            if (i == 0) primaryError = e;
            return const <Manga>[];
          }
        }),
      );
      items = mergeUniqueAlbums(batches);
      if (items.isEmpty && primaryError != null) {
        throw primaryError!;
      }
    }

    if (filter.genreKey == 'artist' || filter.genreKey == 'group') {
      items = prioritizeByCredit(
        items,
        keyword: trimmed,
        matchGroup: filter.genreKey == 'group',
      );
    }
    return items;
  }

  /// Prioritizes albums whose title `[社團 (畫師)]` header matches [keyword]
  /// when the user specifically selects `畫師` or `社團` search mode.
  static List<Manga> prioritizeByCredit(
    List<Manga> items, {
    required String keyword,
    required bool matchGroup,
  }) {
    final q = keyword.trim().toLowerCase();
    if (q.isEmpty || items.length <= 1) return items;

    final primary = <Manga>[];
    final secondary = <Manga>[];
    for (final item in items) {
      final credits = NhentaiSource.parseTitleCredits(item.title);
      final target = (matchGroup ? credits.group : credits.artist) ?? '';
      final fallback = item.author;
      final matched = target.toLowerCase().contains(q) ||
          (target.isEmpty && fallback.toLowerCase().contains(q));
      if (matched) {
        primary.add(item);
      } else {
        secondary.add(item);
      }
    }
    return [...primary, ...secondary];
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final aid = extractAlbumId(url);
    final detailUrl = '$_baseUrl/photos-index-aid-$aid.html';
    final html = await _getHtml(detailUrl);
    return parseAlbumDetailHtml(html, url: detailUrl, baseUrl: _baseUrl);
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final aid = extractAlbumId(url);
    final detailUrl = '$_baseUrl/photos-index-aid-$aid.html';
    final html = await _getHtml(detailUrl);

    // 1. Check if this work is a multi-chapter series / collection (`合集`, #dv-ch-list).
    final initialChapters = parseSeriesChaptersHtml(html, baseUrl: _baseUrl);
    if (initialChapters.isNotEmpty) {
      final chapters = List<Chapter>.from(initialChapters);
      final seenIds = chapters.map((c) => c.id).toSet();

      final moreMeta = parseSeriesPaginationMeta(html);
      if (moreMeta != null && moreMeta.total > chapters.length) {
        final sid = moreMeta.sid.isNotEmpty ? moreMeta.sid : aid;
        final totalPages =
            ((moreMeta.total + moreMeta.limit - 1) ~/ moreMeta.limit).clamp(1, 30);
        for (var p = 2; p <= totalPages; p++) {
          try {
            final apiUrl =
                '$_baseUrl/?ctl=photos&act=chapters&sid=$sid&page=$p&order=asc';
            final raw = await _getHtml(apiUrl);
            final decoded = jsonDecode(raw);
            if (decoded is Map) {
              final nextBatch = parseSeriesChaptersJson(
                Map<String, dynamic>.from(decoded),
                baseUrl: _baseUrl,
                startIndex: chapters.length,
              );
              if (nextBatch.isEmpty) break;
              for (final ch in nextBatch) {
                if (seenIds.add(ch.id)) {
                  chapters.add(ch);
                }
              }
            }
          } catch (_) {
            break;
          }
        }
      }
      return chapters;
    }

    // 2. Standard single-volume gallery.
    final detail = parseAlbumDetailHtml(html, url: detailUrl, baseUrl: _baseUrl);
    return [
      Chapter(
        id: 'wnacg_$aid',
        title: detail.latestChapterTitle?.isNotEmpty == true
            ? detail.latestChapterTitle!
            : '全一冊',
        url: '$_baseUrl/photos-gallery-aid-$aid.html',
        index: 0,
        publishedAt: detail.lastUpdatedAt,
      ),
    ];
  }

  /// Parses multi-chapter series `<ul id="dv-ch-list">` items rendered on wnacg
  /// collection/series detail pages (e.g. `合集` with 15+ episodes).
  static List<Chapter> parseSeriesChaptersHtml(
    String html, {
    required String baseUrl,
  }) {
    final listMatch = RegExp(
      r'<ul[^>]*id="dv-ch-list"[^>]*>([\s\S]*?)</ul>',
      caseSensitive: false,
    ).firstMatch(html);
    if (listMatch == null) return const [];

    final ulBody = listMatch.group(1) ?? '';
    final liRegex = RegExp(
      r'<li[^>]*data-chid="(\d+)"[^>]*>([\s\S]*?)</li>',
      caseSensitive: false,
    );

    final chapters = <Chapter>[];
    final seen = <String>{};
    var idx = 0;

    for (final m in liRegex.allMatches(ulBody)) {
      final chid = m.group(1)!;
      if (!seen.add(chid)) continue;
      final inner = m.group(2) ?? '';

      final spanMatch = RegExp(r'<span[^>]*>([\s\S]*?)</span>', caseSensitive: false)
          .firstMatch(inner);
      final shortLabel = spanMatch != null ? _stripHtml(spanMatch.group(1)!) : '';

      final titleAttr = RegExp(r'title="([^"]+)"', caseSensitive: false)
          .firstMatch(inner);
      final fullAttr = titleAttr != null ? _decodeHtmlEntities(titleAttr.group(1)!) : '';

      final label = _formatSeriesChapterTitle(
        shortLabel: shortLabel,
        fullTitle: fullAttr,
        fallbackIndex: idx + 1,
      );

      chapters.add(
        Chapter(
          id: 'wnacg_ch_$chid',
          title: label,
          url: '$baseUrl/photos-gallery-aid-$chid.html',
          index: idx++,
        ),
      );
    }
    return chapters;
  }

  /// Parses pagination metadata from `<div id="dv-ch-more" data-sid="..." data-total="..." data-limit="...">`.
  static ({String sid, int total, int limit})? parseSeriesPaginationMeta(
    String html,
  ) {
    final divMatch = RegExp(
      r'<div[^>]*id="dv-ch-more"[^>]*>',
      caseSensitive: false,
    ).firstMatch(html);
    if (divMatch == null) return null;
    final tag = divMatch.group(0)!;
    final sid = RegExp(r'data-sid="(\d+)"').firstMatch(tag)?.group(1) ?? '';
    final total =
        int.tryParse(RegExp(r'data-total="(\d+)"').firstMatch(tag)?.group(1) ?? '') ??
            0;
    final limit =
        int.tryParse(RegExp(r'data-limit="(\d+)"').firstMatch(tag)?.group(1) ?? '') ??
            12;
    if (total <= 0) return null;
    return (sid: sid, total: total, limit: limit > 0 ? limit : 12);
  }

  /// Parses JSON returned by `/?ctl=photos&act=chapters&sid={sid}&page={p}&order=asc`.
  static List<Chapter> parseSeriesChaptersJson(
    Map<String, dynamic> json, {
    required String baseUrl,
    int startIndex = 0,
  }) {
    if (json['code'] != 0) return const [];
    final rawList = json['list'] as List<dynamic>? ?? const [];
    final chapters = <Chapter>[];
    for (var i = 0; i < rawList.length; i++) {
      final entry = rawList[i];
      if (entry is! Map) continue;
      final chid = '${entry['id'] ?? ''}'.trim();
      if (chid.isEmpty) continue;
      final epNum = entry['idx'] ?? (startIndex + i + 1);
      final rawName = (entry['name'] ?? '').toString().trim();
      final label = _formatSeriesChapterTitle(
        shortLabel: '第 $epNum 話',
        fullTitle: rawName,
        fallbackIndex: startIndex + i + 1,
      );
      chapters.add(
        Chapter(
          id: 'wnacg_ch_$chid',
          title: label,
          url: '$baseUrl/photos-gallery-aid-$chid.html',
          index: startIndex + i,
        ),
      );
    }
    return chapters;
  }

  static String _formatSeriesChapterTitle({
    required String shortLabel,
    required String fullTitle,
    required int fallbackIndex,
  }) {
    final prefix = shortLabel.isNotEmpty ? shortLabel : '第 $fallbackIndex 話';
    if (fullTitle.isEmpty) return prefix;

    // Extract inner title from `第1話《[社團 (畫師)] 副標題 [翻譯]》` if present.
    var sub = fullTitle;
    final bookQuote = RegExp(r'《([\s\S]+?)》').firstMatch(sub);
    if (bookQuote != null) {
      sub = bookQuote.group(1)!.trim();
    }
    // Strip leading `[社團 (畫師)]` & trailing `[中國翻譯]` tags for cleaner chapter labels.
    sub = sub
        .replaceFirst(RegExp(r'^(?:\[[^\]]+\]\s*)+'), '')
        .replaceAll(RegExp(r'\s*\[[^\]]+\]\s*$'), '')
        .trim();
    if (sub.isEmpty) return prefix;
    return '$prefix $sub';
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final aid = extractAlbumId(chapterUrl);
    final galleryUrl = '$_baseUrl/photos-gallery-aid-$aid.html';
    final payload = await _getHtml(galleryUrl);
    return parseGalleryImagesPayload(
      payload,
      headers: imageHeaders,
      baseUrl: _baseUrl,
    );
  }

  static String extractAlbumId(String url) {
    final m = RegExp(r'aid-(\d+)').firstMatch(url) ??
        RegExp(r'(\d+)').firstMatch(url);
    if (m != null) return m.group(1)!;
    throw FormatException('無法從網址解析紳士漫畫作品 ID：$url');
  }

  /// Normalizes wnacg image URLs, including quirky `////t4.qy0.ru/...` and escaped `\/`.
  static String normalizeImageUrl(String raw, {required String baseUrl}) {
    var cleaned = raw.trim().replaceAll(r'\/', '/');
    if (cleaned.isEmpty) return '';
    if (cleaned.startsWith('http://') || cleaned.startsWith('https://')) {
      return cleaned;
    }
    if (cleaned.startsWith('//')) {
      return cleaned.replaceFirst(RegExp(r'^/+'), 'https://');
    }
    if (cleaned.startsWith('/')) {
      return '$baseUrl$cleaned';
    }
    return '$baseUrl/$cleaned';
  }

  /// Parses album cards from both desktop (`gallary_item`) and mobile (`cate-*` / `ImgA`) HTML.
  static List<Manga> parseAlbumListHtml(
    String html, {
    required String baseUrl,
  }) {
    final results = <Manga>[];
    final seen = <String>{};

    final liRegex = RegExp(
      r'<li[^>]*>([\s\S]*?)</li>',
      caseSensitive: false,
    );

    for (final match in liRegex.allMatches(html)) {
      final block = match.group(1) ?? '';
      final linkMatch = RegExp(
        r'href="([^"]*photos-index-aid-(\d+)\.html[^"]*)"',
        caseSensitive: false,
      ).firstMatch(block);
      if (linkMatch == null) continue;

      final aid = linkMatch.group(2)!;
      if (!seen.add(aid)) continue;

      final href = linkMatch.group(1)!;
      final detailUrl = href.startsWith('http')
          ? href
          : '$baseUrl${href.startsWith('/') ? href : '/$href'}';

      final imgMatch = RegExp(
        r'<img[^>]+(?:data-original|data-src|src)="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(block);
      final coverUrl = imgMatch != null
          ? normalizeImageUrl(imgMatch.group(1)!, baseUrl: baseUrl)
          : '';

      String title = '';
      // 1. Desktop title attr: <div class="title"><a title="...">
      final titleAttr = RegExp(
        r'<div[^>]*class="[^"]*title[^"]*"[^>]*>[\s\S]*?<a[^>]*title="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(block);
      if (titleAttr != null) {
        title = _decodeHtmlEntities(titleAttr.group(1)!);
      }
      // 2. Mobile browse title: <a class="txtA">...</a>
      if (title.isEmpty) {
        final txtA = RegExp(
          r'<a[^>]*class="[^"]*txtA[^"]*"[^>]*>([\s\S]*?)</a>',
          caseSensitive: false,
        ).firstMatch(block);
        if (txtA != null) {
          title = _stripHtml(txtA.group(1)!);
        }
      }
      // 3. Desktop title inner text
      if (title.isEmpty) {
        final titleInner = RegExp(
          r'<div[^>]*class="[^"]*title[^"]*"[^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)</a>',
          caseSensitive: false,
        ).firstMatch(block);
        if (titleInner != null) {
          title = _stripHtml(titleInner.group(1)!);
        }
      }
      // 4. Mobile search title overlay inside <a class="ImgA">...<span>TITLE</span></a>
      if (title.isEmpty) {
        final spanOverlay = RegExp(
          r'<a[^>]*class="[^"]*ImgA[^"]*"[^>]*>[\s\S]*?<span[^>]*>([\s\S]*?)</span>',
          caseSensitive: false,
        ).firstMatch(block);
        if (spanOverlay != null) {
          title = _stripHtml(spanOverlay.group(1)!);
        }
      }
      // 5. Fallback to img alt/title
      if (title.isEmpty) {
        final altMatch = RegExp(r'(?:alt|title)="([^"]+)"', caseSensitive: false)
            .firstMatch(block);
        title = altMatch != null ? _decodeHtmlEntities(altMatch.group(1)!) : '作品 #$aid';
      }

      final infoMatch = RegExp(
            r'<div[^>]*class="[^"]*info_col[^"]*"[^>]*>([\s\S]*?)</div>',
            caseSensitive: false,
          ).firstMatch(block) ??
          RegExp(
            r'<span[^>]*class="[^"]*info[^"]*"[^>]*>([\s\S]*?)</span>',
            caseSensitive: false,
          ).firstMatch(block);
      final infoText = infoMatch != null ? _stripHtml(infoMatch.group(1)!) : _stripHtml(block);

      final pagesMatch = RegExp(r'(\d+)\s*(?:張圖片|张图片|P|頁|页)').firstMatch(infoText);
      final pageCount = pagesMatch?.group(1);
      final dateMatch = RegExp(r'(\d{4}[-/]\d{1,2}[-/]\d{1,2})').firstMatch(infoText);
      final updatedDate = dateMatch != null
          ? ChapterClassifier.normalizeDate(dateMatch.group(1))
          : null;

      final credits = NhentaiSource.parseTitleCredits(title);
      final authorParts = <String>[];
      if (credits.group != null) authorParts.add('社團：${credits.group}');
      if (credits.artist != null) authorParts.add('畫師：${credits.artist}');

      results.add(
        Manga(
          id: aid,
          sourceId: 'wnacg',
          title: title,
          url: detailUrl,
          coverUrl: coverUrl,
          author: authorParts.isNotEmpty ? authorParts.join(' · ') : '紳士漫畫',
          status: pageCount != null ? '$pageCount 頁' : '單本',
          latestChapterTitle: pageCount != null ? '全一冊（$pageCount 頁）' : '全一冊',
          lastUpdatedAt: updatedDate,
          contentMode: AppContentMode.darkManga,
        ),
      );
    }

    return results;
  }

  /// Parses album detail HTML from both desktop (`uwthumb`/`h2`/`tagshow`)
  /// and mobile (`id="Cover"`/`dv-tag`) pages at `/photos-index-aid-{aid}.html`.
  static Manga parseAlbumDetailHtml(
    String html, {
    required String url,
    required String baseUrl,
  }) {
    final aid = extractAlbumId(url);

    // Cover: desktop uwthumb OR mobile id="Cover"
    final coverMatch = RegExp(
          r'class="[^"]*uwthumb[^"]*"[\s\S]*?<img[^>]+src="([^"]+)"',
          caseSensitive: false,
        ).firstMatch(html) ??
        RegExp(
          r'id="Cover"[\s\S]*?<img[^>]+src="([^"]+)"',
          caseSensitive: false,
        ).firstMatch(html);
    final coverUrl = coverMatch != null
        ? normalizeImageUrl(coverMatch.group(1)!, baseUrl: baseUrl)
        : '';

    // Title: desktop <h2> OR mobile Cover img title OR <title>
    String title = '';
    final h2Match = RegExp(r'<h2[^>]*>([\s\S]*?)</h2>', caseSensitive: false)
        .firstMatch(html);
    if (h2Match != null) {
      title = _stripHtml(h2Match.group(1)!);
    }
    if (title.isEmpty) {
      final coverTitleMatch = RegExp(
        r'id="Cover"[\s\S]*?<img[^>]+title="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(html);
      if (coverTitleMatch != null) {
        title = _decodeHtmlEntities(coverTitleMatch.group(1)!);
      }
    }
    if (title.isEmpty) {
      final pageTitle = RegExp(r'<title[^>]*>([\s\S]*?)</title>', caseSensitive: false)
          .firstMatch(html);
      if (pageTitle != null) {
        title = _stripHtml(pageTitle.group(1)!)
            .replaceAll(RegExp(r'\s*[-–—]\s*紳士漫畫.*$'), '')
            .trim();
      }
    }
    if (title.isEmpty) title = '作品 #$aid';

    final tags = <String>[];
    final tagRegex = RegExp(
      r'<a[^>]*class="[^"]*(?:tagshow|dv-tag)[^"]*"[^>]*>([\s\S]*?)</a>',
      caseSensitive: false,
    );
    for (final m in tagRegex.allMatches(html)) {
      final t = _stripHtml(m.group(1)!);
      if (t.isNotEmpty && !tags.contains(t)) tags.add(t);
    }

    final seriesTotalMatch = RegExp(r'共\s*(\d+)\s*話|data-total="(\d+)"')
        .firstMatch(html);
    final seriesChapterCount =
        seriesTotalMatch?.group(1) ?? seriesTotalMatch?.group(2);

    final pageMatch = RegExp(
      r'(?:頁數|页数)[：:]\s*(\d+)\s*P?|(\d+)\s*(?:張圖片|张图片|P\b)',
      caseSensitive: false,
    ).firstMatch(html);
    final pageCount = pageMatch?.group(1) ?? pageMatch?.group(2);

    final cateMatch = RegExp(r'(?:分類|分类)[：:]\s*([^<\r\n]+)')
        .firstMatch(html);
    final category = cateMatch != null ? _stripHtml(cateMatch.group(1)!) : '';

    final dateMatch = RegExp(r'(\d{4}[-/]\d{1,2}[-/]\d{1,2})').firstMatch(html);
    final updatedDate = dateMatch != null
        ? ChapterClassifier.normalizeDate(dateMatch.group(1))
        : null;

    final introMatch = RegExp(r'(?:簡介|简介)[：:]\s*([\s\S]*?)</p>', caseSensitive: false)
        .firstMatch(html);
    final intro = introMatch != null ? _stripHtml(introMatch.group(1)!) : '';

    final credits = NhentaiSource.parseTitleCredits(title);
    final authorParts = <String>[];
    if (credits.group != null) authorParts.add('社團：${credits.group}');
    if (credits.artist != null) authorParts.add('畫師：${credits.artist}');

    final descParts = <String>[];
    if (category.isNotEmpty) descParts.add('分類：$category');
    if (pageCount != null) descParts.add('頁數：$pageCount 頁');
    if (updatedDate != null) descParts.add('更新日期：$updatedDate');
    if (intro.isNotEmpty) descParts.add(intro);

    return Manga(
      id: aid,
      sourceId: 'wnacg',
      title: title,
      url: url,
      coverUrl: coverUrl,
      author: authorParts.isNotEmpty ? authorParts.join(' · ') : '紳士漫畫',
      description: descParts.join('\n'),
      status: seriesChapterCount != null
          ? '共 $seriesChapterCount 話'
          : (pageCount != null ? '$pageCount 頁' : '單本'),
      tags: tags,
      latestChapterTitle: seriesChapterCount != null
          ? '第 $seriesChapterCount 話'
          : (pageCount != null ? '全一冊（$pageCount 頁）' : '全一冊'),
      lastUpdatedAt: updatedDate,
      contentMode: AppContentMode.darkManga,
    );
  }

  /// Extracts all ordered image URLs from `/photos-gallery-aid-{aid}.html` JS payload
  /// (handles both plain JS and mobile `document.writeln` backslash-escaped quotes).
  static List<MangaPage> parseGalleryImagesPayload(
    String payload, {
    required Map<String, String> headers,
    String baseUrl = AppConstants.defaultWnacgBaseUrl,
  }) {
    final unescaped = payload
        .replaceAll(r'\"', '"')
        .replaceAll(r"\'", "'")
        .replaceAll(r'\/', '/');
    final urls = <String>[];
    final seen = <String>{};

    // Match explicit `url: fast_img_host+"..."` or `url: "//img..."` entries inside imglist.
    final imglistRegex = RegExp(
      r'''url\s*:\s*(?:fast_img_host\s*\+\s*)?["']([^"']+\.(?:jpg|jpeg|png|webp|gif)[^"']*)["']''',
      caseSensitive: false,
    );
    for (final m in imglistRegex.allMatches(unescaped)) {
      final raw = m.group(1)!;
      if (raw.contains('shoucang') || raw.contains('loading')) continue;
      final normalized = normalizeImageUrl(raw, baseUrl: baseUrl);
      if (normalized.isNotEmpty && seen.add(normalized)) {
        urls.add(normalized);
      }
    }

    // Fallback: scan any //img*.*/data/... image URL in payload.
    if (urls.isEmpty) {
      final fallbackRegex = RegExp(
        r'''((?:https?:)?//[^\s"'\\]+/data/[^\s"'\\]+\.(?:jpg|jpeg|png|webp|gif)(?:\?[^\s"'\\]*)?)''',
        caseSensitive: false,
      );
      for (final m in fallbackRegex.allMatches(unescaped)) {
        final normalized = normalizeImageUrl(m.group(1)!, baseUrl: baseUrl);
        if (normalized.isNotEmpty && seen.add(normalized)) {
          urls.add(normalized);
        }
      }
    }

    return List<MangaPage>.generate(
      urls.length,
      (i) => MangaPage(index: i, imageUrl: urls[i], headers: headers),
    );
  }

  static String _stripHtml(String input) {
    final noTags = input.replaceAll(RegExp(r'<[^>]*>'), ' ');
    return _decodeHtmlEntities(noTags).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&nbsp;', ' ');
  }

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return AppConstants.defaultWnacgBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
