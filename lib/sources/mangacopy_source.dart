import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/crypto/aes_cbc_helper.dart';
import '../core/network/http_client.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Real [MangaSource] adapter for `https://www.mangacopy.com` (and mirrors).
///
/// Combines two verified public mechanisms from the target site:
/// 1. **H5 REST API** (`/api/v3/...`, `platform=1`):
///    - Search: `/api/v3/search/comic` (and `/api/v3/comics` for hot/popular when query is empty)
///    - Detail: `/api/v3/comic2/{path_word}`
///    - Chapters: `/api/v3/comic/{path_word}/group/{group}/chapters` (paginated)
///    - Chapter pages fallback: `/api/v3/comic/{path_word}/chapter2/{uuid}` with `words` permutation reordering
/// 2. **Desktop Web AES-128-CBC extraction** (`/comic/{path_word}` & `/comic/{path_word}/chapter/{uuid}`):
///    - Dynamically extracts the server-provided AES key (`ccz` / `cct`) & `#dnt` header
///    - Decrypts full chapter lists and full `contentKey` page image lists (avoiding H5 5-page preview truncation)
/// 3. **Hotlink Protection Handling**:
///    - Every cover and chapter image carries `User-Agent` and `Referer: <webBaseUrl>/` headers.
class MangaCopySource extends MangaSource {
  MangaCopySource({
    String baseUrl = AppConstants.defaultSourceBaseUrl,
    Dio? dio,
  }) : _baseUrl = _normalizeBaseUrl(baseUrl) {
    _httpClient = AppHttpClient(baseUrl: _baseUrl);
    _dio = dio ?? _httpClient.dio;
  }

  static const String _h5ApiVersion = '2026.10.16';
  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';
  static const int _pageSize = 20;
  static const int _chapterPageSize = 100;

  late final AppHttpClient _httpClient;
  late final Dio _dio;
  String _baseUrl;

  @override
  String get id => 'mangacopy';

