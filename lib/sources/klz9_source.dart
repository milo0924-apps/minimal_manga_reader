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

/// Raw Japanese manga source adapter for KLZ9 / KLManga / Jestful
/// (defaults to live mirror `https://jestful.net`; configurable to `https://klz9.com`
/// or `https://weloma.art` in Settings).
class Klz9Source extends MangaSource {
  Klz9Source({
    String baseUrl = AppConstants.defaultKlz9BaseUrl,
    Dio? dio,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _dio = dio ??
            WebProxy.createDio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 20),
                responseType: ResponseType.plain,
                headers: const {
                  'User-Agent':
                      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                          '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
                  'Accept-Language': 'ja,zh-TW;q=0.9,en;q=0.8',
                },
              ),
            );

  String _baseUrl;
  final Dio _dio;

  @override
  String get id => 'klz9';

  @override
  String get name => 'KLZ9 生肉 (日文)';

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) => _baseUrl = _normalizeBaseUrl(value);

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        'Referer': '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'views', label: '人氣最高'),
          SourceFilterOption(key: 'last_update', label: '最新更新'),
          SourceFilterOption(key: 'name', label: '名稱排序'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: 'Action', label: '動作'),
          SourceFilterOption(key: 'Adventure', label: '冒險'),
          SourceFilterOption(key: 'Comedy', label: '搞笑'),
          SourceFilterOption(key: 'Drama', label: '劇情'),
          SourceFilterOption(key: 'Fantasy', label: '奇幻'),
          SourceFilterOption(key: 'Romance', label: '戀愛'),
          SourceFilterOption(key: 'School Life', label: '校園'),
          SourceFilterOption(key: 'Sci-fi', label: '科幻'),
          SourceFilterOption(key: 'Seinen', label: '青年'),
          SourceFilterOption(key: 'Shounen', label: '少年'),
          SourceFilterOption(key: 'Slice of Life', label: '日常'),
          SourceFilterOption(key: 'Supernatural', label: '超自然'),
          SourceFilterOption(key: 'Ecchi', label: '微色氣'),
          SourceFilterOption(key: 'Harem', label: '後宮'),
        ],
        initialSortKey: 'views',
        initialGenreKey: '',
      );

  Map<String, String> get _htmlHeaders => {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'ja,zh-TW;q=0.9,en;q=0.8',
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
  }) =>
      _fetchCatalog('', page: page, filter: filter);

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) =>
      _fetchCatalog(keyword, page: page);

  @override
  Future<List<Manga>> searchMangaWithFilter(
    String keyword, {
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) =>
      _fetchCatalog(keyword, page: page, filter: filter);

  Future<List<Manga>> _fetchCatalog(
    String keyword, {
    int page = 1,
    SourceBrowseFilter filter = const SourceBrowseFilter(),
  }) async {
    final safePage = page < 1 ? 1 : page;
    final trimmed = keyword.trim();
    final sort = filter.sortKey.isNotEmpty ? filter.sortKey : 'views';
    final params = <String, String>{
      'listType': 'pagination',
      'page': '$safePage',
      'sort': sort,
      'sort_type': sort == 'name' ? 'ASC' : 'DESC',
    };
    if (trimmed.isNotEmpty) {
      params['name'] = trimmed;
    } else if (filter.genreKey.isNotEmpty) {
      params['genre'] = filter.genreKey;
    }

    final uri = Uri.parse('$_baseUrl/manga-list.html')
        .replace(queryParameters: params);
    final html = await _getHtml(uri.toString());
    return parseListHtml(html, baseUrl: _baseUrl);
  }

  @override
  Future<Manga> getMangaDetail(String mangaUrl) async {
    final fullUrl = _resolveUrl(mangaUrl, _baseUrl);
    final html = await _getHtml(fullUrl);
    return parseDetailHtml(html, mangaUrl: fullUrl, baseUrl: _baseUrl);
  }

  @override
  Future<List<Chapter>> getChapterList(String mangaUrl) async {
    final fullUrl = _resolveUrl(mangaUrl, _baseUrl);
    final html = await _getHtml(fullUrl);
    var chapters = parseChapterListHtml(html, baseUrl: _baseUrl);

    if (chapters.isEmpty) {
      final ajaxMatch = RegExp(
        r'(app/manga/controllers/cont\.listChapters\.php\?[^"\x27\s<>]+)',
      ).firstMatch(html);
      if (ajaxMatch != null) {
        final ajaxUrl = _resolveUrl('/${ajaxMatch.group(1)!}', _baseUrl);
        final ajaxHtml = await _getHtml(ajaxUrl);
        chapters = parseChapterListHtml(ajaxHtml, baseUrl: _baseUrl);
      }
    }
    return chapters;
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final fullUrl = _resolveUrl(chapterUrl, _baseUrl);
    final html = await _getHtml(fullUrl);
    var urls = parseChapterImagesHtml(html, baseUrl: _baseUrl);

    if (urls.isEmpty) {
      final cidMatch = RegExp(
        r'cont\.listImg\.php\?cid=(\d+)|(?:chapter_id|cid)\s*[:=]\s*["\x27]?(\d+)',
        caseSensitive: false,
      ).firstMatch(html);
      final cid = cidMatch?.group(1) ?? cidMatch?.group(2);
      if (cid != null && cid.isNotEmpty) {
        final ajaxHtml = await _getHtml(
          '$_baseUrl/app/manga/controllers/cont.listImg.php?cid=$cid',
        );
        urls = parseChapterImagesHtml(ajaxHtml, baseUrl: _baseUrl);
      }
    }

    final headers = imageHeaders;
    return [
      for (var i = 0; i < urls.length; i++)
        MangaPage(index: i, imageUrl: urls[i], headers: headers),
    ];
  }

  // ---------------------------------------------------------------------------
  // Static HTML Parsers (tested offline in unit tests)
  // ---------------------------------------------------------------------------

  static List<Manga> parseListHtml(
    String html, {
    String baseUrl = AppConstants.defaultKlz9BaseUrl,
  }) {
    final clean = _stripScripts(html);
    final results = <Manga>[];
    final seen = <String>{};

    // 1. Modern Jestful / FlatManga layout: <article class="manga-update-card">
    final articleRe = RegExp(
      r'<article[^>]*class="[^"]*manga-update-card[^"]*"[^>]*>(.*?)</article>',
      dotAll: true,
      caseSensitive: false,
    );
    for (final m in articleRe.allMatches(clean)) {
      final block = m.group(1) ?? '';
      final hrefMatch = RegExp(
        r'<a[^>]+href="(/[^"]+\.html)"',
        caseSensitive: false,
      ).firstMatch(block);
      if (hrefMatch == null) continue;
      final href = hrefMatch.group(1)!;
      final slug = _extractSlug(href);
      if (slug.isEmpty || !seen.add(slug)) continue;

      final titleMatch = RegExp(
        r'<h[23][^>]*class="[^"]*update-title[^"]*"[^>]*>.*?<a[^>]*>(.*?)</a>',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(block);
      final altTitle = RegExp(r'alt="([^"]+)"').firstMatch(block)?.group(1);
      final title = _cleanText(titleMatch?.group(1) ?? altTitle ?? slug);
      if (title.isEmpty) continue;

      final rawCover = _extractImgSrc(block);
      final cover = _decodeCoverUrl(rawCover, baseUrl);
      final latestCh = RegExp(
        r'chapter[^"<]*|Ch\.\s*[0-9.]+',
        caseSensitive: false,
      ).firstMatch(block);
      String? latestTitle;
      final chAnchor = RegExp(
        r'<a[^>]+href="/(?:bsaq|read)-[^"]+\.html"[^>]*>(.*?)</a>',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(block);
      if (chAnchor != null) {
        latestTitle = _cleanText(chAnchor.group(1) ?? '');
      } else if (latestCh != null) {
        latestTitle = _cleanText(latestCh.group(0) ?? '');
      }

      results.add(
        Manga(
          id: slug,
          sourceId: 'klz9',
          title: title,
          coverUrl: cover,
          url: _resolveUrl(href, baseUrl),
          author: '日文生肉',
          status: '連載中',
          latestChapterTitle:
              (latestTitle != null && latestTitle.isNotEmpty) ? latestTitle : null,
        ),
      );
    }

    // 2. Classic KLManga / KLZ9 layout fallback: .thumb-item-flow / .media
    if (results.isEmpty) {
      final cardRe = RegExp(
        r'<div[^>]*class="[^"]*(?:thumb-item-flow|media)[^"]*"[^>]*>(.*?)</div>\s*</div>',
        dotAll: true,
        caseSensitive: false,
      );
      for (final m in cardRe.allMatches(clean)) {
        final block = m.group(1) ?? '';
        final hrefMatch = RegExp(
          r'href="([^"]+(?:hwms|ybed|manga)-[^"]+\.html)"',
          caseSensitive: false,
        ).firstMatch(block);
        if (hrefMatch == null) continue;
        final href = hrefMatch.group(1)!;
        final slug = _extractSlug(href);
        if (slug.isEmpty || !seen.add(slug)) continue;

        final titleMatch = RegExp(
          r'(?:title|alt)="([^"]+)"',
          caseSensitive: false,
        ).firstMatch(block);
        final title = _cleanText(titleMatch?.group(1) ?? slug);
        final cover = _decodeCoverUrl(_extractImgSrc(block), baseUrl);

        results.add(
          Manga(
            id: slug,
            sourceId: 'klz9',
            title: title,
            coverUrl: cover,
            url: _resolveUrl(href, baseUrl),
            author: '日文生肉',
            status: '連載中',
          ),
        );
      }
    }

    return results;
  }

  static Manga parseDetailHtml(
    String html, {
    required String mangaUrl,
    String baseUrl = AppConstants.defaultKlz9BaseUrl,
  }) {
    final clean = _stripScripts(html);
    final slug = _extractSlug(mangaUrl);

    final h1 = RegExp(r'<h1[^>]*>(.*?)</h1>', dotAll: true)
        .firstMatch(clean)
        ?.group(1);
    final title = _cleanText(h1 ?? slug);

    final altMatch = RegExp(
      r'Alternative:</b>\s*([^<]+)',
      caseSensitive: false,
    ).firstMatch(clean);
    final altText = _cleanText(altMatch?.group(1) ?? '');

    final authorMatch = RegExp(
      r'Author:</b>\s*<a[^>]*>(.*?)</a>',
      dotAll: true,
      caseSensitive: false,
    ).firstMatch(clean);
    final author = _cleanText(authorMatch?.group(1) ?? '');

    final statusMatch = RegExp(
      r'badge-status[^>]*>(.*?)</span>',
      dotAll: true,
      caseSensitive: false,
    ).firstMatch(clean);
    final rawStatus = _cleanText(statusMatch?.group(1) ?? '');
    final status = rawStatus.toLowerCase().contains('complete')
        ? '已完結'
        : (rawStatus.isNotEmpty ? '連載中' : '連載中');

    final updatedTitleMatch = RegExp(
      r'title="(\d{4}-\d{2}-\d{2}[^"]*)"[^>]*>[\s\S]{0,160}?Updated:',
      caseSensitive: false,
    ).firstMatch(clean);
    final normalizedDate =
        ChapterClassifier.normalizeDate(updatedTitleMatch?.group(1));

    final tags = <String>[];
    final genreRe = RegExp(
      r'href="[^"]*genre=[^"]*"[^>]*>(.*?)</a>',
      dotAll: true,
      caseSensitive: false,
    );
    for (final gm in genreRe.allMatches(clean)) {
      final t = _cleanText(gm.group(1) ?? '');
      if (t.isNotEmpty && !tags.contains(t)) tags.add(t);
    }

    final coverMatch = RegExp(
      r'<img[^>]+class="[^"]*(?:detail-cover|thumbnail|info-cover)[^"]*"[^>]*>',
      caseSensitive: false,
    ).firstMatch(clean);
    final ogImg = RegExp(
      r'<meta[^>]+property="og:image"[^>]+content="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(clean)?.group(1);
    final cover = _decodeCoverUrl(
      coverMatch != null ? _extractImgSrc(coverMatch.group(0)!) : (ogImg ?? ''),
      baseUrl,
    );

    final descMatch = RegExp(
      r'<meta[^>]+name="description"[^>]+content="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(clean);
    final descBase = _cleanText(descMatch?.group(1) ?? '');
    final description = altText.isNotEmpty
        ? '日文原名：$altText\n\n$descBase'.trim()
        : descBase;

    return Manga(
      id: slug.isNotEmpty ? slug : mangaUrl,
      sourceId: 'klz9',
      title: title.isNotEmpty ? title : slug,
      coverUrl: cover,
      url: mangaUrl,
      author: author.isNotEmpty ? author : '日文生肉',
      description: description,
      status: status,
      tags: tags,
      lastUpdatedAt: normalizedDate,
    );
  }

  static List<Chapter> parseChapterListHtml(
    String html, {
    String baseUrl = AppConstants.defaultKlz9BaseUrl,
  }) {
    final clean = _stripScripts(html);
    final seenUrls = <String>{};
    final raw = <({String id, String title, String url, double numKey, String? date})>[];

    final anchorRe = RegExp(
      r'<a\b([^>]*href="(/[^"]*(?:chapter|bsaq|read)[^"]*\.html)"[^>]*)>(.*?)</a>',
      dotAll: true,
      caseSensitive: false,
    );
    for (final m in anchorRe.allMatches(clean)) {
      final attrs = m.group(1) ?? '';
      // Skip hero CTA buttons ("Read First Chapter" / "Latest Ch. ...")
      if (attrs.contains('cta-first-chapter') ||
          attrs.contains('btn-primary-glow') ||
          attrs.contains('btn-secondary-glow')) {
        continue;
      }
      final href = m.group(2)!;
      if (!href.contains('chapter')) continue;
      final fullUrl = _resolveUrl(href, baseUrl);
      if (!seenUrls.add(fullUrl)) continue;

      final inner = m.group(3) ?? '';
      var label = _cleanText(inner);
      final chNumMatch = RegExp(
        r'chapter-([0-9]+(?:\.[0-9]+)?)',
        caseSensitive: false,
      ).firstMatch(href);
      final numStr = chNumMatch?.group(1);
      final numVal = double.tryParse(numStr ?? '') ?? -1;
      if (label.isEmpty || label.length > 60) {
        label = numStr != null ? '第 $numStr 話' : _extractSlug(href);
      }

      raw.add((
        id: _extractSlug(href),
        title: label,
        url: fullUrl,
        numKey: numVal,
        date: null,
      ));
    }

    // Sort ascending by chapter number (keeps canonical order 1 -> latest).
    if (raw.length > 1) {
      final allNumbered = raw.every((c) => c.numKey >= 0);
      if (allNumbered) {
        raw.sort((a, b) => a.numKey.compareTo(b.numKey));
      } else {
        // FlatManga pages list chapters newest-first -> reverse to ascending.
        raw.setAll(0, raw.reversed.toList());
      }
    }

    return [
      for (var i = 0; i < raw.length; i++)
        Chapter(
          id: raw[i].id,
          title: raw[i].title,
          url: raw[i].url,
          index: i,
          publishedAt: raw[i].date,
        ),
    ];
  }

  static List<String> parseChapterImagesHtml(
    String html, {
    String baseUrl = AppConstants.defaultKlz9BaseUrl,
  }) {
    final clean = _stripScripts(html);
    final urls = <String>[];
    final seen = <String>{};

    final imgRe = RegExp(r'<img\b[^>]*>', caseSensitive: false);
    for (final m in imgRe.allMatches(clean)) {
      final tag = m.group(0)!;
      final isReaderImg = tag.contains('reader-img') ||
          tag.contains('chapter-img') ||
          tag.contains('data-page-index');
      if (!isReaderImg) continue;

      final raw = _extractImgSrc(tag);
      if (raw.isEmpty || raw.startsWith('data:')) continue;
      final resolved = _resolveUrl(raw, baseUrl);
      if (seen.add(resolved)) {
        urls.add(resolved);
      }
    }
    return urls;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  static String _stripScripts(String html) => html.replaceAll(
        RegExp(r'<script\b[^>]*>.*?</script>', dotAll: true, caseSensitive: false),
        '',
      );

  static String _extractImgSrc(String fragment) {
    for (final attr in const ['data-src', 'data-original', 'data-aload', 'src']) {
      final m = RegExp(
        '$attr="([^"]+)"',
        caseSensitive: false,
      ).firstMatch(fragment);
      if (m != null) {
        final val = _decodeHtmlEntities(m.group(1)!.trim());
        if (val.isNotEmpty &&
            !val.startsWith('data:') &&
            !val.contains('favicon') &&
            !val.contains('blank.')) {
          return val;
        }
      }
    }
    return '';
  }

  /// Unwraps Jestful's `/cover.php?u=<base64url>` proxy URL directly to the
  /// underlying high-resolution cover image when possible.
  static String _decodeCoverUrl(String rawUrl, String baseUrl) {
    if (rawUrl.isEmpty) return '';
    final resolved = _resolveUrl(rawUrl, baseUrl);
    final uri = Uri.tryParse(resolved);
    final encoded = uri?.queryParameters['u'];
    if (encoded != null && encoded.isNotEmpty) {
      try {
        final padded = encoded.padRight((encoded.length + 3) ~/ 4 * 4, '=');
        final decoded = utf8.decode(base64Url.decode(padded));
        if (decoded.startsWith('http://') || decoded.startsWith('https://')) {
          return decoded;
        }
      } catch (_) {}
    }
    return resolved;
  }

  static String _extractSlug(String urlOrPath) {
    final cleaned = urlOrPath.split('?').first.split('#').first;
    final seg = cleaned.split('/').where((s) => s.isNotEmpty).lastOrNull ?? '';
    return seg.replaceAll(RegExp(r'\.html$', caseSensitive: false), '');
  }

  static String _resolveUrl(String url, String baseUrl) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    final prefix = trimmed.startsWith('/') ? '' : '/';
    return '$baseUrl$prefix$trimmed';
  }

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return AppConstants.defaultKlz9BaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  static String _cleanText(String raw) {
    return _decodeHtmlEntities(
      raw.replaceAll(RegExp(r'<[^>]+>'), ' '),
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ');
  }
}
