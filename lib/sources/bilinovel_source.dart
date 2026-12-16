import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/network/web_proxy.dart';
import '../core/text/chinese_converter.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/novel_content.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Public HTML Light Novel adapter for Bilinovel (嗶哩輕小說, `https://www.bilinovel.com`,
/// mirror `https://www.linovelib.com`).
///
/// Highlights:
/// - Pure Dart HTML parser (no WebView required, zero anti-bot / CAPTCHA bypass).
/// - Supports native ranking & library pagination (`/top/{sort}/{page}.html` and `/wenku/...`).
/// - Parses volume-grouped chapters from `/novel/{id}/catalog`.
/// - Automatically follows multi-page chapter continuations (`url_next` `_2.html`, `_3.html`...)
///   within the same chapter (capped at 15 subpages) and extracts inline illustrations.
class BilinovelSource extends MangaSource {
  BilinovelSource({
    String baseUrl = AppConstants.defaultBilinovelBaseUrl,
    Dio? dio,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _isInjectedDio = dio != null {
    _dio = dio ??
        WebProxy.createDio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 12),
            receiveTimeout: const Duration(seconds: 15),
            sendTimeout: const Duration(seconds: 12),
            followRedirects: true,
            validateStatus: (status) => status != null && status < 600,
          ),
        );
  }

  static const int _maxChapterSubpages = 15;
  static const Duration _minRequestInterval = Duration(milliseconds: 300);

  late final Dio _dio;
  final bool _isInjectedDio;
  String _baseUrl;
  DateTime? _lastRequestAt;

  @override
  String get id => 'bilinovel';

  @override
  String get name => '嗶哩輕小說 (Bilinovel)';

  @override
  bool get isNovelSource => true;

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) {
    _baseUrl = _normalizeBaseUrl(value);
  }

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Referer': '$_baseUrl/',
        'Accept': 'image/jpeg,image/png,image/webp,image/*,*/*;q=0.8',
      };

  Map<String, String> _pageHeaders({String? referer}) => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-TW,zh;q=0.9,zh-CN;q=0.8,en;q=0.7',
        'Referer': referer ?? '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'allvisit', label: '人氣總榜'),
          SourceFilterOption(key: 'monthvisit', label: '月點擊榜'),
          SourceFilterOption(key: 'lastupdate', label: '最近更新'),
          SourceFilterOption(key: 'postdate', label: '最新上架'),
          SourceFilterOption(key: 'allvote', label: '推薦排行'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '排行榜'),
          SourceFilterOption(key: 'wenku', label: '全站書庫'),
        ],
      );

  // ---------------------------------------------------------------------------
  // Static testable parsing helpers
  // ---------------------------------------------------------------------------

  static String extractNovelId(String urlOrId) {
    final trimmed = urlOrId.trim();
    final match = RegExp(r'/novel/(\d+)').firstMatch(trimmed);
    if (match != null) return match.group(1)!;
    return trimmed.replaceAll(RegExp(r'[^0-9]'), '');
  }

  static ({String novelId, String chapterId}) extractChapterIds(String url) {
    final match = RegExp(r'/novel/(\d+)/(\d+)(?:_\d+)?\.html').firstMatch(url);
    if (match == null) {
      throw FormatException('無效的嗶哩輕小說章節網址：$url');
    }
    return (novelId: match.group(1)!, chapterId: match.group(2)!);
  }

  static String buildBrowseUrl({
    required String baseUrl,
    required SourceBrowseFilter filter,
    int page = 1,
  }) {
    final base = _normalizeBaseUrl(baseUrl);
    final safePage = page < 1 ? 1 : page;
    final sort = filter.sortKey.isNotEmpty ? filter.sortKey : 'allvisit';
    if (filter.genreKey == 'wenku') {
      final wenkuSort = sort == 'allvisit' ? 'allvisit' : 'lastupdate';
      return '$base/wenku/${wenkuSort}_0_0_0_0_0_0_0_${safePage}_0.html';
    }
    return '$base/top/$sort/$safePage.html';
  }

  static List<Manga> parseBookListHtml({
    required String html,
    required String baseUrl,
    String sourceId = 'bilinovel',
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final results = <Manga>[];
    final seenIds = <String>{};

    final liPattern = RegExp(
      r'''<li[^>]*class=["'][^"']*book-li[^"']*["'][^>]*>([\s\S]*?)</li>''',
    );
    for (final match in liPattern.allMatches(html)) {
      final block = match.group(1)!;
      final linkMatch =
          RegExp(r'''href=["'](/novel/(\d+)\.html)["']''').firstMatch(block);
      if (linkMatch == null) continue;
      final novelId = linkMatch.group(2)!;
      if (!seenIds.add(novelId)) continue;

      final title = _decodeHtmlEntities(
        RegExp(r'''<h4[^>]*class=["'][^"']*book-title[^"']*["'][^>]*>([\s\S]*?)</h4>''')
                .firstMatch(block)
                ?.group(1)
                ?.replaceAll(RegExp(r'<[^>]+>'), '')
                .trim() ??
            RegExp(r'''alt=["']([^"']+)["']''').firstMatch(block)?.group(1)?.trim() ??
            '輕小說 #$novelId',
      );

      final coverRaw = RegExp(r'''data-src=["']([^"']+)["']''')
              .firstMatch(block)
              ?.group(1) ??
          RegExp(r'''<img[^>]*src=["']([^"']+)["']''')
              .firstMatch(block)
              ?.group(1) ??
          '';
      final coverUrl = _normalizeImageUrl(coverRaw, normalizedBase);

      final intro = _stripHtml(
        RegExp(r'''<p[^>]*class=["'][^"']*book-intro[^"']*["'][^>]*>([\s\S]*?)</p>''')
                .firstMatch(block)
                ?.group(1) ??
            '',
      );

      final authorRaw = _stripHtml(
        RegExp(r'''<span[^>]*class=["'][^"']*book-author[^"']*["'][^>]*>([\s\S]*?)</span>''')
                .firstMatch(block)
                ?.group(1) ??
            '',
      );
      final author = authorRaw.replaceFirst(RegExp(r'^作者[：:]?\s*'), '').trim();

      final tags = RegExp(r'''<em[^>]*class=["'][^"']*tag-small[^"']*["'][^>]*>([^<]+)</em>''')
          .allMatches(block)
          .map((m) => _decodeHtmlEntities(m.group(1)!.trim()))
          .where((t) => t.isNotEmpty)
          .toList();

      final cardDate = ChapterClassifier.normalizeDate(
        RegExp(r'20\d{2}[-/]\d{1,2}[-/]\d{1,2}').firstMatch(block)?.group(0),
      );

      results.add(
        Manga(
          id: novelId,
          sourceId: sourceId,
          title: title,
          url: '$normalizedBase/novel/$novelId.html',
          coverUrl: coverUrl,
          author: author.isNotEmpty ? author : '未知作者',
          description: intro,
          status: block.contains('完结') || block.contains('完結') ? '已完結' : '連載中',
          tags: tags,
          lastUpdatedAt: cardDate,
          isNovel: true,
        ),
      );
    }

    return results;
  }

  static List<Chapter> parseCatalogHtml({
    required String html,
    required String baseUrl,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final chapters = <Chapter>[];
    final seenIds = <String>{};

    // Strip HTML comments (which contain commented-out summaries).
    final cleanedHtml = html.replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');

    final volumePattern = RegExp(
      r'''<div[^>]*class=["'][^"']*catalog-volume[^"']*["'][^>]*>([\s\S]*?)</div>''',
    );
    final volumeMatches = volumePattern.allMatches(cleanedHtml).toList();

    final linkPattern = RegExp(
      r'''<a[^>]*href=["'](/novel/\d+/(\d+)\.html)["'][^>]*>([\s\S]*?)</a>''',
    );

    if (volumeMatches.isNotEmpty) {
      for (final vol in volumeMatches) {
        final volHtml = vol.group(1)!;
        final volTitle = _stripHtml(
          RegExp(r'<h3[^>]*>([\s\S]*?)</h3>').firstMatch(volHtml)?.group(1) ?? '',
        );
        final prefix = volTitle.isNotEmpty ? '[$volTitle] ' : '';

        for (final link in linkPattern.allMatches(volHtml)) {
          final relUrl = link.group(1)!;
          final chId = link.group(2)!;
          final chTitle = _stripHtml(link.group(3)!);
          if (chTitle.isEmpty || !seenIds.add(chId)) continue;
          chapters.add(
            Chapter(
              id: chId,
              title: '$prefix$chTitle',
              url: '$normalizedBase$relUrl',
              index: chapters.length,
            ),
          );
        }
      }
    }

    // Fallback: scan full page if volume wrappers differed.
    if (chapters.isEmpty) {
      for (final link in linkPattern.allMatches(cleanedHtml)) {
        final relUrl = link.group(1)!;
        final chId = link.group(2)!;
        final chTitle = _stripHtml(link.group(3)!);
        if (chTitle.isEmpty || !seenIds.add(chId)) continue;
        chapters.add(
          Chapter(
            id: chId,
            title: chTitle,
            url: '$normalizedBase$relUrl',
            index: chapters.length,
          ),
        );
      }
    }

    return chapters;
  }

  /// Extracts paragraphs, inline image URLs, and optional next subpage path (`/{cid}_2.html`)
  /// from a Bilinovel chapter page.
  static ({
    String title,
    List<String> paragraphs,
    List<String> imageUrls,
    String? nextSubpagePath,
  }) parseChapterPageHtml({
    required String html,
    required String baseUrl,
    required String chapterId,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final title = _stripHtml(
      RegExp(r'<h1[^>]*>([\s\S]*?)</h1>').firstMatch(html)?.group(1) ?? '',
    );

    final contentMatch = RegExp(
      r'''id=["'](?:acontent|TextContent)["'][^>]*>([\s\S]*?)</div>''',
    ).firstMatch(html);
    final inner = contentMatch?.group(1) ?? '';

    final paragraphs = <String>[];
    for (final p in RegExp(r'<p[^>]*>([\s\S]*?)</p>').allMatches(inner)) {
      final clean = _stripHtml(p.group(1)!);
      if (clean.isEmpty) continue;
      paragraphs.add(clean);
    }

    final imageUrls = <String>[];
    final seenImgs = <String>{};
    for (final img in RegExp(r'<img[^>]+>').allMatches(inner)) {
      final tag = img.group(0)!;
      final rawSrc = RegExp(r'''data-src=["']([^"']+)["']''')
              .firstMatch(tag)
              ?.group(1) ??
          RegExp(r'''src=["']([^"']+)["']''').firstMatch(tag)?.group(1) ??
          '';
      final normalized = _normalizeImageUrl(rawSrc, normalizedBase);
      if (normalized.isEmpty ||
          normalized.contains('book-cover-no') ||
          normalized.endsWith('.svg') ||
          !seenImgs.add(normalized)) {
        continue;
      }
      imageUrls.add(normalized);
    }

    String? nextSubpage;
    final nextMatch =
        RegExp(r'''url_next\s*:\s*['"]([^'"]+)['"]''').firstMatch(html);
    if (nextMatch != null) {
      final candidate = nextMatch.group(1)!.trim();
      // Only follow continuation pages belonging to the SAME chapter (`/{chapterId}_N.html`).
      if (candidate.contains('/${chapterId}_') && candidate.endsWith('.html')) {
        nextSubpage = candidate;
      }
    }

    return (
      title: title,
      paragraphs: paragraphs,
      imageUrls: imageUrls,
      nextSubpagePath: nextSubpage,
    );
  }

  // ---------------------------------------------------------------------------
  // MangaSource interface implementation
  // ---------------------------------------------------------------------------

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final url = buildBrowseUrl(baseUrl: _baseUrl, filter: filter, page: page);
    final html = await _getHtml(url);
    return parseBookListHtml(html: html, baseUrl: _baseUrl, sourceId: id);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(page: page);
    }
    // Bilinovel's `/search` endpoint enforces an image CAPTCHA (`search_code`),
    // which we never bypass. On page 1, filter across top/recent rankings locally
    // (supporting both Traditional & Simplified Chinese).
    if (page > 1) return const [];

    final variants = ChineseConverter.buildSearchVariants(trimmed)
        .map((s) => s.toLowerCase())
        .toList();

    final pools = await Future.wait<List<Manga>>([
      browseManga(filter: const SourceBrowseFilter(sortKey: 'allvisit'), page: 1),
      browseManga(filter: const SourceBrowseFilter(sortKey: 'lastupdate'), page: 1),
    ]);

    final seen = <String>{};
    final matched = <Manga>[];
    for (final list in pools) {
      for (final item in list) {
        if (!seen.add(item.id)) continue;
        final haystack =
            '${item.title} ${item.author} ${item.tags.join(' ')}'.toLowerCase();
        if (variants.any((v) => haystack.contains(v))) {
          matched.add(item);
        }
      }
    }

    if (matched.isEmpty) {
      throw StateError(
        '嗶哩輕小說站方搜尋需輸入圖片驗證碼，本頁僅於熱門榜內比對。建議改用「ESJ Zone」或「拷貝輕小說」直接關鍵字搜尋，或於嗶哩輕小說清空關鍵字直接瀏覽排行榜。',
      );
    }
    return matched;
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final novelId = extractNovelId(url);
    final detailUrl = '$_baseUrl/novel/$novelId.html';
    final html = await _getHtml(detailUrl);

    final ogTitle = _extractMeta(html, 'og:novel:book_name') ??
        _extractMeta(html, 'og:title') ??
        _stripHtml(
          RegExp(r'<h1[^>]*>([\s\S]*?)</h1>').firstMatch(html)?.group(1) ?? '',
        );
    final author = _extractMeta(html, 'og:novel:author') ?? '未知作者';
    final category = _extractMeta(html, 'og:novel:category');
    final coverRaw = _extractMeta(html, 'og:image') ?? '';
    final description = _decodeHtmlEntities(
      _extractMeta(html, 'og:description') ?? '',
    ).replaceAll('\r\n', '\n').trim();
    final isFinished = html.contains('已完结') || html.contains('完本');

    final updatedDate = ChapterClassifier.normalizeDate(
      _extractMeta(html, 'og:novel:update_time') ??
          RegExp(r'20\d{2}[-/]\d{1,2}[-/]\d{1,2}').firstMatch(html)?.group(0),
    );

    return Manga(
      id: novelId,
      sourceId: id,
      title: ogTitle.isNotEmpty ? _decodeHtmlEntities(ogTitle) : '輕小說 #$novelId',
      url: detailUrl,
      coverUrl: _normalizeImageUrl(coverRaw, _baseUrl),
      author: author.isNotEmpty ? _decodeHtmlEntities(author) : '未知作者',
      description: description,
      status: isFinished ? '已完結' : '連載中',
      tags: category != null && category.isNotEmpty
          ? [_decodeHtmlEntities(category)]
          : const [],
      lastUpdatedAt: updatedDate,
      isNovel: true,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final novelId = extractNovelId(url);
    final catalogUrl = '$_baseUrl/novel/$novelId/catalog';
    final html = await _getHtml(
      catalogUrl,
      referer: '$_baseUrl/novel/$novelId.html',
    );
    return parseCatalogHtml(html: html, baseUrl: _baseUrl);
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final novel = await getNovelContent(chapterUrl);
    final imgs = novel.sections.where((s) => s.isImage).toList();
    return List<MangaPage>.generate(
      imgs.length,
      (i) => MangaPage(
        index: i,
        imageUrl: imgs[i].imageUrl!,
        headers: imageHeaders,
      ),
    );
  }

  @override
  Future<NovelChapterContent> getNovelContent(String chapterUrl) async {
    final ids = extractChapterIds(chapterUrl);
    final visited = <String>{};
    final allParagraphs = <String>[];
    final allImages = <String>[];
    final seenImgs = <String>{};
    String? chapterTitle;

    String? currentUrl = chapterUrl;
    var pageCount = 0;

    while (currentUrl != null &&
        pageCount < _maxChapterSubpages &&
        visited.add(currentUrl)) {
      pageCount++;
      final html = await _getHtml(
        currentUrl,
        referer: '$_baseUrl/novel/${ids.novelId}/catalog',
      );
      final parsed = parseChapterPageHtml(
        html: html,
        baseUrl: _baseUrl,
        chapterId: ids.chapterId,
      );
      if (chapterTitle == null && parsed.title.isNotEmpty) {
        chapterTitle = parsed.title;
      }
      allParagraphs.addAll(parsed.paragraphs);
      for (final img in parsed.imageUrls) {
        if (seenImgs.add(img)) allImages.add(img);
      }

      if (parsed.nextSubpagePath != null) {
        currentUrl = parsed.nextSubpagePath!.startsWith('http')
            ? parsed.nextSubpagePath!
            : '$_baseUrl${parsed.nextSubpagePath}';
      } else {
        currentUrl = null;
      }
    }

    final resolvedTitle =
        (chapterTitle != null && chapterTitle.isNotEmpty) ? chapterTitle : '正文';
    final sections = <NovelSection>[];
    if (allParagraphs.isNotEmpty) {
      sections.add(
        NovelSection(
          title: resolvedTitle,
          text: allParagraphs.join('\n\n'),
        ),
      );
    }
    for (var i = 0; i < allImages.length; i++) {
      sections.add(
        NovelSection(
          title: '插圖 ${i + 1}',
          imageUrl: allImages[i],
        ),
      );
    }

    return NovelChapterContent(
      title: resolvedTitle,
      sections: sections,
      imageHeaders: imageHeaders,
    );
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Future<void> _throttleIfNeeded() async {
    if (_isInjectedDio) return;
    final last = _lastRequestAt;
    if (last != null) {
      final elapsed = DateTime.now().difference(last);
      if (elapsed < _minRequestInterval) {
        await Future<void>.delayed(_minRequestInterval - elapsed);
      }
    }
    _lastRequestAt = DateTime.now();
  }

  Future<String> _getHtml(String url, {String? referer}) async {
    Object? lastError;
    final maxAttempts = _isInjectedDio ? 1 : 2;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      await _throttleIfNeeded();
      try {
        final response = await _dio.get<String>(
          url,
          options: Options(
            headers: _pageHeaders(referer: referer),
            responseType: ResponseType.plain,
          ),
        );
        if (response.statusCode == 200) {
          final body = response.data ?? '';
          if (isCloudflareChallengeHtml(body)) {
            lastError = StateError(buildBlockedMessage(statusCode: 403));
            break;
          }
          return body;
        }
        if (response.statusCode == 403) {
          lastError = StateError(buildBlockedMessage(statusCode: 403));
          break;
        }
        lastError = StateError('嗶哩輕小說伺服器回應異常（HTTP ${response.statusCode}）');
        if (response.statusCode != 429 &&
            response.statusCode != 502 &&
            response.statusCode != 503 &&
            response.statusCode != 504) {
          break;
        }
      } catch (e) {
        lastError = e;
      }
      if (attempt + 1 < maxAttempts) {
        await Future<void>.delayed(Duration(milliseconds: 600 * (attempt + 1)));
      }
    }
    if (lastError is Error) throw lastError;
    if (lastError is Exception) throw lastError;
    throw StateError('無法連線至嗶哩輕小說');
  }

  static bool isCloudflareChallengeHtml(String html) {
    // Only match actual Cloudflare interstitial challenge pages.
    // Normal HTTP 200 Bilinovel pages include Cloudflare's passive JSD beacon
    // (`/cdn-cgi/challenge-platform/scripts/jsd/main.js`) and must NOT be rejected.
    return html.contains('<title>Just a moment...</title>') ||
        html.contains('window._cf_chl_opt');
  }

  static String buildBlockedMessage({
    int statusCode = 403,
    bool isWeb = kIsWeb,
  }) {
    if (isWeb) {
      return '嗶哩輕小說的 Cloudflare 防護封鎖了網頁版雲端代理（HTTP $statusCode），'
          '因此網頁版無法直接讀取。建議在網頁版改用「無限輕小說」、「輕小說百科」或「拷貝輕小說」，'
          '或使用 Android App 版閱讀嗶哩輕小說。';
    }
    return '嗶哩輕小說暫時回傳 Cloudflare 驗證頁（HTTP $statusCode），請稍後再試或改用其他輕小說來源。';
  }

  static String? _extractMeta(String html, String property) {
    final m = RegExp(
      r'''<meta[^>]*property=["']''' +
          RegExp.escape(property) +
          r'''["'][^>]*content=["']([\s\S]*?)["']''',
      caseSensitive: false,
    ).firstMatch(html);
    return m?.group(1)?.trim();
  }

  static String _normalizeImageUrl(String rawUrl, String baseUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty || trimmed.contains('book-cover-no')) return '';
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    if (trimmed.startsWith('/')) return '$baseUrl$trimmed';
    return trimmed;
  }

  static String _stripHtml(String input) {
    return _decodeHtmlEntities(
      input
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</p>|</div>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll('\u3000', ' ')
          .replaceAll(RegExp(r'\n{3,}'), '\n\n')
          .trim(),
    );
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&ldquo;', '「')
        .replaceAll('&rdquo;', '」');
  }

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return AppConstants.defaultBilinovelBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
