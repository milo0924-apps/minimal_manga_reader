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

/// Dark Manga source adapter for 禁漫天堂 (JMComic / 18comic).
/// Defaults to the open mirror `https://18comic.ink` (configurable to
/// `https://18comic.vip` or other official mirrors in Settings).
/// Scrambled page images are automatically descrambled on GPU by `MangaPageImage`.
class JmComicSource extends MangaSource {
  JmComicSource({
    String baseUrl = AppConstants.defaultJmComicBaseUrl,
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
                  'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
                },
              ),
            );

  String _baseUrl;
  final Dio _dio;

  @override
  String get id => 'jmcomic';

  @override
  String get name => '禁漫天堂 (18comic)';

  @override
  AppContentMode get contentMode => AppContentMode.darkManga;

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
          SourceFilterOption(key: 'mr', label: '最新更新'),
          SourceFilterOption(key: 'mv', label: '最多觀看'),
          SourceFilterOption(key: 'tf', label: '最多愛心'),
          SourceFilterOption(key: 'mp', label: '最多圖片'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: 'uncensored', label: '無修正'),
          SourceFilterOption(key: 'doujin', label: '同人'),
          SourceFilterOption(key: 'single', label: '單本'),
          SourceFilterOption(key: 'hanman', label: '韓漫'),
          SourceFilterOption(key: 'short', label: '短篇'),
          SourceFilterOption(key: 'meiman', label: '美漫'),
          SourceFilterOption(key: 'another', label: '其他'),
        ],
        initialSortKey: 'mr',
        initialGenreKey: '',
        showFiltersDuringSearch: true,
      );

  Map<String, String> get _htmlHeaders => {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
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
    final sort = filter.sortKey.isNotEmpty ? filter.sortKey : 'mr';

    // Support direct JM numeric ID lookup (e.g. "1498803" or "JM1498803").
    final directIdMatch = RegExp(
      r'^(?:jm)?(\d{5,8})$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (directIdMatch != null && safePage == 1) {
      final aid = directIdMatch.group(1)!;
      try {
        final detail = await getMangaDetail('$_baseUrl/album/$aid/');
        return [detail];
      } catch (_) {}
    }

    late final Uri uri;
    if (trimmed.isNotEmpty) {
      final mainTag =
          (filter.genreKey == 'artist' || filter.genreKey == 'group') ? '2' : '0';
      final queryText = filter.genreKey == 'uncensored' &&
              !trimmed.contains('無修正') &&
              !trimmed.contains('无修正')
          ? '$trimmed 無修正'
          : trimmed;
      uri = Uri.parse('$_baseUrl/search/photos').replace(
        queryParameters: {
          'main_tag': mainTag,
          'search_query': queryText,
          'o': sort,
          'page': '$safePage',
        },
      );
    } else if (filter.genreKey == 'uncensored') {
      uri = Uri.parse('$_baseUrl/search/photos').replace(
        queryParameters: {
          'main_tag': '0',
          'search_query': '無修正',
          'o': sort,
          'page': '$safePage',
        },
      );
    } else {
      final cat = filter.genreKey.isNotEmpty &&
              filter.genreKey != 'artist' &&
              filter.genreKey != 'group'
          ? '/${filter.genreKey}'
          : '';
      uri = Uri.parse('$_baseUrl/albums$cat').replace(
        queryParameters: {
          'o': sort,
          'page': '$safePage',
        },
      );
    }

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
    return parseChapterListHtml(html, mangaUrl: fullUrl, baseUrl: _baseUrl);
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final fullUrl = _resolveUrl(chapterUrl, _baseUrl);
    final html = await _getHtml(fullUrl);
    if (isLoginGatedHtml(html)) {
      throw StateError(
        '此作品需登入禁漫天堂帳號後方可瀏覽，建議改用「網頁模式」登入或閱讀其他免登入作品。',
      );
    }
    final urls = parsePhotoImagesHtml(html, baseUrl: _baseUrl);
    final headers = imageHeaders;
    return [
      for (var i = 0; i < urls.length; i++)
        MangaPage(index: i, imageUrl: urls[i], headers: headers),
    ];
  }

  // ---------------------------------------------------------------------------
  // Static HTML Parsers (tested offline in unit tests)
  // ---------------------------------------------------------------------------

  static bool isLoginGatedHtml(String html) {
    final m = RegExp(r'<title>(.*?)</title>', dotAll: true, caseSensitive: false)
        .firstMatch(html);
    final title = (m?.group(1) ?? '').toLowerCase();
    return title.contains('login') || title.contains('登入');
  }

  static List<Manga> parseListHtml(
    String html, {
    String baseUrl = AppConstants.defaultJmComicBaseUrl,
  }) {
    final results = <Manga>[];
    final seen = <String>{};

    final parts = html.split('<div class="thumb-overlay-albums"');
    for (var i = 1; i < parts.length; i++) {
      final chunk = parts[i];
      final snippet = chunk.length > 2600 ? chunk.substring(0, 2600) : chunk;

      final linkMatch = RegExp(
        r'href="(/album/(\d+)/[^"]*)"',
        caseSensitive: false,
      ).firstMatch(snippet);
      if (linkMatch == null) continue;
      final href = linkMatch.group(1)!;
      final albumId = linkMatch.group(2)!;
      if (!seen.add(albumId)) continue;

      final titleAttr = RegExp(
        r'<img[^>]+(?:title|alt)="([^"]+)"',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(snippet)?.group(1);
      final titleSpan = RegExp(
        r'video-title[^>]*>(.*?)</span>',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(snippet)?.group(1);
      final title = _cleanText(titleSpan ?? titleAttr ?? 'JM$albumId');

      final cover = _extractBestCover(snippet, baseUrl);
      final authorMatch = RegExp(
        r'title-truncate[^>]*>.*?<a[^>]*>(.*?)</a>',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(snippet);
      final author = _cleanText(authorMatch?.group(1) ?? '');

      final tags = <String>[];
      for (final tm in RegExp(
        r'class="tag[^"]*"[^>]*>(.*?)</a>',
        dotAll: true,
        caseSensitive: false,
      ).allMatches(snippet)) {
        final t = _cleanText(tm.group(1) ?? '');
        if (t.isNotEmpty && !tags.contains(t) && tags.length < 6) {
          tags.add(t);
        }
      }

      results.add(
        Manga(
          id: albumId,
          sourceId: 'jmcomic',
          contentMode: AppContentMode.darkManga,
          title: title.isNotEmpty ? title : 'JM$albumId',
          coverUrl: cover,
          url: _resolveUrl(href, baseUrl),
          author: author.isNotEmpty ? '畫師：$author' : '禁漫天堂',
          status: 'JM$albumId',
          tags: tags,
        ),
      );
    }
    return results;
  }

  static Manga parseDetailHtml(
    String html, {
    required String mangaUrl,
    String baseUrl = AppConstants.defaultJmComicBaseUrl,
  }) {
    final albumId = _extractAlbumId(mangaUrl);
    final h1 = RegExp(r'<h1[^>]*>(.*?)</h1>', dotAll: true, caseSensitive: false)
        .firstMatch(html)
        ?.group(1);
    final title = _cleanText(h1 ?? 'JM$albumId');

    final updatedMatch = RegExp(
      r'更新日期\s*[:：]\s*(\d{4}-\d{2}-\d{2})',
    ).firstMatch(html);
    final createdMatch = RegExp(
      r'上架日期\s*[:：]\s*(\d{4}-\d{2}-\d{2})',
    ).firstMatch(html);
    final date = ChapterClassifier.normalizeDate(
      updatedMatch?.group(1) ?? createdMatch?.group(1),
    );

    final pagesMatch = RegExp(r'頁數\s*[:：]\s*(\d+)').firstMatch(html);
    final pageCount = pagesMatch?.group(1);

    final authors = _extractDataTypeLinks(html, 'author');
    final rawTags = _extractDataTypeLinks(html, 'tags');
    final works = _extractDataTypeLinks(html, 'works');

    final formattedTags = <String>[
      for (final a in authors) '畫師:$a',
      for (final w in works) w,
      for (final t in rawTags) t,
    ];
    final uniqueTags = <String>[];
    for (final t in formattedTags) {
      if (t.isNotEmpty && !uniqueTags.contains(t)) uniqueTags.add(t);
    }

    final cover = _extractAlbumCover(html, albumId, baseUrl);
    final descMatch = RegExp(
      r'敘述\s*[:：]\s*</h2>\s*(.*?)</(?:div|p)>',
      dotAll: true,
    ).firstMatch(html);
    final description = _cleanText(descMatch?.group(1) ?? '');

    return Manga(
      id: albumId.isNotEmpty ? albumId : mangaUrl,
      sourceId: 'jmcomic',
      contentMode: AppContentMode.darkManga,
      title: title.isNotEmpty ? title : 'JM$albumId',
      coverUrl: cover,
      url: mangaUrl,
      author: authors.isNotEmpty ? '畫師：${authors.join(', ')}' : '禁漫天堂',
      description: description,
      status: pageCount != null ? '共 $pageCount 頁 · JM$albumId' : 'JM$albumId',
      tags: uniqueTags,
      lastUpdatedAt: date,
    );
  }

  static List<Chapter> parseChapterListHtml(
    String html, {
    required String mangaUrl,
    String baseUrl = AppConstants.defaultJmComicBaseUrl,
  }) {
    final albumId = _extractAlbumId(mangaUrl);
    final chapters = <Chapter>[];
    final seen = <String>{};

    final epBlockMatch = RegExp(
      r'<div[^>]*class="[^"]*episode[^"]*"[^>]*>(.*?)</div>',
      dotAll: true,
      caseSensitive: false,
    ).firstMatch(html);

    if (epBlockMatch != null) {
      final block = epBlockMatch.group(1) ?? '';
      final linkRe = RegExp(
        r'<a[^>]+href="(/photo/(\d+)[^"]*)"[^>]*>(.*?)</a>',
        dotAll: true,
        caseSensitive: false,
      );
      for (final m in linkRe.allMatches(block)) {
        final href = m.group(1)!;
        final pid = m.group(2)!;
        if (!seen.add(pid)) continue;
        final rawText = _cleanText(m.group(3) ?? '');
        final dateMatch = RegExp(r'\d{4}-\d{2}-\d{2}').firstMatch(rawText);
        final title = rawText
            .replaceAll(RegExp(r'\d{4}-\d{2}-\d{2}'), '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        chapters.add(
          Chapter(
            id: pid,
            title: title.isNotEmpty ? title : '第 ${chapters.length + 1} 話',
            url: _resolveUrl(href, baseUrl),
            index: chapters.length,
            publishedAt: ChapterClassifier.normalizeDate(dateMatch?.group(0)),
          ),
        );
      }
    }

    if (chapters.isEmpty && albumId.isNotEmpty) {
      chapters.add(
        Chapter(
          id: albumId,
          title: '全一冊',
          url: '$baseUrl/photo/$albumId',
          index: 0,
        ),
      );
    }

    return chapters;
  }

  static List<String> parsePhotoImagesHtml(
    String html, {
    String baseUrl = AppConstants.defaultJmComicBaseUrl,
  }) {
    final urls = <String>[];
    final seen = <String>{};

    final imgRe = RegExp(
      r'(?:data-original|src)="(https?://[^"]+/media/photos/\d+/[^"]+)"',
      caseSensitive: false,
    );
    for (final m in imgRe.allMatches(html)) {
      final url = m.group(1)!.trim();
      if (url.contains('blank.jpg')) continue;
      if (seen.add(url)) {
        urls.add(url);
      }
    }
    return urls;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  static List<String> _extractDataTypeLinks(String html, String dataType) {
    final out = <String>[];
    final blockRe = RegExp(
      'data-type="$dataType"[^>]*>(.*?)</span>',
      dotAll: true,
      caseSensitive: false,
    );
    for (final bm in blockRe.allMatches(html)) {
      final inner = bm.group(1) ?? '';
      for (final am in RegExp(r'<a[^>]*>(.*?)</a>', dotAll: true)
          .allMatches(inner)) {
        final t = _cleanText(am.group(1) ?? '');
        if (t.isNotEmpty && !out.contains(t)) out.add(t);
      }
    }
    return out;
  }

  static String _extractBestCover(String snippet, String baseUrl) {
    for (final attr in const ['data-original', 'src']) {
      for (final m in RegExp('$attr="([^"]+)"', caseSensitive: false)
          .allMatches(snippet)) {
        final val = m.group(1)!.trim();
        if (val.isEmpty ||
            val.contains('blank.jpg') ||
            val.startsWith('data:')) {
          continue;
        }
        return _resolveUrl(val, baseUrl);
      }
    }
    return '';
  }

  static String _extractAlbumCover(String html, String albumId, String baseUrl) {
    if (albumId.isNotEmpty) {
      final direct = RegExp(
        '(https?://[^"]+/media/albums/${RegExp.escape(albumId)}[^"]*)',
        caseSensitive: false,
      ).firstMatch(html);
      if (direct != null) return direct.group(1)!;
    }
    final og = RegExp(
      r'<meta[^>]+property="og:image"[^>]+content="([^"]+)"',
      caseSensitive: false,
    ).firstMatch(html)?.group(1);
    if (og != null && og.isNotEmpty) return _resolveUrl(og, baseUrl);
    return '';
  }

  static String _extractAlbumId(String url) {
    final m = RegExp(r'/(?:album|photo)/(\d+)').firstMatch(url);
    return m?.group(1) ?? '';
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
    if (trimmed.isEmpty) return AppConstants.defaultJmComicBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  static String _cleanText(String raw) {
    return raw
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
