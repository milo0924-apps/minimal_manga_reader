import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/constants/app_constants.dart';
import '../core/network/web_proxy.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/reader_settings.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Dark Manga source adapter for nhentai (`https://nhentai.net`) using the
/// public JSON API v2 (`/api/v2/galleries`, `/api/v2/search`, `/api/v2/galleries/{id}`).
class NhentaiSource extends MangaSource {
  NhentaiSource({
    String baseUrl = AppConstants.defaultNhentaiBaseUrl,
    Dio? dio,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _dio = dio ??
            WebProxy.createDio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 20),
                headers: const {
                  'User-Agent': AppConstants.mobileUserAgent,
                  'Accept': 'application/json, text/plain, */*',
                },
              ),
            );

  static const String defaultThumbHost = 'https://t3.nhentai.net';
  static const String defaultImageHost = 'https://i3.nhentai.net';

  String _baseUrl;
  final Dio _dio;

  @override
  String get id => 'nhentai';

  @override
  String get name => 'nhentai';

  @override
  AppContentMode get contentMode => AppContentMode.darkManga;

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) => _baseUrl = _normalizeBaseUrl(value);

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Referer': '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'popular', label: '人氣總榜'),
          SourceFilterOption(key: 'popular-week', label: '本週熱門'),
          SourceFilterOption(key: 'popular-today', label: '今日熱門'),
          SourceFilterOption(key: 'date', label: '最新更新'),
        ],
        // Pin 畫師 (Artist), 社團 (Group), and 無修正 (Uncensored) at the very top.
        genreOptions: [
          SourceFilterOption(key: 'artist', label: '畫師'),
          SourceFilterOption(key: 'group', label: '社團'),
          SourceFilterOption(key: 'uncensored', label: '無修正'),
          SourceFilterOption(key: 'chinese', label: '中文漢化'),
          SourceFilterOption(key: 'all', label: '全部語言'),
          SourceFilterOption(key: 'doujinshi', label: '同人誌'),
          SourceFilterOption(key: 'manga', label: '單行本'),
          SourceFilterOption(key: 'artistcg', label: 'CG畫集'),
          SourceFilterOption(key: 'full_color', label: '全彩'),
        ],
        initialSortKey: 'popular',
        initialGenreKey: 'chinese',
        showFiltersDuringSearch: true,
      );

  Map<String, String> get _apiHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Accept': 'application/json, text/plain, */*',
        'Referer': '$_baseUrl/',
      };

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) async {
    final resp = await _dio.get<dynamic>(
      '$_baseUrl$path',
      queryParameters: queryParameters,
      options: Options(headers: _apiHeaders),
    );
    final data = resp.data;
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().isNotEmpty) {
      final decoded = jsonDecode(data);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    throw FormatException('nhentai API 回傳格式異常：$path');
  }

  /// Builds the nhentai search query string from [keyword] and [filter].
  static String buildSearchQuery(String keyword, SourceBrowseFilter filter) {
    final kw = keyword.trim();
    final genre = filter.genreKey;

    if (kw.isEmpty) {
      switch (genre) {
        case 'all':
          return 'pages:>0';
        case 'doujinshi':
          return 'category:doujinshi language:chinese';
        case 'manga':
          return 'category:manga language:chinese';
        case 'artistcg':
          return 'category:artistcg language:chinese';
        case 'full_color':
          return 'tag:"full color" language:chinese';
        case 'uncensored':
          return 'tag:uncensored language:chinese';
        case 'chinese':
        case 'artist':
        case 'group':
        default:
          return 'language:chinese';
      }
    }

    var clean = kw.replaceAll('"', '').trim();
    // Map Chinese "無修正"/"无修正" or common typo "uncersored" to nhentai's English tag:uncensored.
    final normalizedUncensored = clean.replaceAll(
      RegExp(r'(無修正|无修正|無碼|无码|uncersored)', caseSensitive: false),
      'tag:uncensored',
    );
    clean = normalizedUncensored.replaceAll(RegExp(r'\s+'), ' ').trim();
    final quoted = clean.contains(RegExp(r'\s')) ? '"$clean"' : clean;
    switch (genre) {
      case 'artist':
        return 'artist:$quoted';
      case 'group':
        return 'group:$quoted';
      case 'chinese':
        return 'language:chinese $clean';
      case 'doujinshi':
        return 'category:doujinshi $clean';
      case 'manga':
        return 'category:manga $clean';
      case 'artistcg':
        return 'category:artistcg $clean';
      case 'full_color':
        return 'tag:"full color" $clean';
      case 'uncensored':
        if (clean.toLowerCase().contains('uncensored')) {
          return clean.contains('tag:uncensored') ? clean : 'tag:uncensored';
        }
        return 'tag:uncensored $clean';
      case 'all':
      default:
        return clean;
    }
  }

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final sort = filter.sortKey.isNotEmpty ? filter.sortKey : 'popular';
    if (filter.genreKey == 'all' && sort == 'date') {
      final json = await _getJson(
        '/api/v2/galleries',
        queryParameters: {'page': page},
      );
      return parseGallerySummaryList(json, baseUrl: _baseUrl);
    }

    final query = buildSearchQuery('', filter);
    final json = await _getJson(
      '/api/v2/search',
      queryParameters: {
        'query': query,
        'page': page,
        'sort': sort,
      },
    );
    return parseGallerySummaryList(json, baseUrl: _baseUrl);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) {
    return searchMangaWithFilter(
      keyword,
      filter: SourceBrowseFilter(
        sortKey: browseOptions.defaultSortKey,
        genreKey: browseOptions.defaultGenreKey,
      ),
      page: page,
    );
  }

  @override
  Future<List<Manga>> searchMangaWithFilter(
    String keyword, {
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(filter: filter, page: page);
    }

    // Direct 5~7 digit magic code lookup (e.g. "177013" or "#177013").
    final codeMatch = RegExp(r'^#?(\d{4,8})$').firstMatch(trimmed);
    if (codeMatch != null) {
      if (page > 1) return const [];
      try {
        final gid = codeMatch.group(1)!;
        final manga = await getMangaDetail('$_baseUrl/g/$gid/');
        return [manga];
      } catch (_) {
        // Fall through to standard keyword search if code doesn't exist.
      }
    }

    final sort = filter.sortKey.isNotEmpty ? filter.sortKey : 'date';
    final query = buildSearchQuery(trimmed, filter);
    final json = await _getJson(
      '/api/v2/search',
      queryParameters: {
        'query': query,
        'page': page,
        'sort': sort,
      },
    );
    var results = parseGallerySummaryList(json, baseUrl: _baseUrl);

    // If artist/group strict tag syntax yields zero results on page 1 (e.g. user
    // typed a Chinese alias or partial romaji), fall back to broad title/tag search.
    if (results.isEmpty &&
        page == 1 &&
        (filter.genreKey == 'artist' || filter.genreKey == 'group')) {
      final fallbackJson = await _getJson(
        '/api/v2/search',
        queryParameters: {
          'query': trimmed,
          'page': page,
          'sort': sort,
        },
      );
      results = parseGallerySummaryList(fallbackJson, baseUrl: _baseUrl);
    }

    return results;
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final gid = extractGalleryId(url);
    final json = await _getJson('/api/v2/galleries/$gid');
    return parseGalleryDetail(json, baseUrl: _baseUrl);
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final gid = extractGalleryId(url);
    final json = await _getJson('/api/v2/galleries/$gid');
    final numPages = _toInt(json['num_pages']);
    final uploadDate = formatUnixDate(json['upload_date']);
    final pageLabel = numPages > 0 ? '全一冊（$numPages 頁）' : '全一冊';
    return [
      Chapter(
        id: 'nh_$gid',
        title: pageLabel,
        url: '$_baseUrl/g/$gid/',
        index: 0,
        publishedAt: uploadDate,
      ),
    ];
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final gid = extractGalleryId(chapterUrl);
    final json = await _getJson('/api/v2/galleries/$gid');
    return parseGalleryPages(json, headers: imageHeaders);
  }

  /// Extracts numeric gallery ID from a URL like `https://nhentai.net/g/123456/` or plain `123456`.
  static String extractGalleryId(String url) {
    final m = RegExp(r'/g/(\d+)').firstMatch(url) ??
        RegExp(r'/galleries/(\d+)').firstMatch(url) ??
        RegExp(r'(\d+)').firstMatch(url);
    if (m != null) return m.group(1)!;
    throw FormatException('無法從網址解析 nhentai 作品 ID：$url');
  }

  /// Parses `[社團 (畫師)] 標題` or `[畫師] 標題` prefixes common on doujinshi titles.
  static ({String? group, String? artist}) parseTitleCredits(String title) {
    final trimmed = title.trim();
    final match = RegExp(r'^(?:\([^)]*\)\s*)?\[([^\]]+)\]').firstMatch(trimmed);
    if (match == null) return (group: null, artist: null);
    final inside = match.group(1)!.trim();
    if (inside.isEmpty) return (group: null, artist: null);

    final parenMatch =
        RegExp(r'^(.+?)\s*[\(（]([^\)）]+)[\)）]\s*$').firstMatch(inside);
    if (parenMatch != null) {
      final group = parenMatch.group(1)!.trim();
      final artist = parenMatch.group(2)!.trim();
      return (
        group: group.isNotEmpty ? group : null,
        artist: artist.isNotEmpty ? artist : null,
      );
    }
    return (group: null, artist: inside);
  }

  static String _formatAuthor({
    List<String> groups = const [],
    List<String> artists = const [],
    String? fallbackTitle,
  }) {
    final parts = <String>[];
    if (groups.isNotEmpty) {
      parts.add('社團：${groups.join(', ')}');
    }
    if (artists.isNotEmpty) {
      parts.add('畫師：${artists.join(', ')}');
    }
    if (parts.isNotEmpty) return parts.join(' · ');

    if (fallbackTitle != null && fallbackTitle.isNotEmpty) {
      final parsed = parseTitleCredits(fallbackTitle);
      if (parsed.group != null) parts.add('社團：${parsed.group}');
      if (parsed.artist != null) parts.add('畫師：${parsed.artist}');
      if (parts.isNotEmpty) return parts.join(' · ');
    }
    return '未知畫師';
  }

  /// Parses list payload from `/api/v2/galleries` or `/api/v2/search`.
  static List<Manga> parseGallerySummaryList(
    Map<String, dynamic> json, {
    required String baseUrl,
    String thumbHost = defaultThumbHost,
  }) {
    final rawList = json['result'] as List<dynamic>? ?? const [];
    final items = <Manga>[];
    for (final raw in rawList) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final gid = '${item['id'] ?? ''}'.trim();
      if (gid.isEmpty) continue;

      final title = _pickTitle(item);
      final coverUrl = _extractCoverUrl(item, thumbHost: thumbHost);
      final numPages = _toInt(item['num_pages']);
      final uploadDate = formatUnixDate(item['upload_date']);

      final tags = <String>[];
      final artists = <String>[];
      final groups = <String>[];
      _extractTags(item, tags: tags, artists: artists, groups: groups);

      items.add(
        Manga(
          id: gid,
          sourceId: 'nhentai',
          title: title,
          url: '$baseUrl/g/$gid/',
          coverUrl: coverUrl,
          author: _formatAuthor(
            groups: groups,
            artists: artists,
            fallbackTitle: title,
          ),
          status: numPages > 0 ? '$numPages 頁' : '單本',
          tags: tags,
          latestChapterTitle: numPages > 0 ? '全一冊（$numPages 頁）' : '全一冊',
          lastUpdatedAt: uploadDate,
          contentMode: AppContentMode.darkManga,
        ),
      );
    }
    return items;
  }

  /// Parses full gallery JSON from `/api/v2/galleries/{id}`.
  static Manga parseGalleryDetail(
    Map<String, dynamic> json, {
    required String baseUrl,
    String thumbHost = defaultThumbHost,
  }) {
    final gid = '${json['id'] ?? ''}'.trim();
    final title = _pickTitle(json);
    final coverUrl = _extractCoverUrl(json, thumbHost: thumbHost);
    final numPages = _toInt(json['num_pages']);
    final uploadDate = formatUnixDate(json['upload_date']);

    final tags = <String>[];
    final artists = <String>[];
    final groups = <String>[];
    final parodies = <String>[];
    final languages = <String>[];
    _extractTags(
      json,
      tags: tags,
      artists: artists,
      groups: groups,
      parodies: parodies,
      languages: languages,
    );

    final descParts = <String>[];
    if (gid.isNotEmpty) descParts.add('編號：#$gid');
    if (artists.isNotEmpty) descParts.add('畫師：${artists.join('、')}');
    if (groups.isNotEmpty) descParts.add('社團：${groups.join('、')}');
    if (parodies.isNotEmpty) descParts.add('原作：${parodies.join('、')}');
    if (languages.isNotEmpty) descParts.add('語言：${languages.join('、')}');
    if (numPages > 0) descParts.add('頁數：$numPages 頁');
    if (uploadDate != null) descParts.add('上傳日期：$uploadDate');

    return Manga(
      id: gid,
      sourceId: 'nhentai',
      title: title,
      url: '$baseUrl/g/$gid/',
      coverUrl: coverUrl,
      author: _formatAuthor(
        groups: groups,
        artists: artists,
        fallbackTitle: title,
      ),
      description: descParts.join('\n'),
      status: numPages > 0 ? '$numPages 頁' : '單本',
      tags: tags,
      latestChapterTitle: numPages > 0 ? '全一冊（$numPages 頁）' : '全一冊',
      lastUpdatedAt: uploadDate,
      contentMode: AppContentMode.darkManga,
    );
  }

  /// Extracts ordered full-resolution [MangaPage] list from `/api/v2/galleries/{id}`.
  static List<MangaPage> parseGalleryPages(
    Map<String, dynamic> json, {
    required Map<String, String> headers,
    String imageHost = defaultImageHost,
  }) {
    final rawPages = json['pages'] as List<dynamic>? ?? const [];
    final pages = <MangaPage>[];
    for (var i = 0; i < rawPages.length; i++) {
      final entry = rawPages[i];
      if (entry is! Map) continue;
      final path = (entry['path'] ?? '').toString().trim();
      if (path.isEmpty) continue;
      pages.add(
        MangaPage(
          index: i,
          imageUrl: _joinHostPath(imageHost, path),
          headers: headers,
        ),
      );
    }
    return pages;
  }

  static String _pickTitle(Map<String, dynamic> item) {
    final titleObj = item['title'];
    if (titleObj is Map) {
      final jp = (titleObj['japanese'] ?? '').toString().trim();
      final en = (titleObj['english'] ?? '').toString().trim();
      final pretty = (titleObj['pretty'] ?? '').toString().trim();
      if (jp.isNotEmpty) return jp;
      if (en.isNotEmpty) return en;
      if (pretty.isNotEmpty) return pretty;
    } else if (titleObj is String && titleObj.trim().isNotEmpty) {
      return titleObj.trim();
    }

    final jpFlat = (item['japanese_title'] ?? '').toString().trim();
    final enFlat = (item['english_title'] ?? '').toString().trim();
    if (jpFlat.isNotEmpty) return jpFlat;
    if (enFlat.isNotEmpty) return enFlat;
    return 'Gallery #${item['id'] ?? ''}';
  }

  static String _extractCoverUrl(
    Map<String, dynamic> item, {
    required String thumbHost,
  }) {
    final cover = item['cover'];
    if (cover is Map && (cover['path'] ?? '').toString().isNotEmpty) {
      return _joinHostPath(thumbHost, cover['path'].toString());
    }
    if (cover is String && cover.trim().isNotEmpty) {
      return _joinHostPath(thumbHost, cover);
    }

    final thumb = item['thumbnail'];
    if (thumb is Map && (thumb['path'] ?? '').toString().isNotEmpty) {
      return _joinHostPath(thumbHost, thumb['path'].toString());
    }
    if (thumb is String && thumb.trim().isNotEmpty) {
      return _joinHostPath(thumbHost, thumb);
    }

    final mediaId = '${item['media_id'] ?? ''}'.trim();
    if (mediaId.isNotEmpty) {
      return '$thumbHost/galleries/$mediaId/thumb.jpg';
    }
    return '';
  }

  static void _extractTags(
    Map<String, dynamic> item, {
    required List<String> tags,
    required List<String> artists,
    required List<String> groups,
    List<String>? parodies,
    List<String>? languages,
  }) {
    final rawTags = item['tags'];
    if (rawTags is! List) return;
    for (final raw in rawTags) {
      if (raw is! Map) continue;
      final type = (raw['type'] ?? '').toString().toLowerCase();
      final name = (raw['name'] ?? '').toString().trim();
      if (name.isEmpty) continue;
      switch (type) {
        case 'artist':
          artists.add(name);
          tags.add('畫師:$name');
          break;
        case 'group':
          groups.add(name);
          tags.add('社團:$name');
          break;
        case 'parody':
          parodies?.add(name);
          break;
        case 'language':
          languages?.add(name);
          if (name == 'chinese') {
            tags.add('中文');
          } else if (name != 'translated') {
            tags.add(name);
          }
          break;
        default:
          tags.add(name);
      }
    }
  }

  static String? formatUnixDate(dynamic raw) {
    final seconds = _toInt(raw);
    if (seconds <= 0) return null;
    final dt = DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true)
        .toLocal();
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('${value ?? ''}') ?? 0;
  }

  static String _joinHostPath(String host, String path) {
    final trimmed = path.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) {
      return 'https:$trimmed';
    }
    final cleanHost =
        host.endsWith('/') ? host.substring(0, host.length - 1) : host;
    final cleanPath = trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
    return '$cleanHost/$cleanPath';
  }

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return AppConstants.defaultNhentaiBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
