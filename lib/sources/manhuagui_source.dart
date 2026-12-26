import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/crypto/lz_string_helper.dart';
import '../core/network/web_proxy.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Public HTML + LZString Packer adapter for Manhuagui (`https://www.manhuagui.com`
/// and mirror domains such as `https://tw.manhuagui.com`).
///
/// Technical highlights:
/// - Pure Dart HTML parsing & LZString/Packer unpacking (no WebView required).
/// - Handles both plain HTML chapter lists and `__VIEWSTATE` LZString-compressed
///   chapter lists, preserving true ascending order across descending `<ul>` chunks.
/// - Unpacks `SMH.imgData({...}).preInit()` (and mobile `SMH.reader(...)` fallback),
///   properly percent-encoding Chinese path segments and attaching `e` / `m` tokens.
/// - Sends `User-Agent` + `Referer: <baseUrl>/` on all cover and chapter images
///   to satisfy `i.hamreus.com` hotlink checks.
class ManhuaguiSource extends MangaSource {
  ManhuaguiSource({
    String baseUrl = AppConstants.defaultManhuaguiBaseUrl,
    Dio? dio,
    bool? enableCloudflareFallback,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _isInjectedDio = dio != null,
        _enableCloudflareFallback =
            enableCloudflareFallback ?? (!kIsWeb && dio == null) {
    _dio = dio ??
        WebProxy.createDio(
          BaseOptions(
            connectTimeout: const Duration(seconds: kIsWeb ? 10 : 5),
            receiveTimeout: const Duration(seconds: 12),
            sendTimeout: const Duration(seconds: 10),
            followRedirects: true,
            validateStatus: (status) => status != null && status < 600,
          ),
        );
  }

  static const String imageCdnHost = 'https://i.hamreus.com';
  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';
  static const Duration _minRequestInterval = Duration(milliseconds: 350);
  static const Duration _htmlCacheTtl = Duration(seconds: 6);
  static const Duration _edgeProxyStickinessTtl = Duration(minutes: 15);

  late final Dio _dio;
  final bool _isInjectedDio;
  final bool _enableCloudflareFallback;
  String _baseUrl;
  DateTime? _lastRequestAt;
  DateTime? _preferEdgeProxyUntil;
  String? _preferredProxyKind; // 'eu' or 'cf'
  final Map<String, Future<String>> _inFlightHtml = {};
  final Map<String, ({String html, DateTime fetchedAt})> _htmlCache = {};

  @override
  String get id => 'manhuagui';

  @override
  String get name => '漫畫櫃';

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) {
    _baseUrl = _normalizeBaseUrl(value);
  }

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent': _desktopUserAgent,
        'Referer': '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'view', label: '人氣最高'),
          SourceFilterOption(key: 'update', label: '最新更新'),
          SourceFilterOption(key: 'rate', label: '最高評分'),
          SourceFilterOption(key: 'index', label: '最新上架'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: 'rexue', label: '熱血'),
          SourceFilterOption(key: 'maoxian', label: '冒險'),
          SourceFilterOption(key: 'mohuan', label: '魔幻'),
          SourceFilterOption(key: 'shengui', label: '神鬼'),
          SourceFilterOption(key: 'gaoxiao', label: '搞笑'),
          SourceFilterOption(key: 'aiqing', label: '愛情'),
          SourceFilterOption(key: 'kehuan', label: '科幻'),
          SourceFilterOption(key: 'xuanyi', label: '懸疑'),
          SourceFilterOption(key: 'tuili', label: '推理'),
          SourceFilterOption(key: 'xiaoyuan', label: '校園'),
          SourceFilterOption(key: 'jingji', label: '競技'),
          SourceFilterOption(key: 'wanjie', label: '已完結'),
        ],
      );

  /// Builds Manhuagui native list URL, e.g.:
  /// `/list/view.html`, `/list/update_p2.html`, `/list/rexue/view.html`, `/list/rexue/update_p2.html`.
  static String buildBrowseUrl({
    required String baseUrl,
    required SourceBrowseFilter filter,
    int page = 1,
  }) {
    final normalized = _normalizeBaseUrl(baseUrl);
    final sort = filter.sortKey.isNotEmpty ? filter.sortKey : 'view';
    final pageSuffix = page <= 1 ? '' : '_p$page';
    if (filter.genreKey.isNotEmpty) {
      return '$normalized/list/${filter.genreKey}/$sort$pageSuffix.html';
    }
    return '$normalized/list/$sort$pageSuffix.html';
  }

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final url = buildBrowseUrl(baseUrl: _baseUrl, filter: filter, page: page);
    final html = await _getHtml(url);
    return _parseListPageHtml(html);
  }

  Map<String, String> _pageHeaders({String? referer}) => {
        'User-Agent': _desktopUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7',
        'Referer': referer ?? '$_baseUrl/',
      };

  // ---------------------------------------------------------------------------
  // Static parsing helpers (unit-testable offline)
  // ---------------------------------------------------------------------------

  static String extractComicId(String urlOrId) {
    final trimmed = urlOrId.trim();
    final match = RegExp(r'/comic/(\d+)').firstMatch(trimmed);
    if (match != null) return match.group(1)!;
    return trimmed.replaceAll(RegExp(r'[^0-9]'), '');
  }

  static String normalizeImageUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    return trimmed;
  }

  /// Percent-encodes each path segment (e.g. Chinese chapter directory names)
  /// while preserving `/` separators, then appends `e` and `m` query parameters.
  static String buildPageImageUrl({
    required String path,
    required String fileName,
    Map<String, dynamic>? sl,
    String cdnHost = imageCdnHost,
  }) {
    final combined = '$path$fileName';
    final encodedPath = combined
        .split('/')
        .map((seg) => seg.isEmpty ? '' : Uri.encodeComponent(seg))
        .join('/');
    final normalizedPath =
        encodedPath.startsWith('/') ? encodedPath : '/$encodedPath';

    final e = sl?['e']?.toString();
    final m = sl?['m']?.toString();
    if (e != null && e.isNotEmpty && m != null && m.isNotEmpty) {
      return '$cdnHost$normalizedPath?e=${Uri.encodeQueryComponent(e)}&m=${Uri.encodeQueryComponent(m)}';
    }
    return '$cdnHost$normalizedPath';
  }

  /// Parses chapter HTML (either directly from `/comic/{id}/` or decompressed from
  /// `<input id="__VIEWSTATE" value="...">`) into ascending [Chapter] objects.
  ///
  /// Manhuagui renders each group's chapters across ascending `<ul>` chunks where
  /// each individual `<ul>` lists chapters in descending order (e.g. 60..1, 144..61).
  /// Reversing each `<ul>` individually restores true ascending order (1..60, 61..144).
  static List<Chapter> parseChaptersFromHtml({
    required String html,
    required String baseUrl,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);

    // If chapters are compressed inside #__VIEWSTATE, decompress first.
    var chapterAreaHtml = html;
    final viewStateMatch = RegExp(
      r'''id=["']__VIEWSTATE["'][^>]*value=["']([^"']+)["']''',
    ).firstMatch(html);
    if (viewStateMatch != null) {
      final decompressed =
          LzStringHelper.decompressFromBase64(viewStateMatch.group(1)!);
      if (decompressed.isNotEmpty) {
        chapterAreaHtml = decompressed;
      }
    }

    final chapters = <Chapter>[];
    final seenIds = <String>{};

    // Match group heading + its chapter-list container.
    final sectionPattern = RegExp(
      r'''<h4[^>]*>\s*<span>([^<]+)</span>\s*</h4>[\s\S]*?<div[^>]*class=["']chapter-list[^"']*["'][^>]*>([\s\S]*?)</div>''',
    );
    final sectionMatches = sectionPattern.allMatches(chapterAreaHtml).toList();

    if (sectionMatches.isNotEmpty) {
      for (var sIdx = 0; sIdx < sectionMatches.length; sIdx++) {
        final groupName = _decodeHtmlEntities(sectionMatches[sIdx].group(1)!.trim());
        final sectionBody = sectionMatches[sIdx].group(2)!;
        final isPrimaryGroup = sIdx == 0 || groupName == '单话' || groupName == '單話';
        _appendChaptersFromSection(
          sectionBody: sectionBody,
          baseUrl: normalizedBase,
          groupPrefix: isPrimaryGroup ? '' : '[$groupName] ',
          groupName: isPrimaryGroup ? null : groupName,
          chapters: chapters,
          seenIds: seenIds,
        );
      }
    } else {
      // Fallback: scan any chapter-list div directly.
      final listDivs = RegExp(
        r'''<div[^>]*class=["']chapter-list[^"']*["'][^>]*>([\s\S]*?)</div>''',
      ).allMatches(chapterAreaHtml);
      for (final div in listDivs) {
        _appendChaptersFromSection(
          sectionBody: div.group(1)!,
          baseUrl: normalizedBase,
          groupPrefix: '',
          groupName: null,
          chapters: chapters,
          seenIds: seenIds,
        );
      }
    }

    final detailDate = ChapterClassifier.normalizeDate(
      RegExp(r'''更新(?:于|於)[：:]?\s*([^<\s]+)''')
          .firstMatch(html)
          ?.group(1),
    );
    if (detailDate != null && chapters.isNotEmpty) {
      final latestPrimary = ChapterClassifier.pickLatestPrimaryChapter(chapters);
      final targetIdx = latestPrimary != null
          ? chapters.indexWhere((c) => c.id == latestPrimary.id)
          : chapters.length - 1;
      if (targetIdx >= 0) {
        final target = chapters[targetIdx];
        chapters[targetIdx] = Chapter(
          id: target.id,
          title: target.title,
          url: target.url,
          index: target.index,
          publishedAt: detailDate,
          group: target.group,
          category: target.category,
        );
      }
    }

    return chapters;
  }

  static void _appendChaptersFromSection({
    required String sectionBody,
    required String baseUrl,
    required String groupPrefix,
    required String? groupName,
    required List<Chapter> chapters,
    required Set<String> seenIds,
  }) {
    final ulMatches = RegExp(r'<ul[^>]*>([\s\S]*?)</ul>').allMatches(sectionBody);
    final linkPattern = RegExp(
      r'''<a[^>]*href=["'](/comic/\d+/(\d+)\.html)["'][^>]*title=["']([^"']+)["']''',
    );

    for (final ul in ulMatches) {
      final chunkLinks = linkPattern.allMatches(ul.group(1)!).toList();
      // Reverse each UL chunk individually to convert 60..1 -> 1..60.
      for (final link in chunkLinks.reversed) {
        final relPath = link.group(1)!;
        final chapterId = link.group(2)!;
        final rawTitle = _decodeHtmlEntities(link.group(3)!.trim());
        if (seenIds.contains(chapterId)) continue;
        seenIds.add(chapterId);

        chapters.add(
          Chapter(
            id: chapterId,
            title: '$groupPrefix$rawTitle',
            url: '$baseUrl$relPath',
            index: chapters.length,
            group: groupName,
          ),
        );
      }
    }
  }

  /// Parses page image URLs from unpacked `SMH.imgData({...})` or `SMH.reader({...})`.
  static List<String> parseImageUrlsFromUnpackedScript(String unpackedScript) {
    // Format 1: Desktop SMH.imgData({...}).preInit()
    final imgDataMatch =
        RegExp(r'SMH\.imgData\((\{[\s\S]*?\})\)').firstMatch(unpackedScript);
    if (imgDataMatch != null) {
      final data = jsonDecode(imgDataMatch.group(1)!) as Map<String, dynamic>;
      final path = data['path']?.toString() ?? '';
      final files = data['files'] as List<dynamic>? ?? const [];
      final sl = data['sl'] is Map
          ? Map<String, dynamic>.from(data['sl'] as Map)
          : null;

      return files
          .map((f) => f.toString())
          .where((f) => f.isNotEmpty)
          .map((f) => buildPageImageUrl(path: path, fileName: f, sl: sl))
          .toList();
    }

    // Format 2: Mobile SMH.reader({...}).preInit()
    final readerMatch =
        RegExp(r'SMH\.reader\((\{[\s\S]*?\})\)').firstMatch(unpackedScript);
    if (readerMatch != null) {
      final data = jsonDecode(readerMatch.group(1)!) as Map<String, dynamic>;
      final images = data['images'] as List<dynamic>? ?? const [];
      final sl = data['sl'] is Map
          ? Map<String, dynamic>.from(data['sl'] as Map)
          : null;

      return images
          .map((img) => img.toString())
          .where((img) => img.isNotEmpty)
          .map((img) {
            if (img.startsWith('http://') || img.startsWith('https://')) {
              return img;
            }
            return buildPageImageUrl(path: '', fileName: img, sl: sl);
          })
          .toList();
    }

    return const [];
  }

  // ---------------------------------------------------------------------------
  // MangaSource interface implementation
  // ---------------------------------------------------------------------------

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(page: page);
    }

    final encoded = Uri.encodeComponent(trimmed);
    final url = '$_baseUrl/s/${encoded}_p$page.html';
    final html = await _getHtml(url);

    return _parseSearchResultHtml(html);
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final comicId = extractComicId(url);
    final detailUrl = '$_baseUrl/comic/$comicId/';
    final html = await _getHtml(detailUrl);

    final title = _decodeHtmlEntities(
      RegExp(r'''<div[^>]*class=["']book-title["'][^>]*>\s*<h1[^>]*>([^<]+)</h1>''')
              .firstMatch(html)
              ?.group(1)
              ?.trim() ??
          comicId,
    );

    final coverRaw = RegExp(
      r'''<p[^>]*class=["']hcover["'][^>]*>[\s\S]*?<img[^>]*(?:data-src|src)=["']([^"']+)["']''',
    ).firstMatch(html)?.group(1) ??
        '';

    final latestChapter = _decodeHtmlEntities(
      RegExp(r'''<p[^>]*class=["']hcover["'][^>]*>[\s\S]*?<span[^>]*class=["']text["'][^>]*>([^<]+)</span>''')
              .firstMatch(html)
              ?.group(1)
              ?.replaceFirst(RegExp(r'^更新至[：:]\s*'), '')
              .trim() ??
          '',
    );

    final authorSection = RegExp(
      r'''<strong>(?:漫[画畫])?作者[：:]</strong>([\s\S]*?)</span>''',
    ).firstMatch(html)?.group(1) ??
        '';
    final authors = RegExp(r'<a[^>]*>([^<]+)</a>')
        .allMatches(authorSection)
        .map((m) => _decodeHtmlEntities(m.group(1)!.trim()))
        .where((s) => s.isNotEmpty)
        .toList();

    final tagSection = RegExp(
      r'''<strong>漫[画畫][剧劇]情[：:]</strong>([\s\S]*?)</span>''',
    ).firstMatch(html)?.group(1) ??
        '';
    final tags = RegExp(r'<a[^>]*>([^<]+)</a>')
        .allMatches(tagSection)
        .map((m) => _decodeHtmlEntities(m.group(1)!.trim()))
        .where((s) => s.isNotEmpty)
        .toList();

    final isFinished = html.contains('<span class="finish">') ||
        html.contains('已完结') ||
        html.contains('已完結');

    final introRaw = RegExp(r'''<div[^>]*id=["']intro-all["'][^>]*>([\s\S]*?)</div>\s*</div>''')
            .firstMatch(html)
            ?.group(1) ??
        RegExp(r'''<div[^>]*id=["']intro-cut["'][^>]*>([\s\S]*?)</div>''')
            .firstMatch(html)
            ?.group(1) ??
        '';
    final description = _stripHtml(introRaw);

    final detailDate = ChapterClassifier.normalizeDate(
      RegExp(r'''更新(?:于|於)[：:]?\s*([^<\s]+)''')
          .firstMatch(html)
          ?.group(1),
    );

    return Manga(
      id: comicId,
      sourceId: id,
      title: title,
      url: detailUrl,
      coverUrl: normalizeImageUrl(coverRaw),
      author: authors.isNotEmpty ? authors.join(' / ') : '未知作者',
      description: description,
      status: isFinished ? '已完結' : '連載中',
      tags: tags,
      latestChapterTitle: latestChapter.isNotEmpty ? latestChapter : null,
      lastUpdatedAt: detailDate,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final comicId = extractComicId(url);
    final detailUrl = '$_baseUrl/comic/$comicId/';
    final html = await _getHtml(detailUrl);

    return parseChaptersFromHtml(html: html, baseUrl: _baseUrl);
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final comicId = extractComicId(chapterUrl);
    final html = await _getHtml(
      chapterUrl,
      referer: comicId.isNotEmpty ? '$_baseUrl/comic/$comicId/' : '$_baseUrl/',
    );

    final unpacked = LzStringHelper.extractAndUnpackManhuaguiScript(html);
    if (unpacked == null || unpacked.isEmpty) {
      throw StateError('無法從漫畫櫃章節頁面解析圖片腳本');
    }

    final urls = parseImageUrlsFromUnpackedScript(unpacked);
    return List<MangaPage>.generate(
      urls.length,
      (i) => MangaPage(
        index: i,
        imageUrl: urls[i],
        headers: imageHeaders,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  List<Manga> _parseListPageHtml(String html) {
    final listMatch =
        RegExp(r'''id=["']contList["'][^>]*>([\s\S]*?)</ul>''').firstMatch(html);
    final area = listMatch?.group(1) ?? html;

    final results = <Manga>[];
    final liPattern = RegExp(r'<li[^>]*>([\s\S]*?)</li>');
    for (final li in liPattern.allMatches(area)) {
      final block = li.group(1)!;
      final hrefMatch = RegExp(
        r'''<a[^>]*class=["']bcover["'][^>]*href=["'](/comic/(\d+)/?)["'][^>]*title=["']([^"']+)["']''',
      ).firstMatch(block);
      if (hrefMatch == null) continue;

      final comicId = hrefMatch.group(2)!;
      final title = _decodeHtmlEntities(hrefMatch.group(3)!.trim());
      final coverRaw = RegExp(r'''<img[^>]*data-src=["']([^"']+)["']''')
              .firstMatch(block)
              ?.group(1) ??
          RegExp(r'''<img[^>]*src=["']([^"']+)["']''')
              .firstMatch(block)
              ?.group(1) ??
          '';
      final tt = _decodeHtmlEntities(
        RegExp(r'''<span[^>]*class=["']tt["'][^>]*>([^<]+)</span>''')
                .firstMatch(block)
                ?.group(1)
                ?.trim() ??
            '',
      );
      final finished = block.contains('class="fd"') || tt.contains('[完]');

      final updateOn = ChapterClassifier.normalizeDate(
        RegExp(r'''class=["']updateon["'][^>]*>([^<]+)<''')
            .firstMatch(block)
            ?.group(1),
      );

      results.add(
        Manga(
          id: comicId,
          sourceId: id,
          title: title,
          url: '$_baseUrl/comic/$comicId/',
          coverUrl: normalizeImageUrl(coverRaw),
          status: finished ? '已完結' : '連載中',
          latestChapterTitle: tt.isNotEmpty ? tt : null,
          lastUpdatedAt: updateOn,
        ),
      );
    }

    return results;
  }

  List<Manga> _parseSearchResultHtml(String html) {
    final boxMatch = RegExp(
      r'''class=["']book-result["'][^>]*>\s*<ul[^>]*>([\s\S]*?)</ul>''',
    ).firstMatch(html);
    if (boxMatch == null) return const [];

    final results = <Manga>[];
    final items = RegExp(r'''<li[^>]*class=["']cf["'][^>]*>([\s\S]*?)</li>''')
        .allMatches(boxMatch.group(1)!);

    for (final item in items) {
      final block = item.group(1)!;
      final coverLink = RegExp(
        r'''<a[^>]*class=["']bcover["'][^>]*href=["'](/comic/(\d+)/?)["'][^>]*title=["']([^"']+)["']''',
      ).firstMatch(block);
      if (coverLink == null) continue;

      final comicId = coverLink.group(2)!;
      final title = _decodeHtmlEntities(coverLink.group(3)!.trim());

      final coverRaw = RegExp(r'''<img[^>]*data-src=["']([^"']+)["']''')
              .firstMatch(block)
              ?.group(1) ??
          RegExp(r'''<img[^>]*src=["']([^"']+)["']''')
              .firstMatch(block)
              ?.group(1) ??
          '';

      final tt = _decodeHtmlEntities(
        RegExp(r'''<span[^>]*class=["']tt["'][^>]*>([^<]+)</span>''')
                .firstMatch(block)
                ?.group(1)
                ?.trim() ??
            '',
      );

      final statusText = RegExp(
        r'''<strong>[状狀][态態][：:]</strong>\s*<span[^>]*>([^<]+)</span>''',
      ).firstMatch(block)?.group(1)?.trim() ??
          '';
      final status = statusText.contains('完') ? '已完結' : '連載中';

      final authorSection =
          RegExp(r'<strong>(?:漫[画畫])?作者[：:]</strong>([\s\S]*?)</span>')
              .firstMatch(block)
              ?.group(1) ??
              '';
      final authors = RegExp(r'<a[^>]*>([^<]+)</a>')
          .allMatches(authorSection)
          .map((m) => _decodeHtmlEntities(m.group(1)!.trim()))
          .where((s) => s.isNotEmpty)
          .toList();

      final tagSection =
          RegExp(r'<strong>[类類]型[：:]</strong>([\s\S]*?)</span>')
              .firstMatch(block)
              ?.group(1) ??
              '';
      final tags = RegExp(r'<a[^>]*>([^<]+)</a>')
          .allMatches(tagSection)
          .map((m) => _decodeHtmlEntities(m.group(1)!.trim()))
          .where((s) => s.isNotEmpty)
          .toList();

      final introRaw = RegExp(r'''<dd[^>]*class=["']intro["'][^>]*>([\s\S]*?)</dd>''')
              .firstMatch(block)
              ?.group(1) ??
          '';
      final intro = _stripHtml(introRaw)
          .replaceFirst(RegExp(r'^[简簡]介[：:]\s*'), '')
          .replaceAll(RegExp(r'\[[详詳]情\]$'), '')
          .trim();

      final searchDate = ChapterClassifier.maxDate([
        RegExp(r'''更新(?:于|於)[：:]?\s*(?:<[^>]+>\s*)*([^<\s]+)''')
            .firstMatch(block)
            ?.group(1),
        RegExp(r'''class=["']updateon["'][^>]*>([^<]+)<''')
            .firstMatch(block)
            ?.group(1),
        RegExp(r'''(\d{4}-\d{1,2}-\d{1,2})''').firstMatch(block)?.group(1),
      ]);

      results.add(
        Manga(
          id: comicId,
          sourceId: id,
          title: title,
          url: '$_baseUrl/comic/$comicId/',
          coverUrl: normalizeImageUrl(coverRaw),
          author: authors.isNotEmpty ? authors.join(' / ') : '未知作者',
          description: intro,
          status: status,
          tags: tags,
          latestChapterTitle: tt.isNotEmpty ? tt : null,
          lastUpdatedAt: searchDate,
        ),
      );
    }

    return results;
  }

  static String? alternateMirrorUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    if (uri.host == 'www.manhuagui.com') {
      return uri.replace(host: 'tw.manhuagui.com').toString();
    }
    if (uri.host == 'tw.manhuagui.com') {
      return uri.replace(host: 'www.manhuagui.com').toString();
    }
    return null;
  }

  Future<void> _throttleIfNeeded() async {
    if (_isInjectedDio) return;
    final last = _lastRequestAt;
    if (last != null) {
      final elapsed = DateTime.now().difference(last);
      if (elapsed < _minRequestInterval) {
        await Future<void>.delayed(_minRequestInterval - elapsed);
      }
    }
    _lastRequestAt = DateTime.now();
  }

  static bool _isRetryableStatus(int? status) =>
      status == 429 || status == 502 || status == 503 || status == 504;

  static String buildUnavailableMessage({bool isWeb = kIsWeb}) {
    if (isWeb) {
      return '漫畫櫃主站暫時封鎖或無回應網頁版雲端代理（連線逾時），'
          '建議在網頁版改用「漫畫人」、「拷貝漫畫」或「瓜子漫畫」，'
          '或使用 Android App 版閱讀漫畫櫃。';
    }
    return '漫畫櫃連線逾時或暫時限流，請稍後重試';
  }

  Future<String> _getHtml(String url, {String? referer}) {
    final now = DateTime.now();
    if (!_isInjectedDio) {
      final cached = _htmlCache[url];
      if (cached != null && now.difference(cached.fetchedAt) < _htmlCacheTtl) {
        return Future<String>.value(cached.html);
      }
    }

    final existing = _inFlightHtml[url];
    if (existing != null) return existing;

    final future = _fetchHtmlUncached(url, referer: referer).then((html) {
      if (!_isInjectedDio) {
        _htmlCache[url] = (html: html, fetchedAt: DateTime.now());
      }
      return html;
    }).whenComplete(() {
      _inFlightHtml.remove(url);
    });
    _inFlightHtml[url] = future;
    return future;
  }

  /// Attempts to fetch [targetUrl] via our edge proxy chain:
  /// 1. Frankfurt Europe (`fra1`) Edge Proxy (`/api/eu-proxy`), which resolves
  ///    Manhuagui via European GeoDNS (`107.189.8.124`, ~70ms) and bypasses
  ///    Hong Kong / Asia ISP & HKG edge blackholes.
  /// 2. Cloudflare Worker (`mmr-proxy.tobytoman24.workers.dev`) as secondary
  ///    backup in case the Vercel EU proxy is unreachable on a network.
  Future<String?> _tryFetchViaEdgeProxies(
    String targetUrl, {
    String? referer,
  }) async {
    final headers = _pageHeaders(referer: referer);
    final euUrl = WebProxy.buildEuEdgeProxyUrl(targetUrl, headers: headers);
    final cfUrl =
        WebProxy.buildCloudflareFallbackUrl(targetUrl, headers: headers);

    final ordered = <({String kind, String url})>[
      if (_preferredProxyKind == 'cf') ...[
        if (cfUrl != null) (kind: 'cf', url: cfUrl),
        if (euUrl != null) (kind: 'eu', url: euUrl),
      ] else ...[
        if (euUrl != null) (kind: 'eu', url: euUrl),
        if (cfUrl != null) (kind: 'cf', url: cfUrl),
      ],
    ];

    for (final entry in ordered) {
      try {
        final response = await _dio.get<String>(
          entry.url,
          options: Options(
            headers: const {
              'Accept':
                  'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            },
            responseType: ResponseType.plain,
          ),
        );
        if (response.statusCode == 200 &&
            (response.data?.isNotEmpty ?? false)) {
          _preferredProxyKind = entry.kind;
          _preferEdgeProxyUntil = DateTime.now().add(_edgeProxyStickinessTtl);
          WebProxy.markCloudflarePreferredFor(
            targetUrl,
            ttl: _edgeProxyStickinessTtl,
          );
          return response.data;
        }
      } catch (_) {
        // Try next proxy candidate before falling back to caller error.
      }
    }
    return null;
  }

  Future<String> _fetchHtmlUncached(String url, {String? referer}) async {
    final candidates = <String>[
      url,
      if ((!_isInjectedDio || _enableCloudflareFallback) &&
          alternateMirrorUrl(url) != null)
        alternateMirrorUrl(url)!,
    ];

    // If direct connections recently timed out or aborted on this network
    // (e.g. HKBN home Wi-Fi GeoDNS blackhole or mobile 5G ECONNABORTED),
    // stick straight to the working edge proxy to avoid repeated 5s delays.
    var triedEdgeProxyFirst = false;
    if (!kIsWeb &&
        _enableCloudflareFallback &&
        _preferEdgeProxyUntil != null &&
        DateTime.now().isBefore(_preferEdgeProxyUntil!)) {
      triedEdgeProxyFirst = true;
      final proxied = await _tryFetchViaEdgeProxies(url, referer: referer);
      if (proxied != null) return proxied;
      _preferEdgeProxyUntil = null;
      _preferredProxyKind = null;
    }

    Object? lastError;
    var sawProxyTimeoutOrGateway = false;
    for (var hostIdx = 0; hostIdx < candidates.length; hostIdx++) {
      final targetUrl = candidates[hostIdx];
      final targetUri = Uri.tryParse(targetUrl);
      final targetReferer = hostIdx == 0
          ? referer
          : (targetUri != null
              ? '${targetUri.scheme}://${targetUri.host}/'
              : referer);

      // On Web, try each mirror once so blocked origins fail fast instead of spinning.
      final maxAttempts = (_isInjectedDio || kIsWeb) ? 1 : 2;
      for (var attempt = 0; attempt < maxAttempts; attempt++) {
        await _throttleIfNeeded();
        try {
          final response = await _dio.get<String>(
            targetUrl,
            options: Options(
              headers: _pageHeaders(referer: targetReferer),
              responseType: ResponseType.plain,
            ),
          );
          if (response.statusCode == 200) {
            return response.data ?? '';
          }
          if (response.statusCode == 502 || response.statusCode == 504) {
            sawProxyTimeoutOrGateway = true;
          }
          lastError = StateError('漫畫櫃伺服器回應異常（HTTP ${response.statusCode}）');
          if (!_isRetryableStatus(response.statusCode)) {
            break;
          }
        } catch (e) {
          final isConnectionAbort = e is DioException &&
              (e.type == DioExceptionType.connectionError ||
                  e.type == DioExceptionType.connectionTimeout ||
                  e.type == DioExceptionType.receiveTimeout);
          if (isConnectionAbort) {
            sawProxyTimeoutOrGateway = true;
          }
          lastError = e;
          // Connection resets/aborts and TCP connect timeouts (e.g. HKBN Asia
          // origin blackhole) won't heal in 650ms; fail over to edge proxy fast.
          if (e is DioException &&
              (e.type == DioExceptionType.connectionError ||
                  e.type == DioExceptionType.connectionTimeout)) {
            break;
          }
        }

        if (attempt + 1 < maxAttempts) {
          await Future<void>.delayed(
            Duration(milliseconds: 650 * (attempt + 1)),
          );
        }
      }
    }

    // Native Android/Windows automatic failover to Frankfurt EU Edge Proxy
    // (with Cloudflare Worker secondary fallback) when direct connections fail.
    if (!kIsWeb && _enableCloudflareFallback && !triedEdgeProxyFirst) {
      for (final candidate in candidates) {
        final targetUri = Uri.tryParse(candidate);
        final targetReferer = candidate == url
            ? referer
            : (targetUri != null
                ? '${targetUri.scheme}://${targetUri.host}/'
                : referer);
        final proxied = await _tryFetchViaEdgeProxies(
          candidate,
          referer: targetReferer,
        );
        if (proxied != null) return proxied;
      }
    }

    if (kIsWeb && sawProxyTimeoutOrGateway) {
      throw StateError(buildUnavailableMessage(isWeb: true));
    }
    if (lastError is Error) throw lastError;
    if (lastError is Exception) throw lastError;
    throw StateError(buildUnavailableMessage(isWeb: kIsWeb));
  }

  static String _stripHtml(String input) {
    return _decodeHtmlEntities(
      input
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'</p>|</div>', caseSensitive: false), '\n')
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll(RegExp(r'\n{3,}'), '\n\n')
          .trim(),
    );
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&ldquo;', '「')
        .replaceAll('&rdquo;', '」');
  }

  static String _normalizeBaseUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return AppConstants.defaultManhuaguiBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
