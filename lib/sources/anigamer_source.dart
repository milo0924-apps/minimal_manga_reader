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

/// Anime source adapter for 巴哈姆特動畫瘋 (`https://ani.gamer.com.tw`).
/// Direct video playback inside WebView/Browser depends on Taiwan region/account;
/// catalog browsing, search, episode metadata, and bookshelf bookmarking work directly.
class AniGamerSource extends MangaSource {
  AniGamerSource({
    String baseUrl = AppConstants.defaultAniGamerBaseUrl,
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
  String get id => 'anigamer';

  @override
  String get name => '巴哈姆特動畫瘋';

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
          SourceFilterOption(key: '1', label: '最新更新'),
          SourceFilterOption(key: '2', label: '年份排序'),
          SourceFilterOption(key: '3', label: '人氣排序'),
        ],
        genreOptions: [],
        initialSortKey: '1',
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
    final sort = filter.sortKey.isEmpty ? '1' : filter.sortKey;
    final html = await _getHtml('$_baseUrl/animeList.php?page=$page&sort=$sort');
    return _parseThemeList(html);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    if (page > 1) return const [];
    final q = keyword.trim();
    if (q.isEmpty) return browseManga(page: page);
    final trad = ChineseConverter.toTraditional(q);
    final html = await _getHtml(
      '$_baseUrl/search.php?keyword=${Uri.encodeQueryComponent(trad)}',
    );
    return _parseThemeList(html);
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final resolved = _absUrl(url);
    final html = await _getHtml(resolved);
    final sn = _extractSn(resolved);

    final rawTitle = RegExp(r'property="og:title"\s+content="([^"]+)"')
            .firstMatch(html)
            ?.group(1) ??
        RegExp(r'<div class="anime_name"[\s\S]*?<h1>(.*?)</h1>', dotAll: true)
            .firstMatch(html)
            ?.group(1) ??
        '動畫瘋 #$sn';
    final title = _clean(rawTitle)
        .replaceAll(RegExp(r'\s*\[\d+(?:\.\d+)?\]\s*線上看$'), '')
        .replaceAll(RegExp(r'\s*線上看$'), '')
        .trim();

    final cover = RegExp(r'property="og:image"\s+content="([^"]+)"')
            .firstMatch(html)
            ?.group(1) ??
        '';
    final desc = _clean(
      RegExp(r'property="og:description"\s+content="([^"]+)"')
              .firstMatch(html)
              ?.group(1) ??
          '',
    );
    final uploadDate = RegExp(r'上架時間：\s*(\d{4}/\d{2}/\d{2})')
        .firstMatch(html)
        ?.group(1);

    return Manga(
      id: sn,
      sourceId: id,
      title: title,
      url: resolved,
      coverUrl: cover,
      author: '巴哈姆特動畫瘋',
      description: desc,
      status: '動畫瘋',
      lastUpdatedAt: ChapterClassifier.normalizeDate(uploadDate),
      contentMode: AppContentMode.anime,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final resolved = _absUrl(url);
    final html = await _getHtml(resolved);
    final seasonHtml = RegExp(
      r'<section class="season">([\s\S]*?)</section>',
      dotAll: true,
    ).firstMatch(html)?.group(1);

    final episodes = <Chapter>[];
    if (seasonHtml != null) {
      final links = RegExp(
        r'''<a[^>]+href=['"]\?sn=(\d+)['"][^>]*>(.*?)</a>''',
        dotAll: true,
      ).allMatches(seasonHtml);
      final seen = <String>{};
      for (final m in links) {
        final sn = m.group(1) ?? '';
        if (sn.isEmpty || !seen.add(sn)) continue;
        final label = _clean(m.group(2) ?? '');
        final epTitle = label.isEmpty
            ? '第 ${episodes.length + 1} 集'
            : (RegExp(r'^\d+(?:\.\d+)?$').hasMatch(label)
                ? '第 $label 集'
                : label);
        episodes.add(
          Chapter(
            id: sn,
            title: epTitle,
            url: '$_baseUrl/animeVideo.php?sn=$sn',
            index: episodes.length,
          ),
        );
      }
    }

    if (episodes.isEmpty) {
      final fallbackSn = _extractSn(resolved);
      final targetUrl = resolved.contains('animeVideo.php')
          ? resolved
          : '$_baseUrl/animeVideo.php?sn=$fallbackSn';
      episodes.add(
        Chapter(
          id: fallbackSn,
          title: '觀看動畫',
          url: targetUrl,
          index: 0,
        ),
      );
    }

    return episodes;
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) {
    throw UnsupportedError('動畫區來源請直接於網頁播放器觀看');
  }

  List<Manga> _parseThemeList(String html) {
    final cards = RegExp(
      r'''<a[^>]+href=['"]((?:animeRef|animeVideo)\.php\?sn=\d+)['"][^>]*class=['"]theme-list-main['"][^>]*>([\s\S]*?)</a>''',
      dotAll: true,
    ).allMatches(html);

    final seen = <String>{};
    final list = <Manga>[];
    for (final c in cards) {
      final href = c.group(1) ?? '';
      if (href.isEmpty || !seen.add(href)) continue;
      final body = c.group(2) ?? '';

      final title = _clean(
        RegExp(r'''class=['"]theme-name['"][^>]*>([\s\S]*?)</p>''', dotAll: true)
                .firstMatch(body)
                ?.group(1) ??
            RegExp(r'''alt=['"]([^'"]+)['"]''').firstMatch(body)?.group(1) ??
            '',
      );
      if (title.isEmpty) continue;

      final cover = RegExp(r'''data-src=['"]([^'"]+)['"]''')
              .firstMatch(body)
              ?.group(1) ??
          '';
      final epLabel = _clean(
        RegExp(r'''class=['"]theme-number['"][^>]*>([\s\S]*?)</span>''', dotAll: true)
                .firstMatch(body)
                ?.group(1) ??
            '',
      );
      final yearLabel = _clean(
        RegExp(r'''class=['"]theme-time['"][^>]*>([\s\S]*?)</p>''', dotAll: true)
                .firstMatch(body)
                ?.group(1) ??
            '',
      );

      list.add(
        Manga(
          id: _extractSn(href),
          sourceId: id,
          title: title,
          url: _absUrl(href),
          coverUrl: cover,
          author: yearLabel.isEmpty ? '巴哈姆特動畫瘋' : yearLabel,
          latestChapterTitle: epLabel.isEmpty ? null : epLabel,
          contentMode: AppContentMode.anime,
        ),
      );
    }
    return list;
  }

  String _absUrl(String raw) {
    final s = raw.trim();
    if (s.startsWith('http://') || s.startsWith('https://')) return s;
    if (s.startsWith('/')) return '$_baseUrl$s';
    return '$_baseUrl/$s';
  }

  static String _extractSn(String url) =>
      RegExp(r'sn=(\d+)').firstMatch(url)?.group(1) ?? url.hashCode.toString();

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
    if (t.isEmpty) return AppConstants.defaultAniGamerBaseUrl;
    return t.endsWith('/') ? t.substring(0, t.length - 1) : t;
  }
}
