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

/// Anime source adapter for Anime1.ai (`https://anime1.ai`).
///
/// Uses the site's public JSON REST API (`/api/v1/series`, `/api/v1/update-calendar`,
/// `/api/v1/series/:id`, `/api/v1/series/:id/episodes/:epId/playback`) to browse,
/// search, and extract direct `.mp4` / `.m3u8` video streams for inline playback.
class Anime1AiSource extends MangaSource {
  Anime1AiSource({
    String baseUrl = AppConstants.defaultAnime1AiBaseUrl,
    Dio? dio,
    String? apiBaseUrl,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _customApiBaseUrl = apiBaseUrl?.trim(),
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
  static const String defaultApiOrigin = 'https://api.39dmpxx2.top';

  String _baseUrl;
  final String? _customApiBaseUrl;
  String? _discoveredApiOrigin;
  final Dio _dio;

  @override
  String get id => 'anime1ai';

  @override
  String get name => 'Anime1.ai 動畫';

  @override
  AppContentMode get contentMode => AppContentMode.anime;

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) {
    _baseUrl = _normalizeBaseUrl(value);
    _discoveredApiOrigin = null;
  }

  String get _apiOrigin {
    final custom = _customApiBaseUrl;
    if (custom != null && custom.isNotEmpty) {
      return _normalizeBaseUrl(custom);
    }
    final discovered = _discoveredApiOrigin;
    if (discovered != null && discovered.isNotEmpty) {
      return discovered;
    }
    final uri = Uri.tryParse(_baseUrl);
    if (uri != null && uri.host.toLowerCase().startsWith('api.')) {
      return _baseUrl;
    }
    return defaultApiOrigin;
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
          SourceFilterOption(key: 'popular', label: '人氣最高'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: 'today', label: '今日更新'),
          SourceFilterOption(key: 'region:jp', label: '日本動漫'),
          SourceFilterOption(key: 'region:tw', label: '台灣動漫'),
          SourceFilterOption(key: 'region:cn', label: '國漫'),
          SourceFilterOption(key: 'region:kr', label: '韓國動漫'),
          SourceFilterOption(key: 'status:ongoing', label: '連載中'),
          SourceFilterOption(key: 'status:complete', label: '已完結'),
          SourceFilterOption(key: 'action', label: '動作'),
          SourceFilterOption(key: 'fantasy', label: '奇幻'),
          SourceFilterOption(key: 'hotblood', label: '熱血'),
          SourceFilterOption(key: 'isekai', label: '異世界'),
          SourceFilterOption(key: 'adventure', label: '冒險'),
          SourceFilterOption(key: 'comedy', label: '喜劇'),
          SourceFilterOption(key: 'romance', label: '愛情'),
          SourceFilterOption(key: 'slice-of-life', label: '日常'),
          SourceFilterOption(key: 'school', label: '校園'),
          SourceFilterOption(key: 'science-fiction', label: '科幻'),
          SourceFilterOption(key: 'mystery', label: '懸疑推理'),
          SourceFilterOption(key: 'healing', label: '治愈'),
          SourceFilterOption(key: 'mecha', label: '機戰'),
          SourceFilterOption(key: 'drama', label: '劇情'),
          SourceFilterOption(key: 'yuri', label: '百合'),
        ],
        initialSortKey: '',
        initialGenreKey: '',
      );

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, dynamic>? query,
    bool allowRediscover = true,
  }) async {
    try {
      final resp = await _dio.get<String>(
        '$_apiOrigin$path',
        queryParameters: query,
        options: Options(
          headers: {
            ...imageHeaders,
            'Accept': 'application/json',
          },
          responseType: ResponseType.plain,
        ),
      );
      final raw = resp.data ?? '';
      if (raw.trim().isEmpty) return const {};
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      return const {};
    } on DioException catch (e) {
      final isConnectivity = e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout;
      if (allowRediscover && isConnectivity && _customApiBaseUrl == null) {
        final discovered = await _discoverApiOriginFromSite();
        if (discovered != null && discovered != _apiOrigin) {
          _discoveredApiOrigin = discovered;
          return _getJson(path, query: query, allowRediscover: false);
        }
      }
      rethrow;
    }
  }

  Future<String?> _discoverApiOriginFromSite() async {
    try {
      final resp = await _dio.get<String>(
        '$_baseUrl/',
        options: Options(
          headers: {
            ...imageHeaders,
            'Accept': 'text/html,application/xhtml+xml,*/*;q=0.8',
          },
          responseType: ResponseType.plain,
        ),
      );
      final html = resp.data ?? '';
      final match =
          RegExp(r'apiBase\s*:\s*["' "'" r'](https?://[^"' "'" r']+)["' "'" r']')
              .firstMatch(html);
      final found = match?.group(1)?.trim();
      if (found != null && found.isNotEmpty) {
        return _normalizeBaseUrl(found);
      }
    } catch (_) {}
    return null;
  }

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final safePage = page < 1 ? 1 : page;
    final genreKey = filter.genreKey.trim();

    if (genreKey == 'today') {
      final data = await _getJson(
        '/api/v1/update-calendar',
        query: {
          'page': safePage,
          'limit': 48,
        },
      );
      return parseCalendarJson(data, baseUrl: _baseUrl);
    }

    final query = <String, dynamic>{
      'page': safePage,
      'limit': _pageSize,
    };
    if (filter.sortKey == 'popular') {
      query['sort'] = 'popular';
    }
    if (genreKey.startsWith('region:')) {
      query['region'] = genreKey.substring(7).trim();
    } else if (genreKey.startsWith('status:')) {
      query['status'] = genreKey.substring(7).trim();
    } else if (genreKey.isNotEmpty) {
      query['genre'] = genreKey;
    }

    final data = await _getJson('/api/v1/series', query: query);
    return parseSeriesListJson(data, baseUrl: _baseUrl);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final q = keyword.trim();
    if (q.isEmpty) return browseManga(page: page);
    final safePage = page < 1 ? 1 : page;
    final simplified = ChineseConverter.toSimplified(q);

    final primary = await _getJson(
      '/api/v1/series',
      query: {
        'q': simplified,
        'page': safePage,
        'limit': _pageSize,
      },
    );
    final items = parseSeriesListJson(primary, baseUrl: _baseUrl);
    if (items.isNotEmpty || simplified == q || safePage > 1) {
      return items;
    }

    final fallback = await _getJson(
      '/api/v1/series',
      query: {
        'q': q,
        'page': 1,
        'limit': _pageSize,
      },
    );
    return parseSeriesListJson(fallback, baseUrl: _baseUrl);
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final seriesId = extractSeriesId(url);
    if (seriesId.isEmpty) {
      throw FormatException('無效的 Anime1.ai 動畫網址：$url');
    }
    final data = await _getJson('/api/v1/series/$seriesId');
    if (data.isEmpty || (data['series_id'] == null && data['title'] == null)) {
      throw StateError('無法載入 Anime1.ai 動畫詳情（$seriesId）');
    }
    return parseSeriesItem(data, baseUrl: _baseUrl);
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final seriesId = extractSeriesId(url);
    if (seriesId.isEmpty) return const [];
    final data = await _getJson('/api/v1/series/$seriesId');
    return parseEpisodesFromDetail(
      data,
      seriesId: seriesId,
      baseUrl: _baseUrl,
    );
  }

  @override
  Future<AnimeVideoSource> getAnimeVideoSource(String episodeUrl) async {
    final trimmed = episodeUrl.trim();
    if (trimmed.isEmpty) {
      throw StateError('此集尚未提供可播放影片網址');
    }

    final lower = trimmed.toLowerCase();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      if (_isHlsUrl(lower)) {
        return AnimeVideoSource(
          streamUrl: trimmed,
          type: AnimeVideoType.hls,
          pageUrl: trimmed,
          noReferrer: true,
        );
      }
      if (_isMp4Url(lower)) {
        return AnimeVideoSource(
          streamUrl: trimmed,
          type: AnimeVideoType.mp4,
          pageUrl: trimmed,
          noReferrer: true,
        );
      }
    }

    final pair = extractVideoIds(trimmed);
    if (pair != null) {
      final data = await _getJson(
        '/api/v1/series/${pair.seriesId}/episodes/${pair.episodeId}/playback',
      );
      return parsePlaybackJson(data, pageUrl: trimmed);
    }

    // Fallback: if given a series detail URL, resolve the first episode stream.
    final episodes = await getChapterList(trimmed);
    if (episodes.isNotEmpty) {
      return getAnimeVideoSource(episodes.first.url);
    }
    throw StateError('無法解析 Anime1.ai 影片串流：$episodeUrl');
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) {
    throw UnsupportedError('動畫區來源請直接於內建播放器觀看');
  }

  // ---------------------------------------------------------------------------
  // Static parsers (100% unit-testable offline)
  // ---------------------------------------------------------------------------

  static List<Manga> parseSeriesListJson(
    Map<String, dynamic> decoded, {
    required String baseUrl,
  }) {
    final items = decoded['items'];
    if (items is! List) return const [];
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final out = <Manga>[];
    final seen = <String>{};
    for (final raw in items) {
      if (raw is! Map) continue;
      final item = parseSeriesItem(
        Map<String, dynamic>.from(raw),
        baseUrl: normalizedBase,
      );
      if (item.id.isNotEmpty && item.title.isNotEmpty && seen.add(item.id)) {
        out.add(item);
      }
    }
    return out;
  }

  static List<Manga> parseCalendarJson(
    Map<String, dynamic> decoded, {
    required String baseUrl,
  }) {
    final days = decoded['days'];
    if (days is! List) return const [];
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final out = <Manga>[];
    final seen = <String>{};

    for (final rawDay in days) {
      if (rawDay is! Map) continue;
      final dateStr = rawDay['date']?.toString().trim();
      final dayLabel = rawDay['label']?.toString().trim() ?? '';
      final items = rawDay['items'];
      if (items is! List) continue;

      for (final raw in items) {
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        final seriesId = map['series_id']?.toString().trim() ?? '';
        final title = map['title']?.toString().trim() ?? '';
        if (seriesId.isEmpty || title.isEmpty || !seen.add(seriesId)) continue;

        final epTitle = map['episodeTitle']?.toString().trim() ?? '';
        final epNum = map['number'];
        final latestTitle = epTitle.isNotEmpty
            ? epTitle
            : (epNum != null ? '第 $epNum 集' : (dayLabel.isNotEmpty ? dayLabel : null));
        final region = _regionLabel(map['region']?.toString() ?? '');
        final status = _statusLabel(map['status']?.toString() ?? '');
        final cover = _normalizeImageUrl(map['posterUrl']?.toString() ?? '');
        final updatedDate = _extractDate(map['releasedAt']?.toString()) ??
            _extractDate(dateStr);

        out.add(
          Manga(
            id: seriesId,
            sourceId: 'anime1ai',
            title: title,
            url: '$normalizedBase/detail/$seriesId',
            coverUrl: cover,
            author: region.isNotEmpty ? region : 'Anime1.ai',
            status: status,
            tags: [
              if (dayLabel.isNotEmpty) dayLabel,
              if (region.isNotEmpty) region,
            ],
            latestChapterTitle: latestTitle,
            lastUpdatedAt: updatedDate,
            contentMode: AppContentMode.anime,
          ),
        );
      }
    }
    return out;
  }

  static Manga parseSeriesItem(
    Map<String, dynamic> raw, {
    required String baseUrl,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final seriesId = raw['series_id']?.toString().trim() ?? '';
    final title = raw['title']?.toString().trim() ?? '';
    final synopsis = raw['synopsis']?.toString().trim() ?? '';
    final cover = _normalizeImageUrl(raw['posterUrl']?.toString() ?? '');
    final region = _regionLabel(raw['region']?.toString() ?? '');
    final year = raw['releaseYear']?.toString().trim() ?? '';
    final status = _statusLabel(raw['status']?.toString() ?? '');
    final updatedOn = _extractDate(raw['updatedOn']?.toString());

    final tags = <String>[];
    final rawGenres = raw['genres'];
    if (rawGenres is List) {
      for (final g in rawGenres) {
        if (g is Map) {
          final label = g['label']?.toString().trim() ?? '';
          if (label.isNotEmpty && !tags.contains(label)) {
            tags.add(label);
          }
        } else if (g is String && g.trim().isNotEmpty && !tags.contains(g.trim())) {
          tags.add(g.trim());
        }
      }
    }

    String? latestTitle;
    final episodes = raw['episodes'];
    if (episodes is List && episodes.isNotEmpty) {
      final last = episodes.last;
      if (last is Map) {
        final epTitle = last['title']?.toString().trim() ?? '';
        if (epTitle.isNotEmpty) latestTitle = epTitle;
      }
    }
    latestTitle ??= status;

    final authorParts = <String>[
      if (region.isNotEmpty) region,
      if (year.isNotEmpty && year != '0') year,
    ];

    return Manga(
      id: seriesId,
      sourceId: 'anime1ai',
      title: title,
      url: '$normalizedBase/detail/$seriesId',
      coverUrl: cover,
      author: authorParts.isNotEmpty ? authorParts.join(' · ') : 'Anime1.ai',
      description: synopsis,
      status: status,
      tags: tags,
      latestChapterTitle: latestTitle,
      lastUpdatedAt: updatedOn,
      contentMode: AppContentMode.anime,
    );
  }

  static List<Chapter> parseEpisodesFromDetail(
    Map<String, dynamic> decoded, {
    required String seriesId,
    required String baseUrl,
  }) {
    final rawEpisodes = decoded['episodes'];
    if (rawEpisodes is! List || rawEpisodes.isEmpty) return const [];
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final resolvedSeriesId =
        (decoded['series_id']?.toString().trim().isNotEmpty ?? false)
            ? decoded['series_id'].toString().trim()
            : seriesId;
    final latestDate = _extractDate(decoded['updatedOn']?.toString());

    final entries = <({String epId, String title, num? number})>[];
    final seen = <String>{};
    for (var i = 0; i < rawEpisodes.length; i++) {
      final raw = rawEpisodes[i];
      if (raw is! Map) continue;
      final epId = raw['episode_id']?.toString().trim() ?? '';
      if (epId.isEmpty || !seen.add(epId)) continue;

      final number = raw['number'] is num
          ? raw['number'] as num
          : num.tryParse(raw['number']?.toString() ?? '');
      var title = raw['title']?.toString().trim() ?? '';
      if (title.isEmpty) {
        title = number != null ? '第 $number 集' : '第 ${entries.length + 1} 集';
      }
      entries.add((epId: epId, title: title, number: number));
    }

    if (entries.length >= 2 &&
        entries.first.number != null &&
        entries.last.number != null &&
        entries.first.number! > entries.last.number!) {
      entries.setAll(0, entries.reversed.toList());
    }

    final total = entries.length;
    return List<Chapter>.generate(total, (i) {
      final ep = entries[i];
      return Chapter(
        id: ep.epId,
        title: ep.title,
        url: '$normalizedBase/video/$resolvedSeriesId/${ep.epId}',
        index: i,
        publishedAt: i == total - 1 ? latestDate : null,
      );
    });
  }

  static AnimeVideoSource parsePlaybackJson(
    Map<String, dynamic> decoded, {
    required String pageUrl,
  }) {
    final rawUrl = (decoded['url'] ??
            decoded['streamUrl'] ??
            decoded['playbackUrl'] ??
            '')
        .toString()
        .trim();
    if (rawUrl.isEmpty) {
      throw StateError('Anime1.ai 未回傳可播放影片連結');
    }
    final streamUrl = rawUrl.startsWith('//') ? 'https:$rawUrl' : rawUrl;
    final contentType = (decoded['contentType'] ?? '').toString().toLowerCase();
    final isHls = contentType.contains('mpegurl') || _isHlsUrl(streamUrl.toLowerCase());

    return AnimeVideoSource(
      streamUrl: streamUrl,
      type: isHls ? AnimeVideoType.hls : AnimeVideoType.mp4,
      pageUrl: pageUrl,
      noReferrer: true,
    );
  }

  static String extractSeriesId(String urlOrId) {
    final trimmed = urlOrId.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.contains('/') && !trimmed.contains('?')) {
      return trimmed;
    }
    final match = RegExp(r'/(?:detail|video)/([^/?#]+)').firstMatch(trimmed);
    return match?.group(1)?.trim() ?? '';
  }

  static ({String seriesId, String episodeId})? extractVideoIds(String url) {
    final match =
        RegExp(r'/video/([^/?#]+)/([^/?#]+)').firstMatch(url.trim());
    if (match == null) return null;
    final seriesId = match.group(1)?.trim() ?? '';
    final episodeId = match.group(2)?.trim() ?? '';
    if (seriesId.isEmpty || episodeId.isEmpty) return null;
    return (seriesId: seriesId, episodeId: episodeId);
  }

  static bool _isHlsUrl(String lowerUrl) {
    final clean = lowerUrl.split('#').first.split('?').first;
    return clean.endsWith('.m3u8');
  }

  static bool _isMp4Url(String lowerUrl) {
    final clean = lowerUrl.split('#').first.split('?').first;
    return clean.endsWith('.mp4');
  }

  static String _regionLabel(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'jp':
        return '日本';
      case 'tw':
        return '台灣';
      case 'cn':
        return '國漫';
      case 'kr':
        return '韓國';
      case 'other':
        return '其他';
      default:
        return raw.trim();
    }
  }

  static String _statusLabel(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'complete':
      case 'completed':
        return '已完結';
      case 'ongoing':
        return '連載中';
      default:
        return raw.trim().isNotEmpty ? raw.trim() : '連載中';
    }
  }

  static String _normalizeImageUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    return trimmed;
  }

  static String? _extractDate(String? raw) {
    if (raw == null) return null;
    final match = RegExp(r'(\d{4}-\d{2}-\d{2})').firstMatch(raw.trim());
    return match?.group(1);
  }

  static String _normalizeBaseUrl(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return AppConstants.defaultAnime1AiBaseUrl;
    return t.endsWith('/') ? t.substring(0, t.length - 1) : t;
  }
}
