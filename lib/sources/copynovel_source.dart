import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fast_gbk/fast_gbk.dart';

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/network/http_client.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/novel_content.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';
import 'mangacopy_source.dart';

/// Public REST API Light Novel adapter powered by CopyManga's Light Novel endpoints
/// (`https://api.mangacopy.com/api/v3/books`, `/search/books`, `/book/{pw}`, `/volumes`, `/volume/{id}`).
///
/// Features:
/// - Zero anti-bot / Cloudflare challenge on verified H5 REST endpoints (`platform=1`).
/// - Automatic UTF-8 and GBK text decoding for volume `.txt` files.
/// - Parses structured volume table-of-contents (`start_lines` / `end_lines`) and
///   inline volume illustrations (`content_type == 2`).
class CopyNovelSource extends MangaSource {
  CopyNovelSource({
    String baseUrl = AppConstants.defaultCopyNovelBaseUrl,
    Dio? dio,
  }) : _baseUrl = _normalizeBaseUrl(baseUrl) {
    _httpClient = AppHttpClient(baseUrl: _baseUrl);
    _dio = dio ?? _httpClient.dio;
  }

  static const String _h5ApiVersion = '2026.10.16';
  static const int _pageSize = 20;

  late final AppHttpClient _httpClient;
  late final Dio _dio;
  String _baseUrl;

  @override
  String get id => 'copynovel';

  @override
  String get name => '拷貝輕小說 (CopyNovel)';

