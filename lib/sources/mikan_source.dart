import 'package:dio/dio.dart';

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/network/web_proxy.dart';
import '../core/text/chinese_converter.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/reader_settings.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Anime source adapter for 蜜柑計劃 Mikan Project (`https://mikanani.me`).
class MikanSource extends MangaSource {
  MikanSource({
    String baseUrl = AppConstants.defaultMikanBaseUrl,
    Dio? dio,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _dio = dio ??
            WebProxy.createDio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 25),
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
  String get id => 'mikan';

  @override
  String get name => '蜜柑計劃 (Mikan)';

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
          SourceFilterOption(key: 'season', label: '本季新番'),
        ],
        genreOptions: [],
        initialSortKey: 'season',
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
    if (page > 1) return const [];
    final html = await _getHtml('$_baseUrl/');
    return _parseBangumiCards(html);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    if (page > 1) return const [];
    final q = keyword.trim();
    if (q.isEmpty) return browseManga(page: page);
    final simp = ChineseConverter.toSimplified(q);
    final html = await _getHtml(
      '$_baseUrl/Home/Search?searchstr=${Uri.encodeQueryComponent(simp)}',
    );
    return _parseBangumiCards(html);
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final resolved = _absUrl(url);
    final html = await _getHtml(resolved);
    final bId = _extractBangumiId(resolved);

    final rawTitle = RegExp(
          r'<p[^>]*class="bangumi-title"[^>]*>([\s\S]*?)(?:<a|</p>)',
          dotAll: true,
        ).firstMatch(html)?.group(1) ??
        RegExp(r'<title>(.*?)(?:\s*-\s*Mikan.*)?</title>', dotAll: true)
            .firstMatch(html)
            ?.group(1) ??
        '蜜柑番劇 #$bId';
    final title = _clean(rawTitle);

    final poster = RegExp(
          r'''class="bangumi-poster"[^>]*style="[^"]*url\(['"]?([^'")]+)['"]?\)''',
        ).firstMatch(html)?.group(1) ??
        RegExp(r'data-src="(/images/Bangumi/[^"]+)"')
            .firstMatch(html)
            ?.group(1) ??
        '';

    final infoMatches = RegExp(
      r'<p[^>]*class="bangumi-info"[^>]*>([\s\S]*?)</p>',
      dotAll: true,
    ).allMatches(html);
    final infos = [
      for (final m in infoMatches)
        if (_clean(m.group(1) ?? '').isNotEmpty) _clean(m.group(1)!),
    ];

    return Manga(
      id: bId,
      sourceId: id,
      title: title,
      url: resolved,
      coverUrl: poster.isEmpty ? '' : _absUrl(poster),
      author: '蜜柑計劃',
      description: infos.join('\n'),
      status: 'BT / 磁力訂閱',
      contentMode: AppContentMode.anime,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final resolved = _absUrl(url);
    final html = await _getHtml(resolved);

    final epMatches = RegExp(
      r'<a[^>]*class="magnet-link-wrap"[^>]*href="(/Home/Episode/([^"]+))"[^>]*>([\s\S]*?)</a>',
      dotAll: true,
    ).allMatches(html);

    final seen = <String>{};
    final raw = <({String epId, String title, String url})>[];
    for (final m in epMatches) {
      final path = m.group(1) ?? '';
      final epHash = m.group(2) ?? path;
      if (path.isEmpty || !seen.add(path)) continue;
      final epTitle = _clean(m.group(3) ?? '');
      raw.add((
        epId: epHash,
        title: epTitle.isEmpty ? epHash : epTitle,
        url: _absUrl(path),
      ));
    }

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
  Future<List<MangaPage>> getPageImages(String chapterUrl) {
    throw UnsupportedError('蜜柑計劃提供劇集種子／磁力頁，請於網頁檢視');
  }

  List<Manga> _parseBangumiCards(String html) {
    final items = RegExp(
      r'<li[^>]*>([\s\S]*?)</li>',
      dotAll: true,
    ).allMatches(html);
    final seen = <String>{};
    final result = <Manga>[];

    for (final item in items) {
      final block = item.group(1) ?? '';
      final bId = RegExp(r'/Home/Bangumi/(\d+)').firstMatch(block)?.group(1) ??
          RegExp(r'data-bangumiid="(\d+)"').firstMatch(block)?.group(1);
      if (bId == null || !seen.add(bId)) continue;

      final cover = RegExp(r'data-src="([^"]+)"').firstMatch(block)?.group(1) ??
          RegExp(r'src="(/images/Bangumi/[^"]+)"').firstMatch(block)?.group(1) ??
          '';
      final title = _clean(
        RegExp(r'class="an-text"[^>]*title="([^"]+)"')
                .firstMatch(block)
                ?.group(1) ??
            RegExp(r'class="an-text"[^>]*>([\s\S]*?)</div>', dotAll: true)
                .firstMatch(block)
                ?.group(1) ??
            '',
      );
      if (title.isEmpty) continue;

      final dateRaw = _clean(
        RegExp(r'class="date-text"[^>]*>([\s\S]*?)</div>', dotAll: true)
                .firstMatch(block)
                ?.group(1) ??
            '',
      );
      final normalizedDate = ChapterClassifier.normalizeDate(
        RegExp(r'(\d{4}/\d{2}/\d{2})').firstMatch(dateRaw)?.group(1),
      );

      result.add(
        Manga(
          id: bId,
          sourceId: id,
          title: title,
          url: '$_baseUrl/Home/Bangumi/$bId',
          coverUrl: cover.isEmpty ? '' : _absUrl(cover),
          author: '蜜柑計劃',
          latestChapterTitle: dateRaw.isEmpty ? null : dateRaw,
          lastUpdatedAt: normalizedDate,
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

  static String _extractBangumiId(String url) =>
      RegExp(r'/Home/Bangumi/(\d+)').firstMatch(url)?.group(1) ??
      url.hashCode.toString();

  static String _clean(String raw) {
    final decoded = raw
        .replaceAllMapped(
          RegExp(r'&#x([0-9a-fA-F]+);'),
          (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
        )
        .replaceAllMapped(
          RegExp(r'&#(\d+);'),
          (m) => String.fromCharCode(int.parse(m.group(1)!)),
        );
    return decoded
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String _normalizeBaseUrl(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return AppConstants.defaultMikanBaseUrl;
    return t.endsWith('/') ? t.substring(0, t.length - 1) : t;
  }
}
