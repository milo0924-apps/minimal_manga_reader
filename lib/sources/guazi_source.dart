import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/network/web_proxy.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Manga source adapter for 瓜子漫畫 (`https://www.guazimanhua.com`).
class GuaziSource extends MangaSource {
  GuaziSource({
    String baseUrl = AppConstants.defaultGuaziBaseUrl,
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

  String _baseUrl;
  final Dio _dio;

  @override
  String get id => 'guazi';

  @override
  String get name => '瓜子漫畫';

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
          SourceFilterOption(key: 'hits', label: '人氣最高'),
          SourceFilterOption(key: 'update', label: '最新更新'),
          SourceFilterOption(key: 'daily', label: '今日熱門'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: 'city:338', label: '國漫'),
          SourceFilterOption(key: 'city:78', label: '日韓'),
          SourceFilterOption(key: 'is_end:2', label: '連載中'),
          SourceFilterOption(key: 'is_end:1', label: '已完結'),
          SourceFilterOption(key: 'cid:25', label: '玄幻'),
          SourceFilterOption(key: 'cid:9', label: '戀愛'),
          SourceFilterOption(key: 'cid:42', label: '都市'),
          SourceFilterOption(key: 'cid:8', label: '穿越'),
          SourceFilterOption(key: 'cid:23', label: '古風'),
          SourceFilterOption(key: 'cid:31', label: '奇幻'),
          SourceFilterOption(key: 'cid:54', label: '動作'),
          SourceFilterOption(key: 'cid:30', label: '冒險'),
          SourceFilterOption(key: 'cid:29', label: '校園'),
          SourceFilterOption(key: 'cid:11', label: '懸疑'),
          SourceFilterOption(key: 'cid:22', label: '科幻'),
          SourceFilterOption(key: 'cid:21', label: '靈異'),
          SourceFilterOption(key: 'cid:15', label: '搞笑'),
          SourceFilterOption(key: 'cid:41', label: '耽美'),
        ],
      );

