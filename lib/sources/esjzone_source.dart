import 'package:dio/dio.dart';

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/network/web_proxy.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/novel_content.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Public HTML Light Novel adapter for ESJ Zone (`https://www.esjzone.cc`,
/// mirror `https://www.esjzone.one`), specializing in Traditional Chinese
/// translated Japanese web/light novels and original light novels.
///
/// Highlights:
/// - Zero Cloudflare / CAPTCHA gate on browse, tag search, detail, and chapter pages.
/// - Supports native sorting (`/list-12/` clicks, `/list-11/` latest, `/list-13/` favorites,
///   `/list-01/` JP light novels, `/list-02/` original) + Traditional Chinese tag search.
class EsjZoneSource extends MangaSource {
  EsjZoneSource({
    String baseUrl = AppConstants.defaultEsjZoneBaseUrl,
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

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';

  late final Dio _dio;
  final bool _isInjectedDio;
  String _baseUrl;

  @override
  String get id => 'esjzone';

  @override
  String get name => 'ESJ Zone (繁中輕小說)';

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
        'User-Agent': _desktopUserAgent,
        'Referer': '$_baseUrl/',
        'Accept': 'image/jpeg,image/png,image/webp,image/*,*/*;q=0.8',
      };

  Map<String, String> _pageHeaders({String? referer}) => {
        'User-Agent': _desktopUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.7',
        'Referer': referer ?? '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'list-12', label: '熱門點擊'),
          SourceFilterOption(key: 'list-11', label: '最新更新'),
          SourceFilterOption(key: 'list-13', label: '最多收藏'),
          SourceFilterOption(key: 'list-01', label: '日輕翻譯'),
          SourceFilterOption(key: 'list-02', label: '原創小說'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: '異世界', label: '異世界'),
          SourceFilterOption(key: '奇幻', label: '奇幻'),
          SourceFilterOption(key: '魔法', label: '魔法'),
          SourceFilterOption(key: '轉生', label: '轉生'),
          SourceFilterOption(key: '戀愛', label: '戀愛'),
          SourceFilterOption(key: '校園', label: '校園'),
          SourceFilterOption(key: '冒險', label: '冒險'),
          SourceFilterOption(key: '搞笑', label: '搞笑'),
          SourceFilterOption(key: '百合', label: '百合'),
        ],
      );

  // ---------------------------------------------------------------------------
  // Static testable helpers
  // ---------------------------------------------------------------------------

  static String extractNovelId(String urlOrId) {
    final trimmed = urlOrId.trim();
    final match = RegExp(r'/detail/(\d+)\.html').firstMatch(trimmed);
    if (match != null) return match.group(1)!;
    return trimmed.replaceAll(RegExp(r'[^0-9]'), '');
  }

  static String buildBrowseUrl({
    required String baseUrl,
    required SourceBrowseFilter filter,
    int page = 1,
  }) {
    final base = _normalizeBaseUrl(baseUrl);
    final safePage = page < 1 ? 1 : page;
    if (filter.genreKey.isNotEmpty) {
      final encoded = Uri.encodeComponent(filter.genreKey);
      return safePage == 1
          ? '$base/tags/$encoded/'
          : '$base/tags/$encoded/$safePage.html';
    }
    final listKey = filter.sortKey.isNotEmpty ? filter.sortKey : 'list-12';
    return safePage == 1
        ? '$base/$listKey/'
        : '$base/$listKey/$safePage.html';
  }

  static List<Manga> parseCardListHtml({
    required String html,
    required String baseUrl,
    String sourceId = 'esjzone',
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final results = <Manga>[];
    final seenIds = <String>{};

    final cardPattern = RegExp(
      r'''<div[^>]*class=["'][^"']*card\s+mb-30[^"']*["'][^>]*>([\s\S]*?)</div>\s*</div>\s*</div>''',
    );
    var matches = cardPattern.allMatches(html).toList();
    if (matches.isEmpty) {
      // Fallback: match each card block starting at card-img-tiles.
      matches = RegExp(
        r'''<a[^>]*class=["']card-img-tiles["'][^>]*href=["'](/detail/(\d+)\.html)["'][^>]*>([\s\S]*?)<div[^>]*class=["']card-body["'][^>]*>([\s\S]*?)</div>''',
      ).allMatches(html).toList();
    }

    for (final m in matches) {
      final block = m.group(0)!;
      final idMatch =
          RegExp(r'''href=["'](/detail/(\d+)\.html)["']''').firstMatch(block);
      if (idMatch == null) continue;
      final novelId = idMatch.group(2)!;
      if (!seenIds.add(novelId)) continue;

      final title = _decodeHtmlEntities(
        RegExp(r'''<h5[^>]*class=["']card-title["'][^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)</a>''')
                .firstMatch(block)
                ?.group(1)
                ?.replaceAll(RegExp(r'<[^>]+>'), '')
                .trim() ??
            RegExp(r'''title=["']([^"']+)["']''').firstMatch(block)?.group(1)?.trim() ??
            '輕小說 #$novelId',
      );

      final coverRaw = RegExp(r'''data-src=["']([^"']+)["']''')
              .firstMatch(block)
              ?.group(1) ??
          RegExp(r'''<img[^>]*src=["']([^"']+)["']''')
              .firstMatch(block)
              ?.group(1) ??
          '';
      final latestEp = _stripHtml(
        RegExp(r'''<div[^>]*class=["'][^"']*card-ep[^"']*["'][^>]*>([\s\S]*?)</div>''')
                .firstMatch(block)
                ?.group(1) ??
            '',
      );

      results.add(
        Manga(
          id: novelId,
          sourceId: sourceId,
          title: title,
          url: '$normalizedBase/detail/$novelId.html',
          coverUrl: _normalizeImageUrl(coverRaw, normalizedBase),
          latestChapterTitle: latestEp.isNotEmpty ? latestEp : null,
          isNovel: true,
        ),
      );
    }

    return results;
  }

  static List<Chapter> parseChapterListHtml({
    required String html,
    required String baseUrl,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final divMatch =
        RegExp(r'''id=["']chapterList["'][^>]*>([\s\S]*?)</div>''').firstMatch(html);
    if (divMatch == null) return const [];

    final chapters = <Chapter>[];
    final seenUrls = <String>{};
    final linkPattern =
        RegExp(r'''<a[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>''');

    for (final m in linkPattern.allMatches(divMatch.group(1)!)) {
      var href = m.group(1)!.trim();
      final title = _stripHtml(m.group(2)!);
      if (href.isEmpty ||
          href.startsWith('#') ||
          href.startsWith('javascript') ||
          title.isEmpty) {
        continue;
      }
      if (href.startsWith('/')) {
        href = '$normalizedBase$href';
      }
      // Keep internal ESJ forum chapters (skip external third-party links).
      if (!href.contains('/forum/')) continue;
      if (!seenUrls.add(href)) continue;

      final idMatch = RegExp(r'/forum/\d+/(\d+)\.html').firstMatch(href);
      final chId = idMatch?.group(1) ?? 'ch_${chapters.length}';

      chapters.add(
        Chapter(
          id: chId,
          title: title,
          url: href,
          index: chapters.length,
        ),
      );
    }

    return chapters;
  }

  static NovelChapterContent parseChapterContentHtml({
    required String html,
    required String baseUrl,
    required Map<String, String> imageHeaders,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final title = _stripHtml(
      RegExp(r'<h2[^>]*>([\s\S]*?)</h2>').firstMatch(html)?.group(1) ??
          RegExp(r'<h1[^>]*>([\s\S]*?)</h1>').firstMatch(html)?.group(1) ??
          '正文',
    );

    final contentMatch = RegExp(
      r'''class=["'][^"']*forum-content[^"']*["'][^>]*>([\s\S]*?)</div>''',
    ).firstMatch(html);
    final inner = contentMatch?.group(1) ?? '';

    final paragraphs = <String>[];
    final pMatches = RegExp(r'<p[^>]*>([\s\S]*?)</p>').allMatches(inner).toList();
    if (pMatches.isNotEmpty) {
      for (final p in pMatches) {
        final clean = _stripHtml(p.group(1)!);
        if (clean.isNotEmpty) paragraphs.add(clean);
      }
    } else {
      final fallback = _stripHtml(inner);
      if (fallback.isNotEmpty) {
        paragraphs.addAll(
          fallback
              .split('\n')
              .map((l) => l.trim())
              .where((l) => l.isNotEmpty),
        );
      }
    }

    final sections = <NovelSection>[];
    if (paragraphs.isNotEmpty) {
      sections.add(
        NovelSection(
          title: title.isNotEmpty ? title : '正文',
          text: paragraphs.join('\n\n'),
        ),
      );
    }

    final seenImgs = <String>{};
    for (final img in RegExp(r'<img[^>]+>').allMatches(inner)) {
      final tag = img.group(0)!;
      final raw = RegExp(r'''data-src=["']([^"']+)["']''')
              .firstMatch(tag)
              ?.group(1) ??
          RegExp(r'''src=["']([^"']+)["']''').firstMatch(tag)?.group(1) ??
          '';
      final url = _normalizeImageUrl(raw, normalizedBase);
      if (url.isNotEmpty && seenImgs.add(url)) {
        sections.add(
          NovelSection(title: '插圖 ${seenImgs.length}', imageUrl: url),
        );
      }
    }

    return NovelChapterContent(
      title: title.isNotEmpty ? title : '正文',
      sections: sections,
      imageHeaders: imageHeaders,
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
    return parseCardListHtml(html: html, baseUrl: _baseUrl, sourceId: id);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(page: page);
    }
    final encoded = Uri.encodeComponent(trimmed);
    final url = page <= 1
        ? '$_baseUrl/tags/$encoded/'
        : '$_baseUrl/tags/$encoded/$page.html';
    final html = await _getHtml(url);
    return parseCardListHtml(html: html, baseUrl: _baseUrl, sourceId: id);
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final novelId = extractNovelId(url);
    final detailUrl = '$_baseUrl/detail/$novelId.html';
    final html = await _getHtml(detailUrl);

    final title = _stripHtml(
      RegExp(r'''<h2[^>]*class=["'][^"']*p-t-10[^"']*["'][^>]*>([\s\S]*?)</h2>''')
              .firstMatch(html)
              ?.group(1) ??
          '輕小說 #$novelId',
    );
    final coverRaw = RegExp(
      r'''class=["'][^"']*product-gallery[^"']*["'][^>]*>[\s\S]*?<img[^>]*src=["']([^"']+)["']''',
    ).firstMatch(html)?.group(1) ??
        '';
    final author = _stripHtml(
      RegExp(r'''作者[：:]?\s*</strong>\s*<a[^>]*>([^<]+)</a>''')
              .firstMatch(html)
              ?.group(1) ??
          '',
    );
    final desc = _stripHtml(
      RegExp(r'''<div[^>]*class=["']description["'][^>]*>([\s\S]*?)</div>''')
              .firstMatch(html)
              ?.group(1) ??
          '',
    );
    final tags = RegExp(r'''href=["']/tags/[^"']+/["'][^>]*>([^<]+)</a>''')
        .allMatches(html)
        .map((m) => _decodeHtmlEntities(m.group(1)!.trim()))
        .where((t) => t.isNotEmpty && t != author)
        .toSet()
        .take(8)
        .toList();

    final updatedDate = ChapterClassifier.normalizeDate(
      RegExp(r'更新(?:日期|時間)[：:]?\s*([^<\s]+)')
              .firstMatch(html)
              ?.group(1) ??
          RegExp(r'20\d{2}[-/]\d{1,2}[-/]\d{1,2}').firstMatch(html)?.group(0),
    );

    return Manga(
      id: novelId,
      sourceId: id,
      title: title,
      url: detailUrl,
      coverUrl: _normalizeImageUrl(coverRaw, _baseUrl),
      author: author.isNotEmpty ? author : '未知作者',
      description: desc,
      status: html.contains('已完結') || html.contains('已完结') ? '已完結' : '連載中',
      tags: tags,
      lastUpdatedAt: updatedDate,
      isNovel: true,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final novelId = extractNovelId(url);
    final detailUrl = '$_baseUrl/detail/$novelId.html';
    final html = await _getHtml(detailUrl);
    return parseChapterListHtml(html: html, baseUrl: _baseUrl);
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async => const [];

  @override
  Future<NovelChapterContent> getNovelContent(String chapterUrl) async {
    final html = await _getHtml(chapterUrl, referer: '$_baseUrl/');
    return parseChapterContentHtml(
      html: html,
      baseUrl: _baseUrl,
      imageHeaders: imageHeaders,
    );
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Future<String> _getHtml(String url, {String? referer}) async {
    Object? lastError;
    final maxAttempts = _isInjectedDio ? 1 : 2;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      try {
        final response = await _dio.get<String>(
          url,
          options: Options(
            headers: _pageHeaders(referer: referer),
            responseType: ResponseType.plain,
          ),
        );
        if (response.statusCode == 200) {
          return response.data ?? '';
        }
        lastError = StateError('ESJ Zone 伺服器回應異常（HTTP ${response.statusCode}）');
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
    throw StateError('無法連線至 ESJ Zone');
  }

  static String _normalizeImageUrl(String rawUrl, String baseUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty || trimmed.startsWith('data:')) return '';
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
    if (trimmed.isEmpty) return AppConstants.defaultEsjZoneBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
