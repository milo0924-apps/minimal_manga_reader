import 'dart:convert';

import 'package:dio/dio.dart';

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

/// Anime source adapter for ギリギリ愛 · GiriGiri (`https://ani.girigirilove.com`).
///
/// Uses the official public JSON API (`https://m3u8.girigirilove.com/api.php`)
/// and extracts direct `.m3u8` HLS streams (preferring Traditional Chinese `cht`
/// subtitles when available) for instant zero-redirect in-app playback.
class GirigiriSource extends MangaSource {
  GirigiriSource({
    String baseUrl = AppConstants.defaultGirigiriBaseUrl,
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
                  'Accept': 'application/json, text/plain, */*',
                  'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.8',
                },
              ),
            );

  static const int _pageSize = 24;
  static const String _defaultApiOrigin = 'https://m3u8.girigirilove.com';
  static const String _defaultImageCdn = 'https://jpg.girigirilove.com';

  String _baseUrl;
  final Dio _dio;

  @override
  String get id => 'girigiri';

  @override
  String get name => 'GiriGiri 愛動漫';

  @override
  AppContentMode get contentMode => AppContentMode.anime;

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) => _baseUrl = _normalizeBaseUrl(value);

  String get _apiBaseUrl {
    final uri = Uri.tryParse(_baseUrl);
    if (uri != null && uri.host.toLowerCase().contains('girigirilove.com')) {
      return '$_defaultApiOrigin/api.php';
    }
    if (_baseUrl.endsWith('/api.php')) return _baseUrl;
    return '$_baseUrl/api.php';
  }

  @override
  Map<String, String> get imageHeaders => const {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: '', label: '最新更新'),
          SourceFilterOption(key: 'hits', label: '人氣最高'),
          SourceFilterOption(key: 'score', label: '評分最高'),
          SourceFilterOption(key: 'season', label: '本季新番'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: '奇幻', label: '奇幻'),
          SourceFilterOption(key: '异世界', label: '異世界'),
          SourceFilterOption(key: '热血', label: '熱血'),
          SourceFilterOption(key: '冒险', label: '冒險'),
          SourceFilterOption(key: '恋爱', label: '戀愛'),
          SourceFilterOption(key: '喜剧', label: '喜劇'),
          SourceFilterOption(key: '日常', label: '日常'),
          SourceFilterOption(key: '校园', label: '校園'),
          SourceFilterOption(key: '动作', label: '動作'),
          SourceFilterOption(key: '科幻', label: '科幻'),
          SourceFilterOption(key: '悬疑', label: '懸疑'),
          SourceFilterOption(key: '后宫', label: '後宮'),
          SourceFilterOption(key: '百合', label: '百合'),
          SourceFilterOption(key: '机甲', label: '機甲'),
          SourceFilterOption(key: '剧情', label: '劇情'),
        ],
        genreOptionsBySortKey: {
          'season': [
            SourceFilterOption(key: '', label: '全部新番'),
            SourceFilterOption(key: 'weekday:1', label: '週一新番'),
            SourceFilterOption(key: 'weekday:2', label: '週二新番'),
            SourceFilterOption(key: 'weekday:3', label: '週三新番'),
            SourceFilterOption(key: 'weekday:4', label: '週四新番'),
            SourceFilterOption(key: 'weekday:5', label: '週五新番'),
            SourceFilterOption(key: 'weekday:6', label: '週六新番'),
            SourceFilterOption(key: 'weekday:7', label: '週日新番'),
          ],
        },
        initialSortKey: '',
        initialGenreKey: '',
      );

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    final resp = await _dio.get<String>(
      '$_apiBaseUrl/$path',
      queryParameters: query,
      options: Options(
        headers: {
          ...imageHeaders,
          'Accept': 'application/json',
          'Referer': '$_baseUrl/',
          'Origin': _baseUrl,
        },
        responseType: ResponseType.plain,
      ),
    );
    final raw = resp.data ?? '';
    if (raw.trim().isEmpty) return const {};
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    return const {};
  }

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final safePage = page < 1 ? 1 : page;
    if (filter.sortKey == 'season' || filter.genreKey.startsWith('weekday:')) {
      if (safePage > 1) return const [];
      int? targetWeek;
      if (filter.genreKey.startsWith('weekday:')) {
        final parsed = int.tryParse(filter.genreKey.substring(8).trim());
        if (parsed != null && parsed >= 1 && parsed <= 7) {
          targetWeek = parsed;
        }
      }
      final data = await _getJson('App2/weekList');
      return parseWeekListJson(data, week: targetWeek, baseUrl: _baseUrl);
    }
    final data = await _getJson(
      'Vod/get_list',
      query: {
        'offset': (safePage - 1) * _pageSize,
        'limit': _pageSize,
        if (filter.sortKey.isNotEmpty) 'orderby': filter.sortKey,
        if (filter.genreKey.isNotEmpty) 'vod_class': filter.genreKey,
      },
    );
    return parseVodListJson(data, baseUrl: _baseUrl);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final q = keyword.trim();
    if (q.isEmpty) return browseManga(page: page);
    final safePage = page < 1 ? 1 : page;
    final simplified = ChineseConverter.toSimplified(q);

    final primary = await _getJson(
      'Vod/get_list',
      query: {
        'offset': (safePage - 1) * _pageSize,
        'limit': _pageSize,
        'vod_name': simplified,
      },
    );
    final items = parseVodListJson(primary, baseUrl: _baseUrl);
    if (items.isNotEmpty || simplified == q || safePage > 1) {
      return items;
    }

    final fallback = await _getJson(
      'Vod/get_list',
      query: {
        'offset': 0,
        'limit': _pageSize,
        'vod_name': q,
      },
    );
    return parseVodListJson(fallback, baseUrl: _baseUrl);
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final vodId = extractVodId(url);
    if (vodId.isEmpty) {
      throw FormatException('無效的 GiriGiri 動畫網址：$url');
    }
    final data = await _getJson('Vod/get_detail', query: {'vod_id': vodId});
    final info = data['info'];
    if (info is! Map) {
      throw StateError('無法載入 GiriGiri 動畫詳情（#$vodId）');
    }
    return parseVodItem(
      Map<String, dynamic>.from(info),
      baseUrl: _baseUrl,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final vodId = extractVodId(url);
    if (vodId.isEmpty) return const [];
    final data = await _getJson('Vod/get_detail', query: {'vod_id': vodId});
    final info = data['info'];
    if (info is! Map) return const [];
    return parseEpisodesFromDetail(Map<String, dynamic>.from(info));
  }

  @override
  Future<AnimeVideoSource> getAnimeVideoSource(String episodeUrl) async {
    final trimmed = episodeUrl.trim();
    if (trimmed.isEmpty) {
      throw StateError('此集尚未提供可播放影片網址');
    }
    final lower = trimmed.toLowerCase();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      if (lower.contains('.mp4')) {
        return AnimeVideoSource(
          streamUrl: trimmed,
          type: AnimeVideoType.mp4,
          pageUrl: trimmed,
          noReferrer: true,
        );
      }
      if (lower.contains('.m3u8') ||
          lower.contains('akua.girigirilove.com') ||
          lower.contains('m3u8.girigirilove.com')) {
        return AnimeVideoSource(
          streamUrl: trimmed,
          type: AnimeVideoType.hls,
          pageUrl: trimmed,
          noReferrer: true,
        );
      }
    }

    // Fallback: if given a detail URL, resolve the first episode stream.
    final episodes = await getChapterList(trimmed);
    if (episodes.isNotEmpty) {
      return getAnimeVideoSource(episodes.first.url);
    }
    throw StateError('無法解析 GiriGiri 影片串流：$episodeUrl');
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) {
    throw UnsupportedError('動畫區來源請直接於內建播放器觀看');
  }

  // ---------------------------------------------------------------------------
  // Static parsers (100% unit-testable offline)
  // ---------------------------------------------------------------------------

  static const List<String> _weekdayLabels = [
    '',
    '週一新番',
    '週二新番',
    '週三新番',
    '週四新番',
    '週五新番',
    '週六新番',
    '週日新番',
  ];

  /// Parses `GET /api.php/App2/weekList` for a specific weekday (`1` = 週一 .. `7` = 週日),
  /// or returns all seasonal anime across Monday..Sunday when [week] is `null`.
  static List<Manga> parseWeekListJson(
    Map<String, dynamic> decoded, {
    int? week,
    required String baseUrl,
  }) {
    final info = decoded['info'];
    if (info is! List) return const [];
    final normalizedBase = _normalizeBaseUrl(baseUrl);

    final groups = <({int groupWeek, List<dynamic> videos})>[];
    for (final rawGroup in info) {
      if (rawGroup is! Map) continue;
      final groupWeek = rawGroup['week'] is num
          ? (rawGroup['week'] as num).toInt()
          : int.tryParse(rawGroup['week']?.toString() ?? '');
      if (groupWeek == null) continue;
      if (week != null && groupWeek != week) continue;

      final videos = rawGroup['video'];
      if (videos is! List) continue;
      groups.add((groupWeek: groupWeek, videos: videos));
    }

    groups.sort((a, b) => a.groupWeek.compareTo(b.groupWeek));

    final out = <Manga>[];
    final seenIds = <String>{};
    for (final group in groups) {
      final weekLabel = (group.groupWeek >= 1 && group.groupWeek <= 7)
          ? _weekdayLabels[group.groupWeek]
          : '本季新番';

      for (final raw in group.videos) {
        if (raw is! Map) continue;
        final vodId = raw['vod_id']?.toString().trim() ?? '';
        final title =
            _decodeHtmlEntities(raw['vod_name']?.toString().trim() ?? '');
        if (vodId.isEmpty || title.isEmpty || !seenIds.add(vodId)) continue;

        final scheduleInfo =
            _decodeHtmlEntities(raw['vod_time']?.toString().trim() ?? '');
        final cover = normalizeCoverUrl(raw['vod_pic']?.toString() ?? '');

        out.add(
          Manga(
            id: vodId,
            sourceId: 'girigiri',
            title: title,
            url: '$normalizedBase/detail/$vodId',
            coverUrl: cover,
            author: weekLabel,
            status: scheduleInfo.isNotEmpty ? scheduleInfo : weekLabel,
            tags: [weekLabel],
            latestChapterTitle:
                scheduleInfo.isNotEmpty ? scheduleInfo : weekLabel,
            contentMode: AppContentMode.anime,
          ),
        );
      }
    }
    return out;
  }

  static List<Manga> parseVodListJson(
    Map<String, dynamic> decoded, {
    required String baseUrl,
  }) {
    final info = decoded['info'];
    if (info is! Map) return const [];
    final rows = info['rows'];
    if (rows is! List) return const [];

    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final out = <Manga>[];
    for (final raw in rows) {
      if (raw is! Map) continue;
      final item = parseVodItem(
        Map<String, dynamic>.from(raw),
        baseUrl: normalizedBase,
      );
      if (item.id.isNotEmpty && item.title.isNotEmpty) {
        out.add(item);
      }
    }
    return out;
  }

  static Manga parseVodItem(
    Map<String, dynamic> raw, {
    required String baseUrl,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final vodId = raw['vod_id']?.toString().trim() ?? '';
    final title = _decodeHtmlEntities(raw['vod_name']?.toString().trim() ?? '');
    final remarks =
        _decodeHtmlEntities(raw['vod_remarks']?.toString().trim() ?? '');
    final blurb = _cleanHtml(
      (raw['vod_content']?.toString().trim().isNotEmpty ?? false)
          ? raw['vod_content'].toString()
          : (raw['vod_blurb']?.toString() ?? ''),
    );
    final cover = normalizeCoverUrl(
      (raw['vod_pic']?.toString().trim().isNotEmpty ?? false)
          ? raw['vod_pic'].toString()
          : (raw['vod_pic_thumb']?.toString() ?? ''),
    );

    final tags = <String>[];
    void addTags(String? source) {
      if (source == null || source.trim().isEmpty) return;
      for (final part in source.split(RegExp(r'[,，、/\s]+'))) {
        final t = _decodeHtmlEntities(part.trim());
        if (t.isNotEmpty && !tags.contains(t)) tags.add(t);
      }
    }

    addTags(raw['vod_class']?.toString());
    addTags(raw['vod_tag']?.toString());

    final year = raw['vod_year']?.toString().trim() ?? '';
    final area = raw['vod_area']?.toString().trim() ?? '';
    final authorParts = <String>[
      if (area.isNotEmpty) area,
      if (year.isNotEmpty && year != '0') year,
    ];
    final isEnd = raw['vod_isend'] == 1 ||
        raw['vod_isend']?.toString() == '1' ||
        remarks.contains('完');

    final updatedDate = parseUnixDate(raw['vod_time']);

    return Manga(
      id: vodId,
      sourceId: 'girigiri',
      title: title,
      url: '$normalizedBase/detail/$vodId',
      coverUrl: cover,
      author: authorParts.isNotEmpty ? authorParts.join(' · ') : 'GiriGiri 愛動漫',
      description: blurb,
      status: remarks.isNotEmpty ? remarks : (isEnd ? '已完結' : '連載中'),
      tags: tags,
      latestChapterTitle: remarks.isNotEmpty ? remarks : null,
      lastUpdatedAt: updatedDate,
      contentMode: AppContentMode.anime,
    );
  }

  /// Parses MacCMS-style `vod_play_from` (`cht$$$chs`) and `vod_play_url`
  /// (`01$https://...m3u8#02$...$$$01$...`) into ordered [Chapter] episodes.
  ///
  /// Prefers Traditional Chinese (`cht`) when available so HK/TW viewers get
  /// Traditional subtitles automatically without duplicate episode rows.
  static List<Chapter> parseEpisodesFromDetail(Map<String, dynamic> info) {
    final playFromRaw = info['vod_play_from']?.toString() ?? '';
    final playUrlRaw = info['vod_play_url']?.toString() ?? '';
    if (playUrlRaw.trim().isEmpty) return const [];

    final fromLines = playFromRaw.split(r'$$$');
    final urlLines = playUrlRaw.split(r'$$$');
    final vodId = info['vod_id']?.toString().trim() ?? '';
    final latestDate = parseUnixDate(info['vod_time']);

    final parsedLines = <({String lineName, List<({String title, String url})> eps})>[];
    for (var i = 0; i < urlLines.length; i++) {
      final lineName =
          (i < fromLines.length ? fromLines[i] : '').trim().toLowerCase();
      final rawEntries = urlLines[i].split('#');
      final eps = <({String title, String url})>[];
      final seenUrls = <String>{};

      for (final rawEntry in rawEntries) {
        final trimmed = rawEntry.trim();
        if (trimmed.isEmpty) continue;
        final parts = trimmed.split(r'$');
        String epTitle;
        String epUrl;
        if (parts.length >= 2) {
          epTitle = _decodeHtmlEntities(parts[0].trim());
          epUrl = parts.sublist(1).join(r'$').trim();
        } else {
          epTitle = '第 ${eps.length + 1} 集';
          epUrl = parts[0].trim();
        }
        if (epUrl.startsWith('//')) epUrl = 'https:$epUrl';
        if (!epUrl.startsWith('http://') && !epUrl.startsWith('https://')) {
          continue;
        }
        if (!seenUrls.add(epUrl)) continue;
        if (RegExp(r'^\d+(?:\.\d+)?$').hasMatch(epTitle)) {
          epTitle = '第 $epTitle 集';
        } else if (epTitle.isEmpty) {
          epTitle = '第 ${eps.length + 1} 集';
        }
        eps.add((title: epTitle, url: epUrl));
      }

      if (eps.isNotEmpty) {
        parsedLines.add((lineName: lineName, eps: eps));
      }
    }

    if (parsedLines.isEmpty) return const [];

    // Pick Traditional Chinese (`cht` / `繁`) line first when present, otherwise
    // prefer the line with the most episodes (e.g. `chs`).
    var selected = parsedLines.first;
    final chtIndex = parsedLines.indexWhere(
      (l) =>
          l.lineName == 'cht' ||
          l.lineName.contains('cht') ||
          l.lineName.contains('繁'),
    );
    if (chtIndex >= 0) {
      selected = parsedLines[chtIndex];
    } else {
      for (final candidate in parsedLines.skip(1)) {
        if (candidate.eps.length > selected.eps.length) {
          selected = candidate;
        }
      }
    }

    final total = selected.eps.length;
    return List<Chapter>.generate(total, (i) {
      final ep = selected.eps[i];
      return Chapter(
        id: '${vodId}_${selected.lineName.isEmpty ? 'main' : selected.lineName}_${i + 1}',
        title: ep.title,
        url: ep.url,
        index: i,
        publishedAt: i == total - 1 ? latestDate : null,
      );
    });
  }

  static String normalizeCoverUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('upload/')) {
      return '$_defaultImageCdn/$trimmed';
    }
    if (trimmed.startsWith('/upload/')) {
      return '$_defaultImageCdn$trimmed';
    }
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    final netPattern = RegExp(
      r'^https?://jpg\.girigirilove\.net(?=/|$)',
      caseSensitive: false,
    );
    if (netPattern.hasMatch(trimmed)) {
      return trimmed.replaceFirst(netPattern, _defaultImageCdn);
    }
    return trimmed;
  }

  static String? parseUnixDate(dynamic raw) {
    if (raw == null) return null;
    final secs = raw is num ? raw.toInt() : int.tryParse(raw.toString().trim());
    if (secs == null || secs <= 0) return null;
    // Handle both 10-digit seconds and 13-digit milliseconds timestamps.
    final ms = secs > 9999999999 ? secs : secs * 1000;
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    return '${dt.year.toString().padLeft(4, '0')}-'
        '${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')}';
  }

  static String extractVodId(String urlOrId) {
    final trimmed = urlOrId.trim();
    if (RegExp(r'^\d+$').hasMatch(trimmed)) return trimmed;
    final detailMatch =
        RegExp(r'/(?:detail|play)/(\d+)').firstMatch(trimmed) ??
            RegExp(r'/GV(\d+)').firstMatch(trimmed) ??
            RegExp(r'[?&]vod_id=(\d+)').firstMatch(trimmed);
    return detailMatch?.group(1) ?? '';
  }

  static String _cleanHtml(String raw) {
    return _decodeHtmlEntities(
      raw
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</p>|</div>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll(RegExp(r'\n{3,}'), '\n\n')
          .trim(),
    );
  }

  static String _decodeHtmlEntities(String raw) => raw
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&nbsp;', ' ');

  static String _normalizeBaseUrl(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return AppConstants.defaultGirigiriBaseUrl;
    var cleaned = t.endsWith('/') ? t.substring(0, t.length - 1) : t;
    if (cleaned.endsWith('/home')) {
      cleaned = cleaned.substring(0, cleaned.length - 5);
    }
    return cleaned;
  }
}
