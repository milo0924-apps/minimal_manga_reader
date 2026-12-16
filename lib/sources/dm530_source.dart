import 'package:dio/dio.dart';

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/network/web_proxy.dart';
import '../core/text/chinese_converter.dart';
import '../models/anime_video_source.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/reader_settings.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Anime source adapter for 風車動漫 (`https://dm530.org`).
class Dm530Source extends MangaSource {
  Dm530Source({
    String baseUrl = AppConstants.defaultDm530BaseUrl,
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
                          '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
                  'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
                },
              ),
            );

  String _baseUrl;
  final Dio _dio;

  @override
  String get id => 'dm530';

  @override
  String get name => '風車動漫 (dm530)';

  @override
  AppContentMode get contentMode => AppContentMode.anime;

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) => _baseUrl = _normalizeBaseUrl(value);

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
        'Referer': '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'latest', label: '最新更新'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: '热血', label: '熱血'),
          SourceFilterOption(key: '奇幻', label: '奇幻'),
          SourceFilterOption(key: '冒险', label: '冒險'),
          SourceFilterOption(key: '恋爱', label: '戀愛'),
          SourceFilterOption(key: '搞笑', label: '搞笑'),
          SourceFilterOption(key: '科幻', label: '科幻'),
          SourceFilterOption(key: '校园', label: '校園'),
          SourceFilterOption(key: '悬疑', label: '懸疑'),
          SourceFilterOption(key: '治愈', label: '治癒'),
        ],
        initialSortKey: 'latest',
        initialGenreKey: '',
      );

  Future<String> _getHtml(String url) async {
    final resp = await _dio.get<String>(
      url,
      options: Options(
        headers: {
          ...imageHeaders,
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        },
        responseType: ResponseType.plain,
      ),
    );
    return resp.data ?? '';
  }

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final buf = StringBuffer('$_baseUrl/catalog?page=$page');
    if (filter.genreKey.isNotEmpty) {
      buf.write('&genre=${Uri.encodeQueryComponent(filter.genreKey)}');
    }
    final html = await _getHtml(buf.toString());
    return _parseCardList(html);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final q = keyword.trim();
    if (q.isEmpty) return browseManga(page: page);
    final simp = ChineseConverter.toSimplified(q);
    final html = await _getHtml(
      '$_baseUrl/search?q=${Uri.encodeQueryComponent(simp)}&page=$page',
    );
    return _parseCardList(html);
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final resolved = _absUrl(url);
    final html = await _getHtml(resolved);
    final idStr = _extractShowId(resolved);

    final title = _clean(
      RegExp(r'<span[^>]*class="names"[^>]*>(.*?)</span>', dotAll: true)
              .firstMatch(html)
              ?.group(1) ??
          RegExp(r'<title>(.*?)(?:-\s*风车动漫.*)?</title>', dotAll: true)
              .firstMatch(html)
              ?.group(1) ??
          '風車動漫 #$idStr',
    );

    final coverRaw = RegExp(
          r'<div[^>]*class="poster[^"]*"[^>]*>[\s\S]*?<img[^>]+src="([^"]+)"',
          dotAll: true,
        ).firstMatch(html)?.group(1) ??
        '/imgs/$idStr.jpg';

    final genreMatches = RegExp(
      r'href="/catalog\?genre=[^"]*"[^>]*>([^<]+)</a>',
    ).allMatches(html);
    final tags = <String>[
      for (final m in genreMatches)
        if (_clean(m.group(1) ?? '').isNotEmpty) _clean(m.group(1)!),
    ];

    final status = _clean(
      RegExp(r'<div[^>]*style="color:\s*red[^"]*"[^>]*>(.*?)</div>', dotAll: true)
              .firstMatch(html)
              ?.group(1) ??
          '連載中',
    );
    final premiered = RegExp(r'首播：\s*(\d{4}-\d{2}-\d{2})')
        .firstMatch(html)
        ?.group(1);
    final desc = _clean(
      RegExp(
            r'剧情简介[：:]\s*([\s\S]*?)</(?:p|div)>',
            dotAll: true,
          ).firstMatch(html)?.group(1) ??
          '',
    );

    return Manga(
      id: idStr,
      sourceId: id,
      title: title,
      url: resolved,
      coverUrl: _absUrl(coverRaw),
      author: '風車動漫',
      description: desc,
      status: status.isEmpty ? '連載中' : status,
      tags: tags,
      lastUpdatedAt: ChapterClassifier.normalizeDate(premiered),
      contentMode: AppContentMode.anime,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final resolved = _absUrl(url);
    final html = await _getHtml(resolved);
    final epPanels = RegExp(
      r'<div[^>]*class="ep-panel[^"]*"[^>]*>([\s\S]*?)</div>',
      dotAll: true,
    ).allMatches(html);

    final linkPattern = RegExp(
      r'''<a[^>]+href=['"](/watch/\d+\.html)['"][^>]*>(.*?)</a>''',
      dotAll: true,
    );

    Iterable<RegExpMatch> links = const [];
    for (final panel in epPanels) {
      final candidate = linkPattern.allMatches(panel.group(1) ?? '').toList();
      if (candidate.isNotEmpty) {
        links = candidate;
        break;
      }
    }
    if (links.isEmpty) {
      links = linkPattern.allMatches(html);
    }

    final seen = <String>{};
    final raw = <({String epId, String title, String url})>[];
    for (final m in links) {
      final path = m.group(1) ?? '';
      if (path.isEmpty || !seen.add(path)) continue;
      final epTitle = _clean(m.group(2) ?? '');
      raw.add((
        epId: _extractWatchId(path),
        title: epTitle.isEmpty ? '正片' : epTitle,
        url: _absUrl(path),
      ));
    }

    // dm530 typically lists newest -> oldest; reverse if looks descending
    final ordered = raw.length > 1 ? raw.reversed.toList() : raw;
    return [
      for (var i = 0; i < ordered.length; i++)
        Chapter(
          id: ordered[i].epId,
          title: ordered[i].title,
          url: ordered[i].url,
          index: i,
        ),
    ];
  }

  @override
  Future<AnimeVideoSource> getAnimeVideoSource(String episodeUrl) async {
    final resolved = _absUrl(episodeUrl);
    final html = await _getHtml(resolved);
    final parsed = parseVideoSourceFromWatchHtml(
      html,
      baseUrl: _baseUrl,
      pageUrl: resolved,
    );
    if (parsed == null) {
      throw StateError('風車動漫此集目前未提供可播放影片串流，請稍後重試或切換其他集數');
    }
    return parsed;
  }

  /// Extracts a direct playable `.m3u8` / `.mp4` stream (or standalone player iframe)
  /// from a `dm530.org/watch/{id}.html` page without opening the website UI.
  static AnimeVideoSource? parseVideoSourceFromWatchHtml(
    String html, {
    required String baseUrl,
    required String pageUrl,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);

    // 1. Primary: `<iframe ... src="/static/ck/index.html?url=<encoded>&t=m3u8|mp4">`
    final iframeMatches = RegExp(
      r'''<iframe[^>]+src=['"]([^'"]+)['"]''',
      caseSensitive: false,
    ).allMatches(html);

    String? fallbackExternalIframe;
    for (final m in iframeMatches) {
      final rawSrc = _decodeHtmlEntities(m.group(1) ?? '').trim();
      if (rawSrc.isEmpty) continue;
      final absSrc = _resolveStaticUrl(rawSrc, normalizedBase);
      final uri = Uri.tryParse(absSrc);
      if (uri != null && uri.queryParameters.containsKey('url')) {
        var decoded = uri.queryParameters['url']!.trim();
        // dm530's ck/index.html calls decodeURIComponent twice; handle double-encoded URLs safely.
        if (decoded.contains('%3A') || decoded.contains('%2F')) {
          try {
            decoded = Uri.decodeComponent(decoded);
          } catch (_) {}
        }
        if (decoded.startsWith('//')) {
          decoded = 'https:$decoded';
        }
        if (decoded.startsWith('http://') || decoded.startsWith('https://')) {
          final typeHint = (uri.queryParameters['t'] ?? '').toLowerCase();
          final lowerUrl = decoded.toLowerCase();
          final videoType = (typeHint == 'mp4' || lowerUrl.contains('.mp4'))
              ? AnimeVideoType.mp4
              : AnimeVideoType.hls;
          return AnimeVideoSource(
            streamUrl: decoded,
            type: videoType,
            pageUrl: pageUrl,
            noReferrer: true,
          );
        }
      }
      if (fallbackExternalIframe == null &&
          (absSrc.startsWith('https://') || absSrc.startsWith('http://')) &&
          !absSrc.contains('googlesyndication') &&
          !absSrc.contains('doubleclick')) {
        fallbackExternalIframe = absSrc;
      }
    }

    // 2. Fallback: direct `.m3u8` or `.mp4` URL embedded in HTML/JS.
    final directStream = RegExp(
      r'''https?://[^\s"'<>\\]+\.(?:m3u8|mp4)(?:\?[^\s"'<>\\]*)?''',
      caseSensitive: false,
    ).firstMatch(html)?.group(0);
    if (directStream != null && directStream.isNotEmpty) {
      final lower = directStream.toLowerCase();
      return AnimeVideoSource(
        streamUrl: directStream,
        type: lower.contains('.mp4') ? AnimeVideoType.mp4 : AnimeVideoType.hls,
        pageUrl: pageUrl,
        noReferrer: true,
      );
    }

    // 3. Fallback: standalone third-party iframe player URL.
    if (fallbackExternalIframe != null) {
      return AnimeVideoSource(
        streamUrl: fallbackExternalIframe,
        type: AnimeVideoType.embedIframe,
        pageUrl: pageUrl,
        noReferrer: true,
      );
    }

    return null;
  }

  static String _resolveStaticUrl(String raw, String normalizedBase) {
    if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
    if (raw.startsWith('//')) return 'https:$raw';
    if (raw.startsWith('/')) return '$normalizedBase$raw';
    return '$normalizedBase/$raw';
  }

  static String _decodeHtmlEntities(String raw) => raw
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) {
    throw UnsupportedError('動畫區來源請直接於網頁播放器觀看');
  }

  List<Manga> _parseCardList(String html) {
    final items = RegExp(
      r'<li[^>]*>([\s\S]*?)</li>',
      dotAll: true,
    ).allMatches(html);
    final seen = <String>{};
    final result = <Manga>[];

    for (final item in items) {
      final block = item.group(1) ?? '';
      final href =
          RegExp(r'href="(/show/\d+\.html)"').firstMatch(block)?.group(1);
      if (href == null || !seen.add(href)) continue;

      final showId = _extractShowId(href);
      final imgMatch = RegExp(
        r'<img[^>]+(?:src|data-src)="([^"]+)"',
      ).firstMatch(block);
      final cover = imgMatch?.group(1) ?? '/thumbnails/$showId.jpg';

      final title = _clean(
        RegExp(r'<h6[^>]*>([\s\S]*?)</h6>', dotAll: true)
                .firstMatch(block)
                ?.group(1) ??
            RegExp(r'title="([^"]+)"').firstMatch(block)?.group(1) ??
            RegExp(r'alt="([^"]+)"').firstMatch(block)?.group(1) ??
            '動畫 #$showId',
      );
      if (title.isEmpty) continue;

      final desc = _clean(
        RegExp(r'<p[^>]*>([\s\S]*?)</p>', dotAll: true)
                .firstMatch(block)
                ?.group(1) ??
            '',
      );

      result.add(
        Manga(
          id: showId,
          sourceId: id,
          title: title,
          url: _absUrl(href),
          coverUrl: _absUrl(cover),
          author: '風車動漫',
          description: desc,
          contentMode: AppContentMode.anime,
        ),
      );
    }
    return result;
  }

  String _absUrl(String raw) {
    final s = raw.trim();
    if (s.startsWith('http://') || s.startsWith('https://')) return s;
    if (s.startsWith('//')) return 'https:$s';
    if (s.startsWith('/')) return '$_baseUrl$s';
    return '$_baseUrl/$s';
  }

  static String _extractShowId(String url) =>
      RegExp(r'/show/(\d+)\.html').firstMatch(url)?.group(1) ??
      url.hashCode.toString();

  static String _extractWatchId(String url) =>
      RegExp(r'/watch/(\d+)\.html').firstMatch(url)?.group(1) ??
      url.hashCode.toString();

  static String _clean(String raw) => raw
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static String _normalizeBaseUrl(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return AppConstants.defaultDm530BaseUrl;
    return t.endsWith('/') ? t.substring(0, t.length - 1) : t;
  }
}
