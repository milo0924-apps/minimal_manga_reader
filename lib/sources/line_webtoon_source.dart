import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/constants/app_constants.dart';
import '../core/network/web_proxy.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Manga source adapter for LINE WEBTOON Traditional Chinese (`https://www.webtoons.com/zh-hant`).
/// Uses the official HTML pages for search/rankings/genres/viewer and the fast
/// mobile JSON API (`/api/v1/webtoon/{titleNo}/episodes`) for full chapter lists.
class LineWebtoonSource extends MangaSource {
  LineWebtoonSource({
    String baseUrl = AppConstants.defaultLineWebtoonBaseUrl,
    Dio? dio,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _dio = dio ??
            WebProxy.createDio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 20),
                responseType: ResponseType.plain,
              ),
            );

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  static const String _mobileApiHost = 'https://m.webtoons.com';
  static const int _virtualPageSize = 30;

  String _baseUrl;
  final Dio _dio;

  @override
  String get id => 'linewebtoon';

  @override
  String get name => 'LINE WEBTOON';

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) => _baseUrl = _normalizeBaseUrl(value);

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent': _desktopUserAgent,
        'Referer': '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'trending', label: '熱門飆升'),
          SourceFilterOption(key: 'popular', label: '人氣總榜'),
          SourceFilterOption(key: 'new', label: '新作排行'),
          SourceFilterOption(key: 'originals', label: '連載作品'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: 'fantasy', label: '奇幻'),
          SourceFilterOption(key: 'romance', label: '戀愛'),
          SourceFilterOption(key: 'action', label: '動作'),
          SourceFilterOption(key: 'school', label: '校園'),
          SourceFilterOption(key: 'martial_arts', label: '武俠'),
          SourceFilterOption(key: 'drama', label: '劇情'),
          SourceFilterOption(key: 'thriller', label: '驚悚'),
          SourceFilterOption(key: 'horror', label: '恐怖'),
          SourceFilterOption(key: 'comedy', label: '搞笑'),
          SourceFilterOption(key: 'slice_of_life', label: '日常'),
          SourceFilterOption(key: 'western_palace', label: '歐式宮廷'),
          SourceFilterOption(key: 'time_slip', label: '穿越'),
          SourceFilterOption(key: 'bl_gl', label: 'BL/GL'),
          SourceFilterOption(key: 'city_office', label: '都市職場'),
          SourceFilterOption(key: 'local', label: '台灣原創'),
          SourceFilterOption(key: 'adaptation', label: '改編'),
        ],
      );

  Map<String, String> get _htmlHeaders => {
        'User-Agent': _desktopUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
        'Referer': '$_baseUrl/zh-hant/',
        'Cookie': 'needGDPR=false; needCCPA=false; needCOPPA=false; locale=zh-hant',
      };

  Map<String, String> get _mobileApiHeaders => const {
        'User-Agent': AppConstants.mobileUserAgent,
        'Accept': 'application/json, text/plain, */*',
        'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
        'Referer': '$_mobileApiHost/',
      };

  Future<String> _getHtml(String url) async {
    final resp = await _dio.get<String>(
      url,
      options: Options(headers: _htmlHeaders, responseType: ResponseType.plain),
    );
    return resp.data ?? '';
  }

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final genre = filter.genreKey.trim();
    final sort = filter.sortKey.isNotEmpty ? filter.sortKey : 'trending';

    if (genre.isNotEmpty) {
      // Genre pages return the full list (~100-500 titles) on one HTML response.
      // Slice into deterministic pages of 30 items for smooth infinite scroll.
      final url = '$_baseUrl/zh-hant/genres/$genre?sortOrder=MANA';
      final html = await _getHtml(url);
      final all = parseWebtoonListHtml(html, baseUrl: _baseUrl);
      final start = (page - 1) * _virtualPageSize;
      if (start >= all.length) return const [];
      final end = (start + _virtualPageSize).clamp(0, all.length);
      return all.sublist(start, end);
    }

    if (sort == 'originals') {
      final html = await _getHtml('$_baseUrl/zh-hant/originals');
      final all = parseWebtoonListHtml(html, baseUrl: _baseUrl);
      final start = (page - 1) * _virtualPageSize;
      if (start >= all.length) return const [];
      final end = (start + _virtualPageSize).clamp(0, all.length);
      return all.sublist(start, end);
    }

    if (page > 1) return const [];
    final rankSlug = switch (sort) {
      'popular' => 'popular',
      'new' => 'new',
      _ => 'trending',
    };
    final html = await _getHtml('$_baseUrl/zh-hant/ranking/$rankSlug');
    return parseWebtoonListHtml(html, baseUrl: _baseUrl);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(page: page);
    }
    final encoded = Uri.encodeQueryComponent(trimmed);
    final url = '$_baseUrl/zh-hant/search?keyword=$encoded&page=$page';
    final html = await _getHtml(url);
    return parseWebtoonListHtml(html, baseUrl: _baseUrl);
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final fullUrl = _resolveUrl(url, _baseUrl);
    final html = await _getHtml(fullUrl);
    return parseDetailHtml(html, url: fullUrl, baseUrl: _baseUrl);
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final titleNo = extractTitleNo(url);

    // 1. Primary: fast official mobile JSON API returning up to 500 episodes/call.
    try {
      final chapters = <Chapter>[];
      final seenNos = <int>{};
      String? cursor;

      for (var round = 0; round < 6; round++) {
        final query = cursor == null
            ? 'pageSize=500'
            : 'pageSize=500&cursor=${Uri.encodeQueryComponent(cursor)}';
        final apiUrl = '$_mobileApiHost/api/v1/webtoon/$titleNo/episodes?$query';
        final resp = await _dio.get<String>(
          apiUrl,
          options: Options(
            headers: _mobileApiHeaders,
            responseType: ResponseType.plain,
          ),
        );
        final decoded = jsonDecode(resp.data ?? '{}');
        if (decoded is! Map) break;
        final parsed = parseEpisodesApiJson(
          Map<String, dynamic>.from(decoded),
          baseUrl: _baseUrl,
          titleNo: titleNo,
        );
        for (final ch in parsed.chapters) {
          final epNo = extractEpisodeNo(ch.url) ?? ch.index;
          if (seenNos.add(epNo)) {
            chapters.add(ch);
          }
        }
        if (parsed.nextCursor == null || parsed.nextCursor!.isEmpty) break;
        cursor = parsed.nextCursor;
      }

      if (chapters.isNotEmpty) {
        // Ensure ascending episode order (oldest -> newest).
        chapters.sort((a, b) {
          final na = extractEpisodeNo(a.url) ?? a.index;
          final nb = extractEpisodeNo(b.url) ?? b.index;
          return na.compareTo(nb);
        });
        return List<Chapter>.generate(
          chapters.length,
          (i) => Chapter(
            id: chapters[i].id,
            title: chapters[i].title,
            url: chapters[i].url,
            index: i,
            publishedAt: chapters[i].publishedAt,
          ),
        );
      }
    } catch (_) {
      // Fall back to desktop HTML episode list if API is unavailable.
    }

    // 2. Fallback: desktop HTML episode list (page 1).
    final html = await _getHtml(_resolveUrl(url, _baseUrl));
    return parseDesktopEpisodeListHtml(html, baseUrl: _baseUrl, titleNo: titleNo);
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final fullUrl = _resolveUrl(chapterUrl, _baseUrl);
    final html = await _getHtml(fullUrl);
    return parseViewerImagesHtml(html, headers: imageHeaders);
  }

  static String extractTitleNo(String url) {
    final m = RegExp(r'title_no=(\d+)').firstMatch(url) ??
        RegExp(r'/webtoon/(\d+)').firstMatch(url) ??
        RegExp(r'(\d+)').firstMatch(url);
    if (m != null) return m.group(1)!;
    throw FormatException('無法從網址解析 LINE WEBTOON 作品編號：$url');
  }

  static int? extractEpisodeNo(String url) {
    final m = RegExp(r'episode_no=(\d+)').firstMatch(url);
    return m != null ? int.tryParse(m.group(1)!) : null;
  }

  /// Parses `<ul class="webtoon_list"><li>...</li></ul>` cards used across
  /// search, rankings (trending/popular/new), genres, and originals pages.
  static List<Manga> parseWebtoonListHtml(
    String html, {
    required String baseUrl,
  }) {
    final items = <Manga>[];
    final seen = <String>{};

    final liRegex = RegExp(r'<li\b[^>]*>([\s\S]*?)</li>', caseSensitive: false);
    for (final m in liRegex.allMatches(html)) {
      final block = m.group(1) ?? '';
      if (!block.contains('title_no=')) continue;

      final linkMatch = RegExp(
        r'<a[^>]+href="([^"]*title_no=(\d+)[^"]*)"[^>]*>',
        caseSensitive: false,
      ).firstMatch(block);
      if (linkMatch == null) continue;

      final titleNo = linkMatch.group(2)!;
      if (!seen.add(titleNo)) continue;

      final rawHref = _decodeHtmlEntities(linkMatch.group(1)!);
      final detailUrl = _resolveUrl(rawHref, baseUrl);

      final imgMatch = RegExp(
        r'<img[^>]+(?:data-url|data-src|src)="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(block);
      final coverUrl =
          imgMatch != null ? _decodeHtmlEntities(imgMatch.group(1)!) : '';

      String title = '';
      final strongTitle = RegExp(
        r'<strong[^>]*class="[^"]*title[^"]*"[^>]*>([\s\S]*?)</strong>',
        caseSensitive: false,
      ).firstMatch(block);
      if (strongTitle != null) {
        title = _stripHtml(strongTitle.group(1)!);
      }
      if (title.isEmpty) {
        final pSubj = RegExp(
          r'<(?:p|span|div)[^>]*class="[^"]*(?:subj|title)[^"]*"[^>]*>([\s\S]*?)</(?:p|span|div)>',
          caseSensitive: false,
        ).firstMatch(block);
        if (pSubj != null) {
          title = _stripHtml(pSubj.group(1)!);
        }
      }
      if (title.isEmpty) {
        final altMatch = RegExp(r'<img[^>]+alt="([^"]+)"', caseSensitive: false)
            .firstMatch(block);
        if (altMatch != null) {
          title = _decodeHtmlEntities(altMatch.group(1)!).trim();
        }
      }
      if (title.isEmpty) continue;

      final authorMatch = RegExp(
        r'<(?:div|p|span)[^>]*class="[^"]*author[^"]*"[^>]*>([\s\S]*?)</(?:div|p|span)>',
        caseSensitive: false,
      ).firstMatch(block);
      final author =
          authorMatch != null ? _stripHtml(authorMatch.group(1)!) : 'LINE WEBTOON';

      final genreMatch = RegExp(
        r'<(?:div|p|span)[^>]*class="[^"]*genre[^"]*"[^>]*>([\s\S]*?)</(?:div|p|span)>',
        caseSensitive: false,
      ).firstMatch(block);
      final genre = genreMatch != null ? _stripHtml(genreMatch.group(1)!) : '';

      items.add(
        Manga(
          id: titleNo,
          sourceId: 'linewebtoon',
          title: title,
          url: detailUrl,
          coverUrl: coverUrl,
          author: author.isNotEmpty ? author : 'LINE WEBTOON',
          status: '連載中',
          tags: genre.isNotEmpty ? [genre] : const [],
        ),
      );
    }

    return items;
  }

  /// Parses comic detail metadata from `/zh-hant/{genre}/{slug}/list?title_no={id}`.
  static Manga parseDetailHtml(
    String html, {
    required String url,
    required String baseUrl,
  }) {
    final titleNo = extractTitleNo(url);

    String metaContent(String prop) {
      final m = RegExp(
            '<meta[^>]+property="$prop"[^>]+content="([^"]*)"',
            caseSensitive: false,
          ).firstMatch(html) ??
          RegExp(
            '<meta[^>]+content="([^"]*)"[^>]+property="$prop"',
            caseSensitive: false,
          ).firstMatch(html);
      return m != null ? _decodeHtmlEntities(m.group(1)!).trim() : '';
    }

    var title = metaContent('og:title');
    if (title.isEmpty) {
      final h1 = RegExp(r'<h1[^>]*class="[^"]*subj[^"]*"[^>]*>([\s\S]*?)</h1>',
              caseSensitive: false)
          .firstMatch(html);
      title = h1 != null ? _stripHtml(h1.group(1)!) : 'WEBTOON #$titleNo';
    }

    final coverUrl = metaContent('og:image');
    final description = metaContent('og:description');

    final authorMatch = RegExp(
          r'class="[^"]*author_area[^"]*"[^>]*>([\s\S]*?)</div>',
          caseSensitive: false,
        ).firstMatch(html) ??
        RegExp(
          r'class="[^"]*author[^"]*"[^>]*>([\s\S]*?)</(?:a|span|div)>',
          caseSensitive: false,
        ).firstMatch(html);
    var author = authorMatch != null ? _stripHtml(authorMatch.group(1)!) : '';
    author = author.replaceAll('作家資訊', '').trim();

    final genreMatch = RegExp(
      r'<h2[^>]*class="[^"]*genre[^"]*"[^>]*>([\s\S]*?)</h2>',
      caseSensitive: false,
    ).firstMatch(html);
    final genre = genreMatch != null ? _stripHtml(genreMatch.group(1)!) : '';

    final dayMatch = RegExp(
      r'class="[^"]*day_info[^"]*"[^>]*>([\s\S]*?)</p>',
      caseSensitive: false,
    ).firstMatch(html);
    final status =
        dayMatch != null ? _stripHtml(dayMatch.group(1)!) : '連載中';

    return Manga(
      id: titleNo,
      sourceId: 'linewebtoon',
      title: title,
      url: url,
      coverUrl: coverUrl,
      author: author.isNotEmpty ? author : 'LINE WEBTOON',
      description: description,
      status: status.isNotEmpty ? status : '連載中',
      tags: genre.isNotEmpty ? [genre] : const [],
    );
  }

  /// Parses JSON from `https://m.webtoons.com/api/v1/webtoon/{titleNo}/episodes`.
  static ({List<Chapter> chapters, String? nextCursor}) parseEpisodesApiJson(
    Map<String, dynamic> json, {
    required String baseUrl,
    required String titleNo,
  }) {
    final result = json['result'];
    if (result is! Map) {
      return (chapters: const [], nextCursor: null);
    }
    final rawList = result['episodeList'] as List<dynamic>? ?? const [];
    final chapters = <Chapter>[];

    for (var i = 0; i < rawList.length; i++) {
      final entry = rawList[i];
      if (entry is! Map) continue;
      final epNo = '${entry['episodeNo'] ?? ''}'.trim();
      final title = (entry['episodeTitle'] ?? '').toString().trim();
      final viewerLink = (entry['viewerLink'] ?? '').toString().trim();
      if (epNo.isEmpty || viewerLink.isEmpty) continue;

      final publishedAt = _formatMillisDate(entry['exposureDateMillis']);
      chapters.add(
        Chapter(
          id: 'wt_${titleNo}_$epNo',
          title: title.isNotEmpty ? title : '第 $epNo 話',
          url: _resolveUrl(viewerLink, baseUrl),
          index: i,
          publishedAt: publishedAt,
        ),
      );
    }

    final nextCursorRaw = result['nextCursor'];
    final nextCursor = nextCursorRaw != null && '$nextCursorRaw'.trim().isNotEmpty
        ? '$nextCursorRaw'.trim()
        : null;
    return (chapters: chapters, nextCursor: nextCursor);
  }

  /// Fallback parser for desktop HTML `<li class="_episodeItem">` list.
  static List<Chapter> parseDesktopEpisodeListHtml(
    String html, {
    required String baseUrl,
    required String titleNo,
  }) {
    final chapters = <Chapter>[];
    final liRegex = RegExp(
      r'<li[^>]*class="[^"]*_episodeItem[^"]*"[^>]*>([\s\S]*?)</li>',
      caseSensitive: false,
    );
    final raw = <Chapter>[];
    for (final m in liRegex.allMatches(html)) {
      final block = m.group(1) ?? '';
      final hrefMatch = RegExp(r'href="([^"]*viewer\?[^"]+)"', caseSensitive: false)
          .firstMatch(block);
      if (hrefMatch == null) continue;
      final epUrl = _resolveUrl(_decodeHtmlEntities(hrefMatch.group(1)!), baseUrl);
      final epNo = extractEpisodeNo(epUrl) ?? raw.length;
      final subjMatch = RegExp(
        r'<span[^>]*class="[^"]*subj[^"]*"[^>]*>([\s\S]*?)</span>',
        caseSensitive: false,
      ).firstMatch(block);
      final title = subjMatch != null ? _stripHtml(subjMatch.group(1)!) : '第 $epNo 話';
      final dateMatch = RegExp(
        r'<span[^>]*class="[^"]*date[^"]*"[^>]*>([\s\S]*?)</span>',
        caseSensitive: false,
      ).firstMatch(block);
      final dateStr = dateMatch != null ? _stripHtml(dateMatch.group(1)!) : null;
      raw.add(
        Chapter(
          id: 'wt_${titleNo}_$epNo',
          title: title,
          url: epUrl,
          index: raw.length,
          publishedAt: dateStr,
        ),
      );
    }
    // Desktop HTML is newest -> oldest; reverse to ascending order.
    final reversed = raw.reversed.toList();
    for (var i = 0; i < reversed.length; i++) {
      final c = reversed[i];
      chapters.add(
        Chapter(
          id: c.id,
          title: c.title,
          url: c.url,
          index: i,
          publishedAt: c.publishedAt,
        ),
      );
    }
    return chapters;
  }

  /// Extracts ordered strip images from `<img ... class="..._images..." data-url="...">`.
  static List<MangaPage> parseViewerImagesHtml(
    String html, {
    required Map<String, String> headers,
  }) {
    final urls = <String>[];
    final seen = <String>{};

    final imgRegex = RegExp(
      r'<img[^>]*class="[^"]*_images[^"]*"[^>]*data-url="([^"]+)"',
      caseSensitive: false,
    );
    for (final m in imgRegex.allMatches(html)) {
      final u = _decodeHtmlEntities(m.group(1)!).trim();
      if (u.startsWith('http') && seen.add(u)) {
        urls.add(u);
      }
    }

    // Fallback when attribute order is reversed (`data-url` before `class`).
    if (urls.isEmpty) {
      final fallbackRegex = RegExp(
        r'<img[^>]*data-url="(https?://[^"]*webtoon-phinf[^"]+)"',
        caseSensitive: false,
      );
      for (final m in fallbackRegex.allMatches(html)) {
        final u = _decodeHtmlEntities(m.group(1)!).trim();
        if (seen.add(u)) urls.add(u);
      }
    }

    return List<MangaPage>.generate(
      urls.length,
      (i) => MangaPage(index: i, imageUrl: urls[i], headers: headers),
    );
  }

  static String? _formatMillisDate(dynamic raw) {
    final ms = raw is int
        ? raw
        : (raw is num ? raw.toInt() : int.tryParse('${raw ?? ''}') ?? 0);
    if (ms <= 0) return null;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String _resolveUrl(String raw, String baseUrl) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    if (trimmed.startsWith('/')) return '$baseUrl$trimmed';
    return '$baseUrl/$trimmed';
  }

  static String _stripHtml(String input) {
    return _decodeHtmlEntities(input.replaceAll(RegExp(r'<[^>]*>'), ' '))
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&hellip;', '…')
        .replaceAll('&nbsp;', ' ');
  }

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return AppConstants.defaultLineWebtoonBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