  Map<String, String> get _htmlHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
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

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final params = <String, String>{};
    if (filter.sortKey.isNotEmpty) {
      params['sort'] = filter.sortKey;
    }
    if (filter.genreKey.contains(':')) {
      final parts = filter.genreKey.split(':');
      if (parts.length == 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
        params[parts[0]] = parts[1];
      }
    }
    if (page > 1) {
      params['page'] = '$page';
    }
    final uri = Uri.parse('$_baseUrl/category.php').replace(
      queryParameters: params.isEmpty ? null : params,
    );
    final html = await _getHtml(uri.toString());
    return parseCardGridHtml(html, baseUrl: _baseUrl);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(page: page);
    }
    final params = <String, String>{
      'keyword': trimmed,
      if (page > 1) 'page': '$page',
    };
    final uri = Uri.parse('$_baseUrl/category.php')
        .replace(queryParameters: params);
    final html = await _getHtml(uri.toString());
    return parseCardGridHtml(html, baseUrl: _baseUrl);
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final id = extractComicId(url);
    final detailUrl = '$_baseUrl/comic.php?id=$id';
    final html = await _getHtml(detailUrl);
    return parseDetailHtml(html, url: detailUrl, baseUrl: _baseUrl);
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final id = extractComicId(url);
    final detailUrl = '$_baseUrl/comic.php?id=$id';
    final html = await _getHtml(detailUrl);
    return parseChapterListHtml(html, baseUrl: _baseUrl);
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final fullUrl = _resolveUrl(chapterUrl, _baseUrl);
    final html = await _getHtml(fullUrl);
    return parseChapterImagesHtml(
      html,
      headers: {
        ...imageHeaders,
        'Referer': fullUrl,
      },
      baseUrl: _baseUrl,
    );
  }

  static String extractComicId(String url) {
    final m = RegExp(r'comic\.php\?id=(\d+)').firstMatch(url) ??
        RegExp(r'id=(\d+)').firstMatch(url) ??
        RegExp(r'(\d+)').firstMatch(url);
    if (m != null) return m.group(1)!;
    throw FormatException('無法從網址解析瓜子漫畫作品 ID：$url');
  }

  /// Parses `<article class="card">` items from `/category.php` browse & search HTML.
  static List<Manga> parseCardGridHtml(
    String html, {
    required String baseUrl,
  }) {
    final items = <Manga>[];
    final seen = <String>{};

    final cardRegex = RegExp(
      r'<article[^>]*class="[^"]*card[^"]*"[^>]*>([\s\S]*?)</article>',
      caseSensitive: false,
    );
    for (final m in cardRegex.allMatches(html)) {
      final block = m.group(1) ?? '';
      final idMatch = RegExp(r'href="([^"]*comic\.php\?id=(\d+)[^"]*)"')
          .firstMatch(block);
      if (idMatch == null) continue;
      final id = idMatch.group(2)!;
      if (!seen.add(id)) continue;

      final detailUrl = _resolveUrl(_decodeHtmlEntities(idMatch.group(1)!), baseUrl);

      final imgMatch = RegExp(
        r'<img[^>]+(?:data-src|data-original|src)="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(block);
      final coverUrl = imgMatch != null
          ? _resolveUrl(_decodeHtmlEntities(imgMatch.group(1)!), baseUrl)
          : '';

      final h3Match = RegExp(r'<h3[^>]*>([\s\S]*?)</h3>', caseSensitive: false)
          .firstMatch(block);
      final title = h3Match != null ? _stripHtml(h3Match.group(1)!) : '漫畫 #$id';

      final statusMatch = RegExp(
        r'<span[^>]*class="[^"]*genre[^"]*"[^>]*>([\s\S]*?)</span>',
        caseSensitive: false,
      ).firstMatch(block);
      final status =
          statusMatch != null ? _stripHtml(statusMatch.group(1)!) : '連載中';

      final metaMatch = RegExp(
        r'<div[^>]*class="[^"]*meta[^"]*"[^>]*>([\s\S]*?)</div>',
        caseSensitive: false,
      ).firstMatch(block);
      final metaParts = metaMatch != null
          ? _stripHtml(metaMatch.group(1)!)
              .split(RegExp(r'\s*[·•]\s*'))
              .where((s) => s.isNotEmpty)
              .toList()
          : const <String>[];

      final author = metaParts.isNotEmpty ? metaParts.first : '未知作者';
      final tags = metaParts.length > 1 ? metaParts.sublist(1) : const <String>[];

      items.add(
        Manga(
          id: id,
          sourceId: 'guazi',
          title: title,
          url: detailUrl,
          coverUrl: coverUrl,
          author: author,
          status: status.isNotEmpty ? status : '連載中',
          tags: tags,
        ),
      );
    }

    return items;
  }

  /// Parses comic detail metadata from `/comic.php?id={id}`.
  static Manga parseDetailHtml(
    String html, {
    required String url,
    required String baseUrl,
  }) {
    final id = extractComicId(url);

    final h1Match = RegExp(r'<h1[^>]*>([\s\S]*?)</h1>', caseSensitive: false)
        .firstMatch(html);
    final title = h1Match != null ? _stripHtml(h1Match.group(1)!) : '漫畫 #$id';

    final coverMatch = RegExp(
          r'<img[^>]*class="[^"]*cinema-cover[^"]*"[^>]*src="([^"]+)"',
          caseSensitive: false,
        ).firstMatch(html) ??
        RegExp(
          r'<img[^>]*src="([^"]+/cover/[^"]+)"',
          caseSensitive: false,
        ).firstMatch(html);
    final coverUrl = coverMatch != null
        ? _resolveUrl(_decodeHtmlEntities(coverMatch.group(1)!), baseUrl)
        : '';

    final badgeMatch = RegExp(
      r'<span[^>]*class="[^"]*badge[^"]*"[^>]*>([\s\S]*?)</span>',
      caseSensitive: false,
    ).firstMatch(html);
    final status =
        badgeMatch != null ? _stripHtml(badgeMatch.group(1)!) : '連載中';

    final descMatch = RegExp(
      r'<div[^>]*class="[^"]*cinema-info[^"]*"[^>]*>[\s\S]*?<p[^>]*>([\s\S]*?)</p>',
      caseSensitive: false,
    ).firstMatch(html);
    final description =
        descMatch != null ? _stripHtml(descMatch.group(1)!) : '';

    String stripField(String label) {
      final m = RegExp(
        '<span>\\s*$label\\s*</span>\\s*<b>([\\s\\S]*?)</b>',
        caseSensitive: false,
      ).firstMatch(html);
      return m != null ? _stripHtml(m.group(1)!) : '';
    }

    final author = stripField('作者');
    final latest = stripField('最新');
    final category = stripField('分类');
    final theme = stripField('题材');

    final tags = <String>[];
    for (final raw in [category, theme]) {
      for (final part in raw.split(RegExp(r'[,，、/\s]+'))) {
        final t = part.trim();
        if (t.isNotEmpty && !tags.contains(t)) tags.add(t);
      }
    }

    final dateMatch = RegExp(
      r'"dateModified"\s*:\s*"([^"]+)"',
      caseSensitive: false,
    ).firstMatch(html);
    final updatedAt =
        dateMatch != null ? ChapterClassifier.normalizeDate(dateMatch.group(1)) : null;

    return Manga(
      id: id,
      sourceId: 'guazi',
      title: title,
      url: url,
      coverUrl: coverUrl,
      author: author.isNotEmpty ? author : '未知作者',
      description: description,
      status: status.isNotEmpty ? status : '連載中',
      tags: tags,
      latestChapterTitle: latest.isNotEmpty ? latest : null,
      lastUpdatedAt: updatedAt,
    );
  }

  /// Parses the complete ordered chapter list (ascending) from `/comic.php?id={id}`.
  /// Note: Guazi's JSON-LD `ItemList` caps at 50 items for SEO, whereas the full
  /// HTML DOM (`data-mobile-chapter-list` / chapter `<a>` grid) holds every chapter.
  static List<Chapter> parseChapterListHtml(
    String html, {
    required String baseUrl,
  }) {
    // 1. Primary: full mobile/desktop chapter grid (`data-mobile-chapter-list` or all HTML chapter links).
    final mobileGridMatch = RegExp(
      r'<div[^>]*data-mobile-chapter-list[^>]*>([\s\S]*?)</div>',
      caseSensitive: false,
    ).firstMatch(html);
    final htmlScope = mobileGridMatch?.group(1) ?? html;

    final htmlChapters = _parseHtmlChapterLinks(htmlScope, baseUrl: baseUrl);
    final allHtmlChapters = htmlChapters.isNotEmpty
        ? htmlChapters
        : _parseHtmlChapterLinks(html, baseUrl: baseUrl);

    // 2. Fallback: JSON-LD ItemList (only used if HTML list is empty or smaller).
    final ldChapters = _parseJsonLdChapters(html, baseUrl: baseUrl);

    final dateMatch = RegExp(
      r'"dateModified"\s*:\s*"([^"]+)"',
      caseSensitive: false,
    ).firstMatch(html);
    final detailDate = dateMatch != null
        ? ChapterClassifier.normalizeDate(dateMatch.group(1))
        : null;

    final resolved = (allHtmlChapters.length >= ldChapters.length &&
            allHtmlChapters.isNotEmpty)
        ? allHtmlChapters
        : ldChapters;

    if (detailDate != null && resolved.isNotEmpty) {
      final list = List<Chapter>.from(resolved);
      final latestPrimary = ChapterClassifier.pickLatestPrimaryChapter(list);
      final targetIdx = latestPrimary != null
          ? list.indexWhere((c) => c.id == latestPrimary.id)
          : list.length - 1;
      if (targetIdx >= 0 && list[targetIdx].normalizedPublishedDate == null) {
        final target = list[targetIdx];
        list[targetIdx] = Chapter(
          id: target.id,
          title: target.title,
          url: target.url,
          index: target.index,
          publishedAt: detailDate,
          group: target.group,
          category: target.category,
        );
      }
      return list;
    }

    return resolved;
  }

  static List<Chapter> _parseHtmlChapterLinks(
    String html, {
    required String baseUrl,
  }) {
    final linkRegex = RegExp(
      r'<a[^>]+href="([^"]*chapter\.php\?id=(\d+)[^"]*)"[^>]*>([\s\S]*?)</a>',
      caseSensitive: false,
    );
    final rawDesc = <Chapter>[];
    final seen = <String>{};
    for (final m in linkRegex.allMatches(html)) {
      final inner = m.group(3) ?? '';
      final spanMatch =
          RegExp(r'<span[^>]*>([\s\S]*?)</span>', caseSensitive: false)
              .firstMatch(inner);
      var label = spanMatch != null
          ? _stripHtml(spanMatch.group(1)!)
          : _stripHtml(inner.replaceAll(RegExp(r'<em[^>]*>[\s\S]*?</em>', caseSensitive: false), ''));
      label = label.trim();
      if (label.isEmpty ||
          label.contains('开始阅读') ||
          label.contains('開始閱讀') ||
          label.contains('从第一章') ||
          label.contains('從第一章')) {
        continue;
      }
      final cid = m.group(2)!;
      if (!seen.add(cid)) continue;
      rawDesc.add(
        Chapter(
          id: 'guazi_ch_$cid',
          title: label,
          url: _resolveUrl(_decodeHtmlEntities(m.group(1)!), baseUrl),
          index: rawDesc.length,
        ),
      );
    }

    // Guazi renders chapters newest -> oldest; reverse to ascending order.
    final asc = rawDesc.reversed.toList();
    return List<Chapter>.generate(
      asc.length,
      (i) => Chapter(
        id: asc[i].id,
        title: asc[i].title,
        url: asc[i].url,
        index: i,
      ),
    );
  }

  static List<Chapter> _parseJsonLdChapters(
    String html, {
    required String baseUrl,
  }) {
    final ldRegex = RegExp(
      r'<script[^>]*type="application/ld\+json"[^>]*>([\s\S]*?)</script>',
      caseSensitive: false,
    );
    for (final m in ldRegex.allMatches(html)) {
      final rawJson = (m.group(1) ?? '').trim();
      if (!rawJson.contains('chapter.php?id=')) continue;
      try {
        final decoded = jsonDecode(rawJson);
        final listElements = _findChapterListElements(decoded);
        if (listElements.isNotEmpty) {
          final chapters = <Chapter>[];
          final seen = <String>{};
          for (final item in listElements) {
            final chUrl = _resolveUrl('${item['url'] ?? ''}', baseUrl);
            final cidMatch = RegExp(r'chapter\.php\?id=(\d+)').firstMatch(chUrl);
            if (cidMatch == null) continue;
            final cid = cidMatch.group(1)!;
            if (!seen.add(cid)) continue;
            final name = _decodeHtmlEntities('${item['name'] ?? ''}').trim();
            chapters.add(
              Chapter(
                id: 'guazi_ch_$cid',
                title: name.isNotEmpty ? name : '第 ${chapters.length + 1} 話',
                url: chUrl,
                index: chapters.length,
              ),
            );
          }
          if (chapters.isNotEmpty) return chapters;
        }
      } catch (_) {
        // Ignore malformed JSON-LD block.
      }
    }
    return const [];
  }

  static List<Map<String, dynamic>> _findChapterListElements(dynamic node) {
    if (node is Map) {
      final elems = node['itemListElement'];
      if (elems is List && elems.isNotEmpty) {
        final mapped = elems
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((e) => '${e['url'] ?? ''}'.contains('chapter.php?id='))
            .toList();
        if (mapped.isNotEmpty) return mapped;
      }
      for (final val in node.values) {
        final found = _findChapterListElements(val);
        if (found.isNotEmpty) return found;
      }
    } else if (node is List) {
      for (final item in node) {
        final found = _findChapterListElements(item);
        if (found.isNotEmpty) return found;
      }
    }
    return const [];
  }

  /// Extracts ordered comic reader pages from `<section class="comic-page-stream">`
  /// (`<img class="reading-image..." src="...">`), strictly ignoring cover thumbnails.
  static List<MangaPage> parseChapterImagesHtml(
    String html, {
    required Map<String, String> headers,
    String baseUrl = AppConstants.defaultGuaziBaseUrl,
  }) {
    final sectionMatch = RegExp(
      r'<section[^>]*class="[^"]*comic-page-stream[^"]*"[^>]*>([\s\S]*?)</section>',
      caseSensitive: false,
    ).firstMatch(html);
    final scope = sectionMatch?.group(1) ?? html;

    final entries = <({int order, String url})>[];
    final seen = <String>{};

    final imgRegex = RegExp(r'<img\b[^>]*>', caseSensitive: false);
    for (final m in imgRegex.allMatches(scope)) {
      final tag = m.group(0)!;
      if (sectionMatch == null && !tag.contains('reading-image')) continue;
      final srcMatch = RegExp(
        r'(?:data-src|data-original|src)="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(tag);
      if (srcMatch == null) continue;
      final url = _resolveUrl(_decodeHtmlEntities(srcMatch.group(1)!), baseUrl);
      if (url.isEmpty || url.contains('/cover/')) continue;
      if (!seen.add(url)) continue;

      final pageMatch = RegExp(r'data-page="(\d+)"').firstMatch(tag);
      final order = pageMatch != null
          ? (int.tryParse(pageMatch.group(1)!) ?? entries.length)
          : entries.length;
      entries.add((order: order, url: url));
    }

    entries.sort((a, b) => a.order.compareTo(b.order));
    return List<MangaPage>.generate(
      entries.length,
      (i) => MangaPage(index: i, imageUrl: entries[i].url, headers: headers),
    );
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
        .replaceAll('&nbsp;', ' ');
  }

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return AppConstants.defaultGuaziBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
