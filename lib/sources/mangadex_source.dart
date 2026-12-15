import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/network/web_proxy.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Official MangaDex v5 REST API adapter (`https://api.mangadex.org`).
///
/// Highlights:
/// - Pure official open REST API (no scraping, no anti-bot challenge).
/// - Prioritizes Traditional Chinese (`zh-hk`) and Simplified Chinese (`zh`)
///   titles, descriptions, and chapter translations.
///   (Note: MangaDex API v5 uses `zh-hk` for Traditional Chinese and `zh` for
///   Simplified Chinese; `zh-hans` is rejected with HTTP 400.)
/// - Automatically deduplicates chapters that appear in both `zh-hk` and `zh`
///   (preferring `zh-hk`) and sorts chapters numerically in ascending order.
/// - Fetches chapter images from `/at-home/server/{chapterId}`.
class MangaDexSource extends MangaSource {
  MangaDexSource({
    String baseUrl = AppConstants.defaultMangaDexBaseUrl,
    Dio? dio,
    this.useDataSaver = false,
  }) : _baseUrl = _normalizeBaseUrl(baseUrl) {
    _dio = dio ??
        WebProxy.createDio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 20),
            sendTimeout: const Duration(seconds: 15),
            validateStatus: (status) => status != null && status < 500,
          ),
        );
  }

  static const String _uploadsHost = 'https://uploads.mangadex.org';
  static const int _pageSize = 20;
  static const int _feedLimit = 500;

  /// MangaDex v5 language codes for Traditional (`zh-hk`) and Simplified (`zh`) Chinese.
  static const List<String> chineseLanguages = ['zh-hk', 'zh'];

  late final Dio _dio;
  String _baseUrl;

  /// When true, uses `/data-saver/` compressed images instead of `/data/`.
  final bool useDataSaver;

  @override
  String get id => 'mangadex';

  @override
  String get name => 'MangaDex (官方 API)';

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) {
    _baseUrl = _normalizeBaseUrl(value);
  }

  @override
  Map<String, String> get imageHeaders => const {
        'User-Agent': AppConstants.mangaDexUserAgent,
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'followedCount', label: '人氣最高'),
          SourceFilterOption(key: 'latestUploadedChapter', label: '最新更新'),
          SourceFilterOption(key: 'rating', label: '最高評分'),
          SourceFilterOption(key: 'createdAt', label: '最新上架'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(
            key: '391b0423-d847-456f-aff0-8b0cfc03066b',
            label: '動作',
          ),
          SourceFilterOption(
            key: '87cc87cd-a395-47af-b27a-93258283bbc6',
            label: '冒險',
          ),
          SourceFilterOption(
            key: '4d32cc48-9f00-4cca-9b5a-a839f0764984',
            label: '喜劇',
          ),
          SourceFilterOption(
            key: 'cdc58593-87dd-415e-bbc0-2ec27bf404cc',
            label: '奇幻',
          ),
          SourceFilterOption(
            key: '423e2eae-a7a2-4a8b-ac03-a8351462d71d',
            label: '戀愛',
          ),
          SourceFilterOption(
            key: 'e5301a23-ebd9-49dd-a0cb-2add944c7fe9',
            label: '日常',
          ),
          SourceFilterOption(
            key: '256c8bd9-4904-4360-bf4f-508a76d67183',
            label: '科幻',
          ),
          SourceFilterOption(
            key: 'ace04997-f6bd-436e-b261-779182193d3d',
            label: '異世界',
          ),
          SourceFilterOption(
            key: 'ee968100-4191-4968-93d3-f82d72be7e46',
            label: '懸疑',
          ),
        ],
      );

  Map<String, String> get _apiHeaders => const {
        'User-Agent': AppConstants.mangaDexUserAgent,
        'Accept': 'application/json',
      };

  // ---------------------------------------------------------------------------
  // Static parsing & sorting helpers (also unit-tested offline)
  // ---------------------------------------------------------------------------

  /// Extracts a MangaDex UUID from either a full URL or a bare UUID.
  static String extractMangaId(String urlOrId) {
    final trimmed = urlOrId.trim();
    final match = RegExp(r'/manga/([0-9a-fA-F-]{36})').firstMatch(trimmed);
    if (match != null) return match.group(1)!;
    return trimmed;
  }

  /// Extracts a chapter UUID from either a chapter URL or a bare UUID.
  static String extractChapterId(String chapterUrlOrId) {
    final trimmed = chapterUrlOrId.trim();
    final match = RegExp(r'/chapter/([0-9a-fA-F-]{36})').firstMatch(trimmed);
    if (match != null) return match.group(1)!;
    return trimmed;
  }

  /// Builds a MangaDex cover thumbnail URL (512px wide for sharp crisp covers).
  static String buildCoverUrl(String mangaId, String? fileName) {
    if (fileName == null || fileName.isEmpty) return '';
    return '$_uploadsHost/covers/$mangaId/$fileName.512.jpg';
  }

  /// Picks the best localized title: prefers `zh-hk` > `zh` across `title` and
  /// `altTitles`, then falls back to `en` > `ja-ro` > `ja` > first available.
  static String pickLocalizedTitle(Map<dynamic, dynamic> attributes) {
    final titleMap = _toStringMap(attributes['title']);
    final altList = (attributes['altTitles'] as List<dynamic>? ?? const [])
        .whereType<Map<dynamic, dynamic>>()
        .map(_toStringMap)
        .toList();

    for (final lang in const ['zh-hk', 'zh']) {
      if (titleMap[lang]?.isNotEmpty == true) return titleMap[lang]!;
      for (final alt in altList) {
        if (alt[lang]?.isNotEmpty == true) return alt[lang]!;
      }
    }

    for (final lang in const ['en', 'ja-ro', 'ja']) {
      if (titleMap[lang]?.isNotEmpty == true) return titleMap[lang]!;
    }
    for (final val in titleMap.values) {
      if (val.isNotEmpty) return val;
    }
    return '未命名漫畫';
  }

  /// Picks localized description prioritizing `zh-hk` > `zh` > `en` > first.
  static String pickLocalizedDescription(Map<dynamic, dynamic> attributes) {
    final descMap = _toStringMap(attributes['description']);
    for (final lang in const ['zh-hk', 'zh', 'en', 'ja']) {
      if (descMap[lang]?.isNotEmpty == true) return descMap[lang]!;
    }
    for (final val in descMap.values) {
      if (val.isNotEmpty) return val;
    }
    return '';
  }

  /// Maps MangaDex status enum to Traditional Chinese label.
  static String mapStatus(String? rawStatus) {
    switch (rawStatus?.toLowerCase()) {
      case 'ongoing':
        return '連載中';
      case 'completed':
        return '已完結';
      case 'hiatus':
        return '休刊中';
      case 'cancelled':
        return '已完結';
      default:
        return '連載中';
    }
  }

  /// Filters, deduplicates (preferring `zh-hk` over `zh` for the same chapter
  /// number), and numerically sorts MangaDex feed items into ascending [Chapter]s.
  static List<Chapter> selectAndSortChapters({
    required List<dynamic> rawFeedItems,
    required String baseUrl,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);

    // Group by chapter key so duplicate translations of the same chapter prefer zh-hk > zh.
    final byChapterKey = <String, Map<String, dynamic>>{};

    for (final raw in rawFeedItems) {
      if (raw is! Map) continue;
      final id = raw['id']?.toString() ?? '';
      final attrs = raw['attributes'];
      if (id.isEmpty || attrs is! Map) continue;

      final pages = (attrs['pages'] as num?)?.toInt() ?? 0;
      final externalUrl = attrs['externalUrl']?.toString();
      if (pages <= 0 || (externalUrl != null && externalUrl.isNotEmpty)) {
        continue;
      }

      final chNum = attrs['chapter']?.toString().trim();
      final lang = attrs['translatedLanguage']?.toString().toLowerCase() ?? '';
      final dedupKey = (chNum != null && chNum.isNotEmpty) ? 'ch:$chNum' : 'id:$id';

      final candidate = Map<String, dynamic>.from(raw);
      final existing = byChapterKey[dedupKey];
      if (existing == null) {
        byChapterKey[dedupKey] = candidate;
      } else {
        final existingLang =
            ((existing['attributes'] as Map)['translatedLanguage']?.toString() ??
                    '')
                .toLowerCase();
        if (_langPriority(lang) < _langPriority(existingLang)) {
          byChapterKey[dedupKey] = candidate;
        }
      }
    }

    final selected = byChapterKey.values.toList();
    selected.sort((a, b) {
      final aa = a['attributes'] as Map;
      final bb = b['attributes'] as Map;
      final numA = double.tryParse(aa['chapter']?.toString() ?? '');
      final numB = double.tryParse(bb['chapter']?.toString() ?? '');

      if (numA != null && numB != null && numA != numB) {
        return numA.compareTo(numB);
      }
      if (numA != null && numB == null) return -1;
      if (numA == null && numB != null) return 1;

      final pubA = aa['publishAt']?.toString() ?? '';
      final pubB = bb['publishAt']?.toString() ?? '';
      return pubA.compareTo(pubB);
    });

    return List<Chapter>.generate(selected.length, (i) {
      final item = selected[i];
      final id = item['id'].toString();
      final attrs = item['attributes'] as Map;
      final chNum = attrs['chapter']?.toString().trim();
      final chTitle = attrs['title']?.toString().trim() ?? '';
      final lang = attrs['translatedLanguage']?.toString().toLowerCase() ?? '';
      final publishAt = attrs['publishAt']?.toString();

      final langTag = lang == 'zh-hk'
          ? '[繁]'
          : lang == 'zh'
              ? '[簡]'
              : lang.isNotEmpty
                  ? '[$lang]'
                  : '';

      final numberPart = (chNum != null && chNum.isNotEmpty)
          ? '第 $chNum 話'
          : '單篇';
      final titleParts = <String>[
        numberPart,
        if (chTitle.isNotEmpty) chTitle,
        if (langTag.isNotEmpty) langTag,
      ];

      return Chapter(
        id: id,
        title: titleParts.join(' '),
        url: '$normalizedBase/chapter/$id',
        index: i,
        publishedAt: (publishAt != null && publishAt.length >= 10)
            ? publishAt.substring(0, 10)
            : null,
      );
    });
  }

  static int _langPriority(String lang) {
    switch (lang) {
      case 'zh-hk':
        return 0;
      case 'zh':
        return 1;
      case 'en':
        return 2;
      default:
        return 3;
    }
  }

  // ---------------------------------------------------------------------------
  // MangaSource interface implementation
  // ---------------------------------------------------------------------------

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final offset = ((page - 1).clamp(0, 9999)) * _pageSize;
    final items = await _queryMangaList(
      keyword: '',
      offset: offset,
      chineseOnly: true,
      sortKey: filter.sortKey.isNotEmpty ? filter.sortKey : 'followedCount',
      genreTagId: filter.genreKey,
    );
    return items.map(_parseManga).where((m) => m.id.isNotEmpty).toList();
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(page: page);
    }
    final offset = ((page - 1).clamp(0, 9999)) * _pageSize;

    // First query with Chinese translation filter (zh-hk & zh)
    var items = await _queryMangaList(
      keyword: trimmed,
      offset: offset,
      chineseOnly: true,
    );

    // If user typed a keyword and 0 Chinese-filtered results matched, retry globally
    // so they can still discover the title.
    if (items.isEmpty) {
      items = await _queryMangaList(
        keyword: trimmed,
        offset: offset,
        chineseOnly: false,
      );
    }

    return items.map(_parseManga).where((m) => m.id.isNotEmpty).toList();
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final mangaId = extractMangaId(url);
    final reqUrl = _buildUrl(
      '$_baseUrl/manga/$mangaId',
      const [
        MapEntry('includes[]', 'cover_art'),
        MapEntry('includes[]', 'author'),
        MapEntry('includes[]', 'artist'),
      ],
    );

    final payload = await _getJson(reqUrl);
    final data = payload['data'];
    if (data is! Map) {
      throw StateError('MangaDex 未回傳漫畫詳情');
    }
    return _parseManga(data);
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final mangaId = extractMangaId(url);

    // Primary: Traditional Chinese (zh-hk) + Simplified Chinese (zh)
    var rawFeed = await _fetchAllFeedPages(
      mangaId: mangaId,
      languages: chineseLanguages,
    );

    // Fallback: if 0 Chinese chapters exist on MangaDex, fetch available chapters
    if (rawFeed.isEmpty) {
      rawFeed = await _fetchAllFeedPages(
        mangaId: mangaId,
        languages: const [],
      );
    }

    return selectAndSortChapters(
      rawFeedItems: rawFeed,
      baseUrl: _baseUrl,
    );
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final chapterId = extractChapterId(chapterUrl);
    final payload = await _getJson('$_baseUrl/at-home/server/$chapterId');

    final serverBase = payload['baseUrl']?.toString() ?? '';
    final chapter = payload['chapter'];
    if (serverBase.isEmpty || chapter is! Map) {
      throw StateError('無法從 MangaDex At-Home 取得章節圖片伺服器');
    }

    final hash = chapter['hash']?.toString() ?? '';
    final qualityDir = useDataSaver ? 'data-saver' : 'data';
    final files = (chapter[useDataSaver ? 'dataSaver' : 'data'] as List<dynamic>?) ??
        (chapter['data'] as List<dynamic>?) ??
        const [];

    if (hash.isEmpty || files.isEmpty) {
      return const [];
    }

    return List<MangaPage>.generate(files.length, (i) {
      final fileName = files[i].toString();
      return MangaPage(
        index: i,
        imageUrl: '$serverBase/$qualityDir/$hash/$fileName',
        headers: imageHeaders,
      );
    });
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Future<List<Map<dynamic, dynamic>>> _queryMangaList({
    required String keyword,
    required int offset,
    required bool chineseOnly,
    String sortKey = 'followedCount',
    String genreTagId = '',
  }) async {
    final params = <MapEntry<String, String>>[
      MapEntry('limit', '$_pageSize'),
      MapEntry('offset', '$offset'),
      const MapEntry('includes[]', 'cover_art'),
      const MapEntry('includes[]', 'author'),
      const MapEntry('includes[]', 'artist'),
      const MapEntry('contentRating[]', 'safe'),
      const MapEntry('contentRating[]', 'suggestive'),
      if (chineseOnly) ...chineseLanguages.map(
        (lang) => MapEntry('availableTranslatedLanguage[]', lang),
      ),
      if (genreTagId.isNotEmpty) MapEntry('includedTags[]', genreTagId),
      if (keyword.isNotEmpty) ...[
        MapEntry('title', keyword),
        const MapEntry('order[relevance]', 'desc'),
      ] else ...[
        MapEntry('order[$sortKey]', 'desc'),
      ],
    ];

    final payload = await _getJson(_buildUrl('$_baseUrl/manga', params));
    final list = payload['data'] as List<dynamic>? ?? const [];
    return list.whereType<Map<dynamic, dynamic>>().toList();
  }

  Future<List<dynamic>> _fetchAllFeedPages({
    required String mangaId,
    required List<String> languages,
  }) async {
    final collected = <dynamic>[];
    var offset = 0;
    var total = 1;

    // Cap at 4 pages (2000 chapters) for safety.
    for (var guard = 0; guard < 4 && offset < total; guard++) {
      final params = <MapEntry<String, String>>[
        ...languages.map((l) => MapEntry('translatedLanguage[]', l)),
        const MapEntry('order[volume]', 'asc'),
        const MapEntry('order[chapter]', 'asc'),
        const MapEntry('limit', '$_feedLimit'),
        MapEntry('offset', '$offset'),
        const MapEntry('includeEmptyPages', '0'),
        const MapEntry('includeExternalUrl', '0'),
      ];

      final payload =
          await _getJson(_buildUrl('$_baseUrl/manga/$mangaId/feed', params));
      total = (payload['total'] as num?)?.toInt() ?? 0;
      final pageItems = payload['data'] as List<dynamic>? ?? const [];
      if (pageItems.isEmpty) break;

      collected.addAll(pageItems);
      offset += pageItems.length;
      if (pageItems.length < _feedLimit) break;
    }

    return collected;
  }

  Manga _parseManga(Map<dynamic, dynamic> raw) {
    final mangaId = raw['id']?.toString() ?? '';
    final attrs = raw['attributes'] as Map<dynamic, dynamic>? ?? const {};
    final relationships = raw['relationships'] as List<dynamic>? ?? const [];

    String? coverFile;
    final authorNames = <String>[];
    for (final rel in relationships) {
      if (rel is! Map) continue;
      final type = rel['type']?.toString();
      final relAttrs = rel['attributes'];
      if (relAttrs is! Map) continue;

      if (type == 'cover_art' && coverFile == null) {
        coverFile = relAttrs['fileName']?.toString();
      } else if (type == 'author' || type == 'artist') {
        final authorName = relAttrs['name']?.toString().trim() ?? '';
        if (authorName.isNotEmpty && !authorNames.contains(authorName)) {
          authorNames.add(authorName);
        }
      }
    }

    final tags = <String>[];
    final rawTags = attrs['tags'] as List<dynamic>? ?? const [];
    for (final t in rawTags) {
      if (t is! Map) continue;
      final tagAttrs = t['attributes'];
      if (tagAttrs is! Map) continue;
      final nameMap = _toStringMap(tagAttrs['name']);
      final label =
          nameMap['zh-hk'] ?? nameMap['zh'] ?? nameMap['en'] ?? '';
      if (label.isNotEmpty) tags.add(label);
    }

    final lastChapter = attrs['lastChapter']?.toString().trim();

    return Manga(
      id: mangaId,
      sourceId: id,
      title: pickLocalizedTitle(attrs),
      url: '$_baseUrl/manga/$mangaId',
      coverUrl: buildCoverUrl(mangaId, coverFile),
      author: authorNames.isNotEmpty ? authorNames.join(' / ') : '未知作者',
      description: pickLocalizedDescription(attrs),
      status: mapStatus(attrs['status']?.toString()),
      tags: tags,
      latestChapterTitle: (lastChapter != null && lastChapter.isNotEmpty)
          ? '第 $lastChapter 話'
          : null,
      lastUpdatedAt: ChapterClassifier.normalizeDate(
        attrs['updatedAt']?.toString(),
      ),
    );
  }

  Future<Map<String, dynamic>> _getJson(String fullUrl) async {
    final response = await _dio.get<dynamic>(
      fullUrl,
      options: Options(headers: _apiHeaders),
    );
    if (response.statusCode != 200) {
      throw StateError('MangaDex API 回應異常（HTTP ${response.statusCode}）');
    }
    final raw = response.data;
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String) return jsonDecode(raw) as Map<String, dynamic>;
    throw const FormatException('無法解析 MangaDex API 回應');
  }

  /// Explicitly encodes multi-value array query params (`includes[]=...`)
  /// so behavior is identical across all Dio versions.
  static String _buildUrl(
    String path,
    List<MapEntry<String, String>> params,
  ) {
    if (params.isEmpty) return path;
    final query = params
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
    return '$path?$query';
  }

  static Map<String, String> _toStringMap(dynamic value) {
    if (value is! Map) return const {};
    final out = <String, String>{};
    value.forEach((k, v) {
      final key = k.toString().toLowerCase();
      final val = v?.toString().trim() ?? '';
      if (val.isNotEmpty) out[key] = val;
    });
    return out;
  }

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return AppConstants.defaultMangaDexBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