  @override
  String get name => '拷貝漫畫 (MangaCopy)';

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) {
    _baseUrl = _normalizeBaseUrl(value);
    _httpClient.updateBaseUrl(_baseUrl);
  }

  /// Resolves the API origin from the configurable web [baseUrl].
  /// Example: `https://www.mangacopy.com` -> `https://api.mangacopy.com`.
  /// If the user already configured an `api.*` host (e.g. `https://api.copy4000.com`),
  /// it is returned unchanged.
  static String resolveApiBaseUrl(String baseUrl) {
    final normalized = _normalizeBaseUrl(baseUrl);
    final uri = Uri.tryParse(normalized);
    if (uri == null || uri.host.isEmpty) return normalized;

    if (uri.host.startsWith('www.')) {
      final apiHost = 'api.${uri.host.substring(4)}';
      return uri.replace(host: apiHost).toString();
    }
    return normalized;
  }

  String get apiBaseUrl => resolveApiBaseUrl(_baseUrl);

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Referer': '$_baseUrl/',
        'Accept': 'image/jpeg,image/png,image/webp,image/*,*/*;q=0.8',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: '-popular', label: '人氣最高'),
          SourceFilterOption(key: '-datetime_updated', label: '最新更新'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: 'aiqing', label: '愛情'),
          SourceFilterOption(key: 'huanlexiang', label: '歡樂向'),
          SourceFilterOption(key: 'maoxian', label: '冒險'),
          SourceFilterOption(key: 'qihuan', label: '奇幻'),
          SourceFilterOption(key: 'rexue', label: '熱血'),
          SourceFilterOption(key: 'xiaoyuan', label: '校園'),
          SourceFilterOption(key: 'kehuan', label: '科幻'),
          SourceFilterOption(key: 'xuanyi', label: '懸疑'),
          SourceFilterOption(key: 'kongbu', label: '恐怖'),
          SourceFilterOption(key: 'baihe', label: '百合'),
          SourceFilterOption(key: 'meishi', label: '美食'),
        ],
      );

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final offset = ((page - 1).clamp(0, 9999)) * _pageSize;
    final ordering =
        filter.sortKey.isNotEmpty ? filter.sortKey : '-popular';
    final query = <String, dynamic>{
      'platform': '1',
      'ordering': ordering,
      'limit': _pageSize,
      'offset': offset,
      if (filter.genreKey.isNotEmpty) 'theme': filter.genreKey,
    };

    final payload = await _getJsonApi(
      '$apiBaseUrl/api/v3/comics',
      queryParameters: query,
    );
    return _parseComicList(payload);
  }

  Map<String, String> get _h5ApiHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Accept': 'application/json',
        'Referer': '$_baseUrl/',
        'Origin': _baseUrl,
        'platform': '1',
        'version': _h5ApiVersion,
        'webp': '0',
        'region': '0',
      };

  Map<String, String> _webHtmlHeaders({String? referer}) => {
        'User-Agent': _desktopUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7',
        'Referer': referer ?? '$_baseUrl/',
      };

  /// Reconstructs the real page order from MangaCopy H5 `chapter2` response.
  /// Per the live H5 JS bundle: `ordered[words[i]] = contents[i]`.
  static List<String> reorderChapterImages({
    required List<dynamic> contents,
    required List<dynamic> words,
  }) {
    if (contents.isEmpty) return const [];

    if (words.isNotEmpty && words.length == contents.length) {
      final ordered = List<String?>.filled(contents.length, null);
      for (var i = 0; i < words.length; i++) {
        final targetIndex = (words[i] as num).toInt();
        final item = contents[i];
        final url = item is Map ? (item['url']?.toString() ?? '') : '';
        if (targetIndex >= 0 && targetIndex < ordered.length && url.isNotEmpty) {
          ordered[targetIndex] = url;
        }
      }
      final compacted = ordered.whereType<String>().toList();
      if (compacted.isNotEmpty) return compacted;
    }

    return contents
        .whereType<Map<dynamic, dynamic>>()
        .map((item) => item['url']?.toString() ?? '')
        .where((url) => url.isNotEmpty)
        .toList();
  }

  /// Extracts a comic's `path_word` from either a full URL or a bare path_word.
  static String extractPathWord(String urlOrPathWord) {
    final trimmed = urlOrPathWord.trim();
    final match = RegExp(r'/comic/([^/?#]+)').firstMatch(trimmed);
    if (match != null) return match.group(1)!;
    return trimmed;
  }

  /// Extracts `(pathWord, chapterUuid)` from a chapter URL like
  /// `https://www.mangacopy.com/comic/{pathWord}/chapter/{uuid}`.
  static ({String pathWord, String uuid}) extractChapterIds(String chapterUrl) {
    final match =
        RegExp(r'/comic/([^/?#]+)/chapter/([^/?#]+)').firstMatch(chapterUrl);
    if (match == null) {
      throw FormatException('Invalid MangaCopy chapter URL: $chapterUrl');
    }
    return (pathWord: match.group(1)!, uuid: match.group(2)!);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(page: page);
    }

    final offset = ((page - 1).clamp(0, 9999)) * _pageSize;
    final payload = await _getJsonApi(
      '$apiBaseUrl/api/v3/search/comic',
      fallbackUrl: '$_baseUrl/api/v3/search/comic',
      queryParameters: {
        'platform': '1',
        'q': trimmed,
        'limit': _pageSize,
        'offset': offset,
      },
    );
    final items = _parseComicList(payload);
    // `/api/v3/search/comic` omits `datetime_updated` and `last_chapter`.
    // Enrich results in bounded parallel batches so keyword search results
    // retain their latest update date and chapter title just like catalog browse.
    return _enrichSearchDates(items);
  }

  Future<List<Manga>> _enrichSearchDates(List<Manga> items) async {
    if (items.isEmpty) return items;
    final enriched = List<Manga>.from(items);
    const batchSize = 6;
    for (var start = 0; start < enriched.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, enriched.length);
      final futures = <Future<void>>[];
      for (var i = start; i < end; i++) {
        final item = enriched[i];
        if (item.lastUpdatedAt != null && item.latestChapterTitle != null) {
          continue;
        }
        final idx = i;
        futures.add(() async {
          try {
            final payload = await _getJsonApi(
              '$apiBaseUrl/api/v3/comic2/${item.id}',
              queryParameters: const {'platform': '1'},
            ).timeout(const Duration(seconds: 5));
            final results = _extractResultsMap(payload);
            final comic = results['comic'] as Map<dynamic, dynamic>?;
            if (comic == null) return;
            final date = ChapterClassifier.normalizeDate(
              comic['datetime_updated']?.toString(),
            );
            final lastCh = comic['last_chapter'];
            final latestTitle =
                lastCh is Map ? lastCh['name']?.toString() : null;
            final tags = _extractNames(comic['theme']);
            enriched[idx] = item.copyWith(
              lastUpdatedAt: date ?? item.lastUpdatedAt,
              latestChapterTitle: latestTitle ?? item.latestChapterTitle,
              status: _parseStatus(comic['status']),
              tags: tags.isNotEmpty ? tags : item.tags,
            );
          } catch (_) {
            // Keep original search item if single detail lookup fails or times out.
          }
        }());
      }
      await Future.wait(futures);
    }
    return enriched;
  }

  List<Manga> _parseComicList(Map<String, dynamic> payload) {
    final results = _extractResultsMap(payload);
    final rawList = results['list'] as List<dynamic>? ?? const [];

    return rawList.whereType<Map<dynamic, dynamic>>().map((raw) {
      final pathWord = raw['path_word']?.toString() ?? '';
      final authors = _joinNames(raw['author']);
      final themes = _extractNames(raw['theme']);

      return Manga(
        id: pathWord,
        sourceId: id,
        title: raw['name']?.toString() ?? '',
        url: '$_baseUrl/comic/$pathWord',
        coverUrl: _normalizeImageUrl(raw['cover']?.toString() ?? ''),
        author: authors.isNotEmpty ? authors : '未知作者',
        tags: themes,
        status: _parseStatus(raw['status']),
        latestChapterTitle: (raw['last_chapter'] is Map)
            ? raw['last_chapter']['name']?.toString()
            : null,
        lastUpdatedAt: ChapterClassifier.normalizeDate(
          raw['datetime_updated']?.toString(),
        ),
      );
    }).where((m) => m.id.isNotEmpty).toList();
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final pathWord = extractPathWord(url);

    try {
      final payload = await _getJsonApi(
        '$apiBaseUrl/api/v3/comic2/$pathWord',
        queryParameters: {'platform': '1'},
      );
      final results = _extractResultsMap(payload);
      final comic = results['comic'] as Map<dynamic, dynamic>?;
      if (comic == null) {
        throw StateError('API 未回傳漫畫詳情資料');
      }

      final authors = _joinNames(comic['author']);
      final tags = _extractNames(comic['theme']);
      final lastChapter = comic['last_chapter'];

      return Manga(
        id: pathWord,
        sourceId: id,
        title: comic['name']?.toString() ?? pathWord,
        url: '$_baseUrl/comic/$pathWord',
        coverUrl: _normalizeImageUrl(comic['cover']?.toString() ?? ''),
        author: authors.isNotEmpty ? authors : '未知作者',
        description: comic['brief']?.toString().trim() ?? '',
        status: _parseStatus(comic['status']),
        tags: tags,
        latestChapterTitle:
            lastChapter is Map ? lastChapter['name']?.toString() : null,
        lastUpdatedAt: ChapterClassifier.normalizeDate(
          comic['datetime_updated']?.toString(),
        ),
      );
    } catch (_) {
      // Fallback: parse metadata directly from desktop HTML page.
      return _parseDetailFromWebHtml(pathWord);
    }
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final pathWord = extractPathWord(url);

    // Strategy 1: H5 REST API (clean JSON, paginated)
    try {
      final apiChapters = await _fetchChaptersFromH5Api(pathWord);
      if (apiChapters.isNotEmpty) return apiChapters;
    } catch (_) {
      // Fall through to Web AES endpoint.
    }

    // Strategy 2: Desktop Web encrypted chapters endpoint (`/comicdetail/<pw>/chapters`)
    return _fetchChaptersFromWebAes(pathWord);
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final ids = extractChapterIds(chapterUrl);

    // Strategy 1: Desktop Web HTML (`contentKey` AES-128-CBC) -> returns ALL pages
    try {
      final webUrls = await _fetchPagesFromWebAes(ids.pathWord, ids.uuid);
      if (webUrls.isNotEmpty) {
        return List<MangaPage>.generate(
          webUrls.length,
          (i) => MangaPage(
            index: i,
            imageUrl: webUrls[i],
            headers: imageHeaders,
          ),
        );
      }
    } catch (_) {
      // Fall through to H5 API.
    }

    // Strategy 2: H5 REST API (`chapter2`) + `words` permutation reordering
    final payload = await _getJsonApi(
      '$apiBaseUrl/api/v3/comic/${ids.pathWord}/chapter2/${ids.uuid}',
      queryParameters: {'platform': '1'},
    );
    final results = _extractResultsMap(payload);
    final chapter = results['chapter'] as Map<dynamic, dynamic>?;
    if (chapter == null) {
      throw StateError('無法取得章節圖片資料');
    }

    final contents = chapter['contents'] as List<dynamic>? ?? const [];
    final words = chapter['words'] as List<dynamic>? ?? const [];
    final orderedUrls = reorderChapterImages(contents: contents, words: words);

    return List<MangaPage>.generate(
      orderedUrls.length,
      (i) => MangaPage(
        index: i,
        imageUrl: orderedUrls[i],
        headers: imageHeaders,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> _getJsonApi(
    String url, {
    String? fallbackUrl,
    Map<String, dynamic>? queryParameters,
  }) async {
    Response<dynamic> response;
    try {
      response = await _dio.get<dynamic>(
        url,
        queryParameters: queryParameters,
        options: Options(headers: _h5ApiHeaders),
      );
      if (response.statusCode == 404 && fallbackUrl != null) {
        response = await _dio.get<dynamic>(
          fallbackUrl,
          queryParameters: queryParameters,
          options: Options(headers: _h5ApiHeaders),
        );
      }
    } on DioException {
      if (fallbackUrl == null) rethrow;
      response = await _dio.get<dynamic>(
        fallbackUrl,
        queryParameters: queryParameters,
        options: Options(headers: _h5ApiHeaders),
      );
    }

    if (response.statusCode != 200) {
      throw StateError('伺服器回應異常（HTTP ${response.statusCode}）');
    }

    final raw = response.data;
    final Map<String, dynamic> data;
    if (raw is Map<String, dynamic>) {
      data = raw;
    } else if (raw is Map) {
      data = Map<String, dynamic>.from(raw);
    } else if (raw is String) {
      data = jsonDecode(raw) as Map<String, dynamic>;
    } else {
      throw const FormatException('無法解析 API JSON 回應');
    }

    final apiCode = (data['code'] as num?)?.toInt();
    if (apiCode != null && apiCode != 200) {
      final msg = data['message']?.toString() ?? 'API 錯誤 ($apiCode)';
      throw StateError('API 錯誤 ($apiCode)：$msg');
    }
    return data;
  }

  Future<List<Chapter>> _fetchChaptersFromH5Api(String pathWord) async {
    // Discover all available groups (e.g. default=默認, tankobon=单行本, extra=番外).
    final groupEntries = <({String key, String name})>[];
    try {
      final detailPayload = await _getJsonApi(
        '$apiBaseUrl/api/v3/comic2/$pathWord',
        queryParameters: {'platform': '1'},
      );
      final groups = _extractResultsMap(detailPayload)['groups'];
      if (groups is Map && groups.isNotEmpty) {
        // Put 'default' first, then remaining groups (capped at 4 to keep load snappy).
        if (groups.containsKey('default')) {
          final g = groups['default'];
          final gName = g is Map ? (g['name']?.toString().trim() ?? '默認') : '默認';
          groupEntries.add((key: 'default', name: gName));
        }
        for (final entry in groups.entries) {
          final k = entry.key.toString();
          if (k == 'default') continue;
          final g = entry.value;
          final gName = g is Map ? (g['name']?.toString().trim() ?? k) : k;
          groupEntries.add((key: k, name: gName));
          if (groupEntries.length >= 4) break;
        }
      }
    } catch (_) {
      // Fall back to default group.
    }
    if (groupEntries.isEmpty) {
      groupEntries.add((key: 'default', name: '默認'));
    }

    final allChapters = <Chapter>[];
    final seenIds = <String>{};

    for (final grp in groupEntries) {
      var offset = 0;
      var total = 1;
      final isDefault = grp.key == 'default';

      while (offset < total) {
        Map<String, dynamic> payload;
        try {
          payload = await _getJsonApi(
            '$apiBaseUrl/api/v3/comic/$pathWord/group/${grp.key}/chapters',
            queryParameters: {
              'limit': _chapterPageSize,
              'offset': offset,
              'platform': '1',
            },
          );
        } catch (_) {
          if (isDefault && allChapters.isEmpty) rethrow;
          break;
        }
        final results = _extractResultsMap(payload);
        total = (results['total'] as num?)?.toInt() ?? 0;
        final list = results['list'] as List<dynamic>? ?? const [];
        if (list.isEmpty) break;

        for (final raw in list) {
          if (raw is! Map) continue;
          final uuid = raw['uuid']?.toString() ?? '';
          if (uuid.isEmpty || !seenIds.add(uuid)) continue;
          final rawName = raw['name']?.toString().trim() ?? '第 ${allChapters.length + 1} 話';
          final groupLabel = isDefault ? null : grp.name;
          final prefix = (!isDefault && grp.name.isNotEmpty && !rawName.startsWith('['))
              ? '[${grp.name}] '
              : '';
          allChapters.add(
            Chapter(
              id: uuid,
              title: '$prefix$rawName',
              url: '$_baseUrl/comic/$pathWord/chapter/$uuid',
              index: allChapters.length,
              publishedAt: ChapterClassifier.normalizeDate(
                raw['datetime_created']?.toString(),
              ),
              group: groupLabel,
            ),
          );
        }

        offset += list.length;
        if (list.length < _chapterPageSize) break;
      }
    }

    return allChapters;
  }

  Future<List<Chapter>> _fetchChaptersFromWebAes(String pathWord) async {
    final detailUrl = '$_baseUrl/comic/$pathWord';
    final detailResp = await _dio.get<String>(
      detailUrl,
      options: Options(
        headers: _webHtmlHeaders(),
        responseType: ResponseType.plain,
      ),
    );
    final html = detailResp.data ?? '';
    final key = _extractJsVar(html, const ['ccz', 'dio', 'ccy']);
    if (key == null || key.length != 16) {
      throw StateError('無法從詳情頁提取章節解密金鑰');
    }

    final dnt = RegExp(r'''id=["']dnt["'][^>]*value=["']([^"']+)["']''')
            .firstMatch(html)
            ?.group(1) ??
        '1';

    final chResp = await _dio.get<dynamic>(
      '$_baseUrl/comicdetail/$pathWord/chapters',
      options: Options(
        headers: {
          ..._webHtmlHeaders(referer: detailUrl),
          'Accept': 'application/json',
          'dnts': dnt,
        },
      ),
    );

    final raw = chResp.data;
    final map = raw is String
        ? jsonDecode(raw) as Map<String, dynamic>
        : Map<String, dynamic>.from(raw as Map);
    final encrypted = map['results']?.toString() ?? '';
    if (encrypted.length <= 16) {
      return const [];
    }

    final decryptedJson = jsonDecode(
      AesCbcHelper.decryptMangaCopyPayload(encrypted, key),
    ) as Map<String, dynamic>;

    final groups = decryptedJson['groups'] as Map<dynamic, dynamic>? ?? const {};
    final chapters = <Chapter>[];
    final seenIds = <String>{};
    final orderedKeys = <dynamic>[
      if (groups.containsKey('default')) 'default',
      ...groups.keys.where((k) => k != 'default'),
    ];

    for (final key in orderedKeys) {
      final groupData = groups[key];
      if (groupData is! Map) continue;
      final isDefault = key.toString() == 'default';
      final groupName = groupData['name']?.toString().trim() ?? key.toString();
      final rawChapters = groupData['chapters'] as List<dynamic>? ?? const [];
      for (final raw in rawChapters) {
        if (raw is! Map) continue;
        final uuid = raw['id']?.toString() ?? raw['uuid']?.toString() ?? '';
        if (uuid.isEmpty || !seenIds.add(uuid)) continue;
        final rawName = raw['name']?.toString().trim() ?? '第 ${chapters.length + 1} 話';
        final prefix = (!isDefault && groupName.isNotEmpty && !rawName.startsWith('['))
            ? '[$groupName] '
            : '';
        chapters.add(
          Chapter(
            id: uuid,
            title: '$prefix$rawName',
            url: '$_baseUrl/comic/$pathWord/chapter/$uuid',
            index: chapters.length,
            group: isDefault ? null : groupName,
          ),
        );
      }
    }

    return chapters;
  }

  Future<List<String>> _fetchPagesFromWebAes(
    String pathWord,
    String chapterUuid,
  ) async {
    final chapterUrl = '$_baseUrl/comic/$pathWord/chapter/$chapterUuid';
    final resp = await _dio.get<String>(
      chapterUrl,
      options: Options(
        headers: _webHtmlHeaders(referer: '$_baseUrl/comic/$pathWord'),
        responseType: ResponseType.plain,
      ),
    );
    final html = resp.data ?? '';

    final key = _extractJsVar(html, const ['cct', 'ccz', 'dio', 'ccy']);
    final contentKey = _extractJsVar(html, const ['contentKey']) ??
        RegExp(r'''class=["']imageData["'][^>]*contentKey=["']([^"']+)["']''')
            .firstMatch(html)
            ?.group(1);

    if (key == null ||
        key.length != 16 ||
        contentKey == null ||
        contentKey.length <= 16) {
      return const [];
    }

    final decrypted = jsonDecode(
      AesCbcHelper.decryptMangaCopyPayload(contentKey, key),
    ) as List<dynamic>;

    return decrypted
        .whereType<Map<dynamic, dynamic>>()
        .map((e) => e['url']?.toString() ?? '')
        .where((u) => u.isNotEmpty)
        .toList();
  }

  Future<Manga> _parseDetailFromWebHtml(String pathWord) async {
    final detailUrl = '$_baseUrl/comic/$pathWord';
    final resp = await _dio.get<String>(
      detailUrl,
      options: Options(
        headers: _webHtmlHeaders(),
        responseType: ResponseType.plain,
      ),
    );
    final html = resp.data ?? '';

    final title = RegExp(r'''<h6[^>]*title=["']([^"']+)["']''')
            .firstMatch(html)
            ?.group(1) ??
        pathWord;
    final cover = RegExp(
      r'''class=["']lazyload["'][^>]*data-src=["']([^"']+)["']''',
    ).firstMatch(html)?.group(1) ??
        '';
    final intro = RegExp(r'''<p[^>]*class=["']intro["'][^>]*>([\s\S]*?)</p>''')
            .firstMatch(html)
            ?.group(1)
            ?.replaceAll(RegExp(r'<[^>]+>'), '')
            .trim() ??
        '';

    return Manga(
      id: pathWord,
      sourceId: id,
      title: title,
      url: detailUrl,
      coverUrl: cover,
      description: intro,
    );
  }

  static String? _extractJsVar(String html, List<String> names) {
    for (final name in names) {
      final m = RegExp(
        r'var\s+' + name + r'''\s*=\s*['"]([^'"]+)['"]''',
      ).firstMatch(html);
      if (m != null && (m.group(1)?.isNotEmpty ?? false)) {
        return m.group(1);
      }
    }
    return null;
  }

  static Map<String, dynamic> _extractResultsMap(Map<String, dynamic> payload) {
    final results = payload['results'];
    if (results is Map<String, dynamic>) return results;
    if (results is Map) return Map<String, dynamic>.from(results);
    return const {};
  }

  static String _joinNames(dynamic list) {
    return _extractNames(list).join(' / ');
  }

  static List<String> _extractNames(dynamic list) {
    if (list is! List) return const [];
    return list
        .whereType<Map<dynamic, dynamic>>()
        .map((e) => e['name']?.toString().trim() ?? '')
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static String _parseStatus(dynamic status) {
    if (status is Map && status['display'] != null) {
      return status['display'].toString();
    }
    if (status is num) {
      return status == 1 ? '已完結' : '連載中';
    }
    return '連載中';
  }

  static String _normalizeImageUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    if (trimmed.startsWith('http://')) {
      return 'https://${trimmed.substring(7)}';
    }
    return trimmed;
  }

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return AppConstants.defaultSourceBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
