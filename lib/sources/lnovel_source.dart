import 'package:dio/dio.dart';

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

/// Public HTML Light Novel adapter for LNovel (`https://lnovel.tw`).
///
/// Features:
/// - Clean Traditional Chinese catalog directly accessible without CAPTCHA or
///   Cloudflare challenge pages.
/// - Supports ongoing/completed status filters, popularity/update sorting,
///   23 genre categories, keyword search (`q[name_cont]`), volume-accordion
///   chapter lists, and full text + WebP illustration chapters.
class LnovelSource extends MangaSource {
  LnovelSource({
    String baseUrl = AppConstants.defaultLnovelBaseUrl,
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
  String get id => 'lnovel';

  @override
  String get name => '輕小說百科 (LNovel)';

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
        'Accept': 'image/webp,image/jpeg,image/png,image/*,*/*;q=0.8',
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
        initialSortKey: 'ongoing',
        sortOptions: [
          SourceFilterOption(key: 'ongoing', label: '連載中'),
          SourceFilterOption(key: 'ongoing_readings', label: '連載人氣'),
          SourceFilterOption(key: 'updated', label: '全部更新'),
          SourceFilterOption(key: 'readings', label: '閱讀人氣'),
          SourceFilterOption(key: 'completed', label: '已完結'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: '3', label: '校園'),
          SourceFilterOption(key: '1', label: '愛情'),
          SourceFilterOption(key: '6', label: '冒險'),
          SourceFilterOption(key: '10', label: '搞笑'),
          SourceFilterOption(key: '15', label: '奇幻'),
          SourceFilterOption(key: '2', label: '魔法'),
          SourceFilterOption(key: '17', label: '異界'),
          SourceFilterOption(key: '18', label: '穿越'),
          SourceFilterOption(key: '8', label: '偵探'),
          SourceFilterOption(key: '4', label: '科幻'),
          SourceFilterOption(key: '12', label: '後宮'),
          SourceFilterOption(key: '5', label: '神鬼'),
          SourceFilterOption(key: '11', label: '格鬥'),
          SourceFilterOption(key: '7', label: '恐怖'),
          SourceFilterOption(key: '20', label: '百合'),
          SourceFilterOption(key: '16', label: '戰爭'),
          SourceFilterOption(key: '14', label: '異能'),
          SourceFilterOption(key: '21', label: '治癒'),
          SourceFilterOption(key: '19', label: '機戰'),
          SourceFilterOption(key: '23', label: '勵志'),
          SourceFilterOption(key: '13', label: '都市'),
          SourceFilterOption(key: '22', label: '歷史'),
          SourceFilterOption(key: '9', label: '其它'),
        ],
      );

  // ---------------------------------------------------------------------------
  // Static testable helpers
  // ---------------------------------------------------------------------------

  static String extractBookId(String urlOrId) {
    final trimmed = urlOrId.trim();
    final match = RegExp(r'/books-(\d+)').firstMatch(trimmed);
    if (match != null) return match.group(1)!;
    return trimmed.replaceAll(RegExp(r'[^0-9]'), '');
  }

  static String extractChapterId(String urlOrId) {
    final trimmed = urlOrId.trim();
    final match = RegExp(r'/chapters-(\d+)').firstMatch(trimmed);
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
    final params = <String>[];

    final sortKey = filter.sortKey.isNotEmpty ? filter.sortKey : 'ongoing';
    if (sortKey == 'ongoing' || sortKey == 'ongoing_readings') {
      params.add('q%5Bstatus_eq%5D=ongoing');
    } else if (sortKey == 'completed') {
      params.add('q%5Bstatus_eq%5D=completed');
    }

    if (sortKey == 'readings' || sortKey == 'ongoing_readings') {
      params.add('q%5Bsorts%5D=readings_count+desc');
    }

    if (filter.genreKey.isNotEmpty) {
      params.add(
        'q%5Bgenres_id_eq%5D=${Uri.encodeQueryComponent(filter.genreKey)}',
      );
    }

    if (safePage > 1) {
      params.add('page=$safePage');
    }

    return params.isEmpty
        ? '$base/books'
        : '$base/books?${params.join('&')}';
  }

  static List<Manga> parseBookListHtml({
    required String html,
    required String baseUrl,
    int requestedPage = 1,
    String sourceId = 'lnovel',
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);

    // Guard against pagination clamp/wrap if requesting past the last page.
    if (requestedPage > 1) {
      final activePageMatch = RegExp(
        r'''<li[^>]*class=["']page-item active["'][^>]*>\s*<a[^>]*>(\d+)</a>''',
      ).firstMatch(html);
      final activePage = int.tryParse(activePageMatch?.group(1) ?? '');
      if (activePage != null && activePage != requestedPage) {
        return const [];
      }
    }

    final results = <Manga>[];
    final seenIds = <String>{};

    final cardPattern = RegExp(
      r'''<a[^>]*href=["'](/books-(\d+))["'][^>]*>([\s\S]*?)</a>''',
    );

    for (final m in cardPattern.allMatches(html)) {
      final relHref = m.group(1)!;
      final bookId = m.group(2)!;
      final inner = m.group(3)!;

      // Require thumbnail <img> inside the card anchor so inline text links
      // in descriptions/breadcrumbs are ignored.
      final imgRaw = RegExp(r'''<img[^>]*src=["']([^"']+)["']''')
          .firstMatch(inner)
          ?.group(1);
      if (imgRaw == null || imgRaw.isEmpty) continue;

      final title = _stripHtml(
        inner.replaceAll(RegExp(r'<span[\s\S]*?</span>'), ''),
      );
      if (title.isEmpty) continue;
      if (!seenIds.add(bookId)) continue;

      results.add(
        Manga(
          id: bookId,
          sourceId: sourceId,
          title: title,
          url: '$normalizedBase$relHref',
          coverUrl: _normalizeImageUrl(imgRaw, normalizedBase),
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
    final volumesIdx = html.indexOf('id="volumes"');
    final slice = volumesIdx >= 0 ? html.substring(volumesIdx) : html;

    final chapters = <Chapter>[];
    final seenUrls = <String>{};

    final itemPattern = RegExp(
      r'''<div[^>]*class=["']accordion-item["'][^>]*>([\s\S]*?)</div>\s*</div>\s*</div>''',
    );
    final items = itemPattern.allMatches(slice).toList();

    if (items.isNotEmpty) {
      for (final item in items) {
        final itemHtml = item.group(1)!;
        final volTitle = _stripHtml(
          RegExp(r'''<h3[^>]*class=["']accordion-header["'][^>]*>[\s\S]*?<a[^>]*>([\s\S]*?)</a>''')
                  .firstMatch(itemHtml)
                  ?.group(1) ??
              '',
        );

        final groupMatch = RegExp(
          r'''<div[^>]*class=["']list-group[^"']*["'][^>]*>([\s\S]*)''',
        ).firstMatch(itemHtml);
        final listHtml = groupMatch?.group(1) ?? itemHtml;

        for (final chMatch in RegExp(
          r'''<a[^>]*href=["'](/chapters-(\d+))["'][^>]*>([\s\S]*?)</a>''',
        ).allMatches(listHtml)) {
          final relUrl = chMatch.group(1)!;
          final chId = chMatch.group(2)!;
          var chTitle = _stripHtml(chMatch.group(3)!);
          if (chTitle.isEmpty) continue;

          final fullUrl = '$normalizedBase$relUrl';
          if (!seenUrls.add(fullUrl)) continue;

          if (volTitle.isNotEmpty && !chTitle.startsWith(volTitle)) {
            chTitle = '$volTitle · $chTitle';
          }

          chapters.add(
            Chapter(
              id: chId,
              title: chTitle,
              url: fullUrl,
              index: chapters.length,
            ),
          );
        }
      }
      if (chapters.isNotEmpty) return chapters;
    }

    // Fallback scan for flat chapter links.
    for (final chMatch in RegExp(
      r'''<a[^>]*class=["'][^"']*list-group-item[^"']*["'][^>]*href=["'](/chapters-(\d+))["'][^>]*>([\s\S]*?)</a>''',
    ).allMatches(slice)) {
      final relUrl = chMatch.group(1)!;
      final chId = chMatch.group(2)!;
      final chTitle = _stripHtml(chMatch.group(3)!);
      if (chTitle.isEmpty) continue;
      final fullUrl = '$normalizedBase$relUrl';
      if (!seenUrls.add(fullUrl)) continue;
      chapters.add(
        Chapter(
          id: chId,
          title: chTitle,
          url: fullUrl,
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
    final volTitle = _stripHtml(
      RegExp(r'''<div[^>]*class=["'][^"']*card-header["'][^>]*>([\s\S]*?)</div>''')
              .firstMatch(html)
              ?.group(1) ??
          '',
    );
    final chTitle = _stripHtml(
      RegExp(r'''<h1[^>]*class=["'][^"']*h3[^"']*["'][^>]*>([\s\S]*?)</h1>''')
              .firstMatch(html)
              ?.group(1) ??
          '正文',
    );
    final fullTitle = volTitle.isNotEmpty && !chTitle.startsWith(volTitle)
        ? '$volTitle · $chTitle'
        : chTitle;

    // Narrow down to the primary article body inside `<main class="col-lg-8">`.
    final articleMatch =
        RegExp(r'''<article[^>]*class=["']card mb-4["'][^>]*>([\s\S]*?)</article>''')
            .firstMatch(html);
    final articleHtml = articleMatch?.group(1) ?? html;

    final contentMatch = RegExp(
      r'''<div[^>]*id=["']chaptersShowContent["'][^>]*>([\s\S]*?)</div>''',
    ).firstMatch(articleHtml);
    final contentInner = contentMatch?.group(1) ?? '';

    final paragraphs = <String>[];
    for (final p in RegExp(r'<p[^>]*>([\s\S]*?)</p>').allMatches(contentInner)) {
      final clean = _stripHtml(p.group(1)!);
      if (clean.isNotEmpty) paragraphs.add(clean);
    }

    final sections = <NovelSection>[];
    if (paragraphs.isNotEmpty) {
      sections.add(
        NovelSection(
          title: chTitle.isNotEmpty ? chTitle : '正文',
          text: paragraphs.join('\n\n'),
        ),
      );
    }

    final seenImgs = <String>{};
    for (final img in RegExp(r'<img[^>]+>').allMatches(articleHtml)) {
      final tag = img.group(0)!;
      final raw = RegExp(r'''src=["']([^"']+)["']''').firstMatch(tag)?.group(1) ??
          '';
      final url = _normalizeImageUrl(raw, normalizedBase);
      if (url.isNotEmpty && seenImgs.add(url)) {
        sections.add(
          NovelSection(title: '插圖 ${seenImgs.length}', imageUrl: url),
        );
      }
    }

    return NovelChapterContent(
      title: fullTitle.isNotEmpty ? fullTitle : '正文',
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
    return parseBookListHtml(
      html: html,
      baseUrl: _baseUrl,
      requestedPage: page,
      sourceId: id,
    );
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(page: page);
    }
    final safePage = page < 1 ? 1 : page;
    for (final variant in ChineseConverter.buildSearchVariants(trimmed)) {
      final encoded = Uri.encodeQueryComponent(variant);
      final url = safePage > 1
          ? '$_baseUrl/books?q%5Bname_cont%5D=$encoded&page=$safePage'
          : '$_baseUrl/books?q%5Bname_cont%5D=$encoded';
      final html = await _getHtml(url);
      final list = parseBookListHtml(
        html: html,
        baseUrl: _baseUrl,
        requestedPage: safePage,
        sourceId: id,
      );
      if (list.isNotEmpty) return list;
    }
    return const [];
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final bookId = extractBookId(url);
    final detailUrl = '$_baseUrl/books-$bookId';
    final html = await _getHtml(detailUrl);

    final article = RegExp(
          r'''<article[^>]*class=["']card mb-4["'][^>]*>([\s\S]*?)</article>''',
        ).firstMatch(html)?.group(1) ??
        html;

    final title = _stripHtml(
      RegExp(r'''<h1[^>]*class=["']h3["'][^>]*>([\s\S]*?)</h1>''')
              .firstMatch(article)
              ?.group(1) ??
          '輕小說 #$bookId',
    );
    final coverRaw = RegExp(r'''<img[^>]*src=["']([^"']+)["']''')
            .firstMatch(article)
            ?.group(1) ??
        '';
    final author = _stripHtml(
      RegExp(r'''<dt[^>]*>作者</dt>\s*<dd[^>]*>([\s\S]*?)</dd>''')
              .firstMatch(article)
              ?.group(1) ??
          '',
    );
    final genresHtml =
        RegExp(r'''<dt[^>]*>類別</dt>\s*<dd[^>]*>([\s\S]*?)</dd>''')
                .firstMatch(article)
                ?.group(1) ??
            '';
    final tags = RegExp(r'''<a[^>]*>([^<]+)</a>''')
        .allMatches(genresHtml)
        .map((m) => _decodeHtmlEntities(m.group(1)!.trim()))
        .where((t) => t.isNotEmpty)
        .toList();

    final statusText = _stripHtml(
      RegExp(r'''<dt[^>]*>狀態</dt>\s*<dd[^>]*>([\s\S]*?)</dd>''')
              .firstMatch(article)
              ?.group(1) ??
          '',
    );
    final updatedRaw = _stripHtml(
      RegExp(r'''<dt[^>]*>更新</dt>\s*<dd[^>]*>([\s\S]*?)</dd>''')
              .firstMatch(article)
              ?.group(1) ??
          '',
    );

    final introSection = RegExp(
          r'''<h2[^>]*>簡介</h2>([\s\S]*?)(?:<h2[^>]*>分卷</h2>|$)''',
        ).firstMatch(article)?.group(1) ??
        '';
    final descParagraphs = RegExp(r'<p[^>]*>([\s\S]*?)</p>')
        .allMatches(introSection)
        .map((m) => _stripHtml(m.group(1)!))
        .where((p) => p.isNotEmpty)
        .join('\n\n');

    return Manga(
      id: bookId,
      sourceId: id,
      title: title,
      url: detailUrl,
      coverUrl: _normalizeImageUrl(coverRaw, _baseUrl),
      author: author.isNotEmpty ? author : '未知作者',
      description: descParagraphs,
      status: statusText.contains('完結') || statusText.contains('完结')
          ? '已完結'
          : '連載中',
      tags: tags,
      lastUpdatedAt: ChapterClassifier.normalizeDate(updatedRaw),
      isNovel: true,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final bookId = extractBookId(url);
    final detailUrl = '$_baseUrl/books-$bookId';
    final html = await _getHtml(detailUrl);
    return parseChapterListHtml(html: html, baseUrl: _baseUrl);
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async => const [];

  @override
  Future<NovelChapterContent> getNovelContent(String chapterUrl) async {
    final chId = extractChapterId(chapterUrl);
    final targetUrl = chId.isNotEmpty
        ? '$_baseUrl/chapters-$chId'
        : (chapterUrl.startsWith('http')
            ? chapterUrl
            : '$_baseUrl${chapterUrl.startsWith('/') ? '' : '/'}$chapterUrl');
    final html = await _getHtml(targetUrl, referer: '$_baseUrl/');
    return parseChapterContentHtml(
      html: html,
      baseUrl: _baseUrl,
      imageHeaders: imageHeaders,
    );
  }

  // ---------------------------------------------------------------------------
  // Internal HTTP / text helpers
  // ---------------------------------------------------------------------------

  Future<String> _getHtml(String url, {String? referer}) async {
    final response = await _dio.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: _pageHeaders(referer: referer),
      ),
    );
    final code = response.statusCode ?? 0;
    if (code >= 400) {
      throw Exception('HTTP $code ($url)');
    }
    return response.data ?? '';
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return AppConstants.defaultLnovelBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  static String _normalizeImageUrl(String raw, String baseUrl) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    if (trimmed.startsWith('/')) return '$baseUrl$trimmed';
    return '$baseUrl/$trimmed';
  }

  static String _stripHtml(String raw) {
    final text = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(?:p|div|li|h\d)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    return _decodeHtmlEntities(text)
        .replaceAll(RegExp(r'[ \t\r]+'), ' ')
        .replaceAll(RegExp(r'\n+'), '\n')
        .trim();
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1)!);
          return code != null ? String.fromCharCode(code) : m.group(0)!;
        })
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
          final code = int.tryParse(m.group(1)!, radix: 16);
          return code != null ? String.fromCharCode(code) : m.group(0)!;
        });
  }

  @override
  void close() {
    if (!_isInjectedDio) {
      _dio.close();
    }
  }
}