  @override
  bool get isNovelSource => true;

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) {
    _baseUrl = _normalizeBaseUrl(value);
    _httpClient.updateBaseUrl(_baseUrl);
  }

  String get apiBaseUrl => MangaCopySource.resolveApiBaseUrl(_baseUrl);

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Referer': '$_baseUrl/',
        'Accept': 'image/jpeg,image/png,image/webp,image/*,*/*;q=0.8',
      };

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

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: '-popular', label: '人氣最高'),
          SourceFilterOption(key: '-datetime_updated', label: '最新更新'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: 'aiqing', label: '愛情'),
          SourceFilterOption(key: 'xiaoyuan', label: '校園'),
          SourceFilterOption(key: 'qihuan', label: '奇幻'),
          SourceFilterOption(key: 'qingchun', label: '青春'),
          SourceFilterOption(key: 'hougong', label: '後宮'),
          SourceFilterOption(key: 'zhandou', label: '戰鬥'),
          SourceFilterOption(key: 'huanlexiang', label: '歡樂向'),
          SourceFilterOption(key: 'maoxian', label: '冒險'),
          SourceFilterOption(key: 'xuanyi', label: '懸疑'),
          SourceFilterOption(key: 'kehuan', label: '科幻'),
          SourceFilterOption(key: 'chuanyue', label: '穿越'),
          SourceFilterOption(key: 'mofa', label: '魔法'),
          SourceFilterOption(key: 'heian', label: '黑暗'),
        ],
      );

  // ---------------------------------------------------------------------------
  // Static testable helpers
  // ---------------------------------------------------------------------------

  static String extractPathWord(String urlOrPathWord) {
    final trimmed = urlOrPathWord.trim();
    final match = RegExp(r'/book/([^/?#]+)').firstMatch(trimmed);
    if (match != null) return match.group(1)!;
    return trimmed;
  }

  static ({String pathWord, String volumeId}) extractVolumeIds(String volumeUrl) {
    final match =
        RegExp(r'/book/([^/?#]+)/volume/([^/?#]+)').firstMatch(volumeUrl);
    if (match == null) {
      throw FormatException('Invalid CopyNovel volume URL: $volumeUrl');
    }
    return (pathWord: match.group(1)!, volumeId: match.group(2)!);
  }

  /// Decodes raw volume text bytes using [encoding] (`UTF-8` or `GBK`/`GB2312`/`GB18030`).
  static String decodeVolumeBytes(List<int> bytes, String? encoding) {
    final enc = (encoding ?? 'utf-8').trim().toLowerCase();
    if (enc.contains('gb')) {
      try {
        return gbk.decode(bytes);
      } catch (_) {
        // Fallback to UTF-8 if a volume is mislabeled as GBK.
      }
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  /// Splits decoded volume text and `contents` metadata into ordered [NovelSection]s.
  static List<NovelSection> buildVolumeSections({
    required String rawText,
    required List<dynamic> contents,
    String fallbackTitle = '正文',
  }) {
    final normalizedText = rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalizedText.split('\n');
    final sections = <NovelSection>[];

    if (contents.isNotEmpty) {
      for (final item in contents) {
        if (item is! Map) continue;
        final title = item['name']?.toString().trim() ?? '';
        final contentType = (item['content_type'] as num?)?.toInt() ?? 1;

        if (contentType == 2) {
          final imgUrl = _normalizeImageUrl(item['content']?.toString() ?? '');
          if (imgUrl.isNotEmpty) {
            sections.add(
              NovelSection(
                title: title.isNotEmpty ? title : '插圖',
                imageUrl: imgUrl,
              ),
            );
          }
          continue;
        }

        final startRaw = (item['start_lines'] as num?)?.toInt() ?? 0;
        final endRaw = (item['end_lines'] as num?)?.toInt() ?? lines.length;
        final start = startRaw.clamp(0, lines.length);
        final end = endRaw.clamp(start, lines.length);
        final slice = lines.sublist(start, end).join('\n');
        final cleaned = _cleanSectionText(slice);
        if (cleaned.isNotEmpty) {
          sections.add(
            NovelSection(
              title: title.isNotEmpty ? title : fallbackTitle,
              text: cleaned,
            ),
          );
        }
      }
    }

    if (sections.isEmpty) {
      final cleaned = _cleanSectionText(normalizedText);
      if (cleaned.isNotEmpty) {
        sections.add(NovelSection(title: fallbackTitle, text: cleaned));
      }
    }

    return sections;
  }

  static String _cleanSectionText(String input) {
    final rawLines = input.split('\n');
    final paragraphs = <String>[];
    for (final line in rawLines) {
      final trimmed = line.replaceAll('\u3000', ' ').trim();
      if (trimmed.isEmpty) continue;
      paragraphs.add(trimmed);
    }
    return paragraphs.join('\n\n');
  }

  // ---------------------------------------------------------------------------
  // MangaSource interface implementation (Light Novel mode)
  // ---------------------------------------------------------------------------

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final offset = ((page - 1).clamp(0, 9999)) * _pageSize;
    final ordering = filter.sortKey.isNotEmpty ? filter.sortKey : '-popular';
    final query = <String, dynamic>{
      'platform': '1',
      'ordering': ordering,
      'limit': _pageSize,
      'offset': offset,
      if (filter.genreKey.isNotEmpty) 'theme': filter.genreKey,
    };

    final payload = await _getJsonApi(
      '$apiBaseUrl/api/v3/books',
      queryParameters: query,
    );
    return _parseBookList(payload);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(page: page);
    }

    final offset = ((page - 1).clamp(0, 9999)) * _pageSize;
    final payload = await _getJsonApi(
      '$apiBaseUrl/api/v3/search/books',
      fallbackUrl: '$_baseUrl/api/v3/search/books',
      queryParameters: {
        'platform': '1',
        'q': trimmed,
        'limit': _pageSize,
        'offset': offset,
      },
    );
    return _parseBookList(payload);
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final pathWord = extractPathWord(url);
    final payload = await _getJsonApi(
      '$apiBaseUrl/api/v3/book/$pathWord',
      queryParameters: {'platform': '1'},
    );
    final results = _extractResultsMap(payload);
    final book = results['book'] as Map<dynamic, dynamic>?;
    if (book == null) {
      throw StateError('API 未回傳輕小說詳情資料');
    }

    final authors = _joinNames(book['author']);
    final tags = _extractNames(book['theme']);
    final lastChapter = book['last_chapter'];

    return Manga(
      id: pathWord,
      sourceId: id,
      title: book['name']?.toString() ?? pathWord,
      url: '$_baseUrl/book/$pathWord',
      coverUrl: _normalizeImageUrl(book['cover']?.toString() ?? ''),
      author: authors.isNotEmpty ? authors : '未知作者',
      description: book['brief']?.toString().trim() ?? '',
      status: _parseStatus(book['status']),
      tags: tags,
      latestChapterTitle:
          lastChapter is Map ? lastChapter['name']?.toString() : null,
      lastUpdatedAt: ChapterClassifier.normalizeDate(
        book['datetime_updated']?.toString(),
      ),
      isNovel: true,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final pathWord = extractPathWord(url);
    final payload = await _getJsonApi(
      '$apiBaseUrl/api/v3/book/$pathWord/volumes',
      queryParameters: {'platform': '1'},
    );
    final results = _extractResultsMap(payload);
    final list = results['list'] as List<dynamic>? ?? const [];

    final chapters = <Chapter>[];
    for (var i = 0; i < list.length; i++) {
      final raw = list[i];
      if (raw is! Map) continue;
      final vid = raw['id']?.toString() ?? '';
      if (vid.isEmpty) continue;
      final name = raw['name']?.toString().trim() ?? '第 ${i + 1} 卷';
      final sectionCount = (raw['count'] as num?)?.toInt();
      chapters.add(
        Chapter(
          id: vid,
          title: name,
          url: '$_baseUrl/book/$pathWord/volume/$vid',
          index: (raw['index'] as num?)?.toInt() ?? i,
          publishedAt:
              sectionCount != null && sectionCount > 0 ? '共 $sectionCount 節' : null,
        ),
      );
    }
    return chapters;
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    // Extract any illustration pages if ever invoked through image flow.
    final novel = await getNovelContent(chapterUrl);
    final imgs = novel.sections.where((s) => s.isImage).toList();
    return List<MangaPage>.generate(
      imgs.length,
      (i) => MangaPage(
        index: i,
        imageUrl: imgs[i].imageUrl!,
        headers: imageHeaders,
      ),
    );
  }

  @override
  Future<NovelChapterContent> getNovelContent(String chapterUrl) async {
    final ids = extractVolumeIds(chapterUrl);
    final payload = await _getJsonApi(
      '$apiBaseUrl/api/v3/book/${ids.pathWord}/volume/${ids.volumeId}',
      queryParameters: {'platform': '1'},
    );
    final results = _extractResultsMap(payload);
    final volume = results['volume'] as Map<dynamic, dynamic>?;
    if (volume == null) {
      throw StateError('無法取得輕小說卷次內容');
    }

    final volumeTitle = volume['name']?.toString().trim() ?? '正文';
    final txtAddr = _normalizeImageUrl(volume['txt_addr']?.toString() ?? '');
    final txtEncoding = volume['txt_encoding']?.toString();
    final contents = volume['contents'] as List<dynamic>? ?? const [];

    String rawText = '';
    if (txtAddr.isNotEmpty) {
      final txtResp = await _dio.get<List<int>>(
        txtAddr,
        options: Options(
          headers: {
            'User-Agent': AppConstants.mobileUserAgent,
            'Referer': '$_baseUrl/',
          },
          responseType: ResponseType.bytes,
        ),
      );
      if (txtResp.statusCode != 200 || txtResp.data == null) {
        throw StateError('無法下載輕小說正文檔案（HTTP ${txtResp.statusCode}）');
      }
      rawText = decodeVolumeBytes(Uint8List.fromList(txtResp.data!), txtEncoding);
    }

    final sections = buildVolumeSections(
      rawText: rawText,
      contents: contents,
      fallbackTitle: volumeTitle,
    );

    return NovelChapterContent(
      title: volumeTitle,
      sections: sections,
      imageHeaders: imageHeaders,
    );
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  List<Manga> _parseBookList(Map<String, dynamic> payload) {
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
        url: '$_baseUrl/book/$pathWord',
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
        isNovel: true,
      );
    }).where((m) => m.id.isNotEmpty).toList();
  }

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
      throw StateError('拷貝輕小說伺服器回應異常（HTTP ${response.statusCode}）');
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
      throw const FormatException('無法解析輕小說 API JSON 回應');
    }

    final apiCode = (data['code'] as num?)?.toInt();
    if (apiCode != null && apiCode != 200) {
      final msg = data['message']?.toString() ?? 'API 錯誤 ($apiCode)';
      throw StateError('API 錯誤 ($apiCode)：$msg');
    }
    return data;
  }

  static Map<String, dynamic> _extractResultsMap(Map<String, dynamic> payload) {
    final results = payload['results'];
    if (results is Map<String, dynamic>) return results;
    if (results is Map) return Map<String, dynamic>.from(results);
    return const {};
  }

  static String _joinNames(dynamic list) => _extractNames(list).join(' / ');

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
    return trimmed;
  }

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return AppConstants.defaultCopyNovelBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
