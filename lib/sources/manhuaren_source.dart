import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/crypto/lz_string_helper.dart';
import '../core/network/web_proxy.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Public HTML + JSON + Dean Edwards Packer adapter for Manhuaren
/// (`https://www.manhuaren.com`).
///
/// Technical highlights:
/// - Pure Dart parsing and Packer unpacking (no WebView or external crypto deps).
/// - Uses native `POST /dm5.ashx` (`action=getclasscomics`) for catalog browsing
///   with sort/tag/status filters and pagination.
/// - Uses native `POST /pagerdata.ashx` (`t=7`) for paginated JSON search with
///   HTML `/search` fallback.
/// - Parses all chapter groups (`detail-list-select-1` 連載, `-2` 卷/單行本,
///   `-3` 番外) and reverses each descending list into true ascending order.
/// - Unpacks `eval(function(p,a,c,k,e,d)...)` -> `var newImgs=[...]` and sends
///   `User-Agent` + `Referer: <baseUrl>/` for `*.cdndm5.com` cover/page images.
class ManhuarenSource extends MangaSource {
  ManhuarenSource({
    String baseUrl = AppConstants.defaultManhuarenBaseUrl,
    Dio? dio,
  }) : _baseUrl = _normalizeBaseUrl(baseUrl) {
    _dio = dio ??
        WebProxy.createDio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 20),
            sendTimeout: const Duration(seconds: 15),
            followRedirects: true,
            validateStatus: (status) => status != null && status < 500,
          ),
        );
  }

  static const int _browsePageSize = 21;

  late final Dio _dio;
  String _baseUrl;

  @override
  String get id => 'manhuaren';

  @override
  String get name => '漫畫人 (Manhuaren)';

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) {
    _baseUrl = _normalizeBaseUrl(value);
  }

  @override
  Map<String, String> get imageHeaders => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Referer': '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: '10', label: '人氣最高'),
          SourceFilterOption(key: '2', label: '最新更新'),
          SourceFilterOption(key: '18', label: '最新上架'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: 'tag:31', label: '熱血'),
          SourceFilterOption(key: 'tag:2', label: '冒險'),
          SourceFilterOption(key: 'tag:26', label: '戀愛'),
          SourceFilterOption(key: 'tag:14', label: '奇幻'),
          SourceFilterOption(key: 'tag:37', label: '搞笑'),
          SourceFilterOption(key: 'tag:1', label: '校園'),
          SourceFilterOption(key: 'tag:25', label: '科幻'),
          SourceFilterOption(key: 'tag:17', label: '懸疑'),
          SourceFilterOption(key: 'tag:34', label: '競技'),
          SourceFilterOption(key: 'tag:15', label: '魔法'),
          SourceFilterOption(key: 'tag:8', label: '後宮'),
          SourceFilterOption(key: 'tag:29', label: '恐怖'),
          SourceFilterOption(key: 'tag:9', label: '治癒'),
          SourceFilterOption(key: 'status:2', label: '已完結'),
          SourceFilterOption(key: 'status:1', label: '連載中'),
        ],
      );

  Map<String, String> _pageHeaders({String? referer}) => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7',
        'Referer': referer ?? '$_baseUrl/',
      };

  Map<String, String> _ajaxHeaders({String? referer}) => {
        'User-Agent': AppConstants.mobileUserAgent,
        'Accept': 'application/json, text/javascript, */*; q=0.01',
        'Accept-Language': 'zh-TW,zh;q=0.9,en-US;q=0.8,en;q=0.7',
        'Referer': referer ?? '$_baseUrl/',
        'X-Requested-With': 'XMLHttpRequest',
      };

  // ---------------------------------------------------------------------------
  // Static parsing & request-building helpers (unit-testable offline)
  // ---------------------------------------------------------------------------

  /// Builds form parameters for `POST /dm5.ashx` (`action=getclasscomics`).
  static Map<String, dynamic> buildBrowseParams({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
    int pageSize = _browsePageSize,
  }) {
    final sort = filter.sortKey.isNotEmpty ? filter.sortKey : '10';
    var tagId = '0';
    var status = '0';

    if (filter.genreKey.startsWith('tag:')) {
      final parsed = filter.genreKey.substring(4).trim();
      if (parsed.isNotEmpty) tagId = parsed;
    } else if (filter.genreKey.startsWith('status:')) {
      final parsed = filter.genreKey.substring(7).trim();
      if (parsed.isNotEmpty) status = parsed;
    }

    return {
      'action': 'getclasscomics',
      'pageindex': page < 1 ? 1 : page,
      'pagesize': pageSize,
      'categoryid': '0',
      'tagid': tagId,
      'status': status,
      'usergroup': '0',
      'pay': '-1',
      'areaid': '0',
      'sort': sort,
      'iscopyright': '0',
    };
  }

  /// Extracts the canonical comic slug (e.g. `manhua-yiquanchaoren`) from a
  /// full URL, relative path, or bare slug.
  static String extractSlug(String urlOrSlug) {
    final trimmed = urlOrSlug.trim();
    if (trimmed.isEmpty) return '';

    final uri = Uri.tryParse(trimmed);
    var path = uri != null && uri.path.isNotEmpty ? uri.path : trimmed;

    // Strip query string or fragment if URI parsing left them intact.
    final qIdx = path.indexOf('?');
    if (qIdx >= 0) path = path.substring(0, qIdx);
    final hIdx = path.indexOf('#');
    if (hIdx >= 0) path = path.substring(0, hIdx);

    final segments = path.split('/').where((s) => s.trim().isNotEmpty).toList();
    if (segments.isEmpty) return '';
    return segments.first.trim();
  }

  static String normalizeImageUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    return trimmed;
  }

  /// Parses `POST /dm5.ashx` (`action=getclasscomics`) JSON response.
  static List<Manga> parseBrowseJson(
    dynamic rawData, {
    required String baseUrl,
  }) {
    if (rawData is String && rawData.trim().isEmpty) return const [];
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final decoded = rawData is String ? jsonDecode(rawData) : rawData;
    if (decoded is! Map<String, dynamic>) return const [];

    final items = decoded['UpdateComicItems'];
    if (items is! List) return const [];

    final results = <Manga>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final slug = extractSlug(item['UrlKey']?.toString() ?? '');
      if (slug.isEmpty) continue;

      final title = _decodeHtmlEntities(item['Title']?.toString().trim() ?? '');
      if (title.isEmpty) continue;

      final coverRaw = (item['ShowPicUrlB']?.toString().trim().isNotEmpty ?? false)
          ? item['ShowPicUrlB'].toString()
          : (item['ShowConver']?.toString() ?? '');
      final authors = _extractStringList(item['Author']);
      final desc = _decodeHtmlEntities(item['Content']?.toString().trim() ?? '');
      final latest = _decodeHtmlEntities(
        item['ShowLastPartName']?.toString().trim() ?? '',
      );
      final statusCode = item['Status'];
      final isFinished = statusCode == 1 || statusCode?.toString() == '1';

      final updatedDate = ChapterClassifier.maxDate([
            item['LastUpdateTime']?.toString(),
            item['LastPartTime']?.toString(),
            item['UpdateTime']?.toString(),
            item['ShowLastPartTime']?.toString(),
          ]) ??
          ChapterClassifier.normalizeDate(item['ShelvesTime']?.toString());

      results.add(
        Manga(
          id: slug,
          sourceId: 'manhuaren',
          title: title,
          url: '$normalizedBase/$slug/',
          coverUrl: normalizeImageUrl(coverRaw),
          author: authors.isNotEmpty ? authors.join(' / ') : '未知作者',
          description: desc,
          status: isFinished ? '已完結' : '連載中',
          latestChapterTitle: latest.isNotEmpty ? latest : null,
          lastUpdatedAt: updatedDate,
        ),
      );
    }
    return results;
  }

  /// Parses `POST /pagerdata.ashx` (`t=7`) JSON array search response.
  static List<Manga> parseSearchJson(
    dynamic rawData, {
    required String baseUrl,
  }) {
    if (rawData is String && rawData.trim().isEmpty) return const [];
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final decoded = rawData is String ? jsonDecode(rawData) : rawData;
    if (decoded is! List) return const [];

    final results = <Manga>[];
    for (final raw in decoded) {
      if (raw is! Map) continue;
      final item = Map<String, dynamic>.from(raw);
      final slug = extractSlug(item['Url']?.toString() ?? '');
      if (slug.isEmpty) continue;

      final title = _decodeHtmlEntities(item['Title']?.toString().trim() ?? '');
      if (title.isEmpty) continue;

      // Prefer vertical portrait cover (`BigPic`) over horizontal banner (`Pic`).
      final bigPic = item['BigPic']?.toString().trim() ?? '';
      final pic = item['Pic']?.toString().trim() ?? '';
      final coverRaw = bigPic.isNotEmpty ? bigPic : pic;

      final authors = _extractStringList(item['Author']);
      final tags = _extractStringList(item['TagList']);
      final desc = _decodeHtmlEntities(item['Content']?.toString().trim() ?? '');

      final latestRaw =
          (item['LastPartShowName']?.toString().trim().isNotEmpty ?? false)
              ? item['LastPartShowName'].toString()
              : (item['LastUpdateInfo']?.toString() ?? '');
      final latest = _decodeHtmlEntities(latestRaw.trim());

      final statusStr = item['Status']?.toString() ?? '';
      final isFinished = statusStr.contains('完');

      final updatedDate = ChapterClassifier.maxDate([
        item['LastPartTime']?.toString(),
        item['LastUpdateTime']?.toString(),
        item['UpdateTime']?.toString(),
        item['LastUpdateInfo']?.toString(),
      ]);

      results.add(
        Manga(
          id: slug,
          sourceId: 'manhuaren',
          title: title,
          url: '$normalizedBase/$slug/',
          coverUrl: normalizeImageUrl(coverRaw),
          author: authors.isNotEmpty ? authors.join(' / ') : '未知作者',
          description: desc,
          status: isFinished ? '已完結' : '連載中',
          tags: tags,
          latestChapterTitle: latest.isNotEmpty ? latest : null,
          lastUpdatedAt: updatedDate,
        ),
      );
    }
    return results;
  }

  /// Parses all chapter tabs (`detail-list-select-1`, `-2`, `-3`, ...) from a
  /// Manhuaren detail page into ascending [Chapter] objects (oldest -> newest).
  ///
  /// Manhuaren lists chapters in descending order inside each `<ul>` (e.g.
  /// 第256话..第1卷) and hides older rows using `style="display:none;"`.
  /// Reversing each `<ul>` individually restores true ascending reading order
  /// while capturing every chapter in a single request.
  static List<Chapter> parseChaptersFromHtml({
    required String html,
    required String baseUrl,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);

    // Map tab container ID -> display label from `titleSelect(..., 'detail-list-select-N')`.
    final tabLabels = <String, String>{};
    final tabPattern = RegExp(
      r'''titleSelect\([^)]*['"](detail-list-select-\d+)['"][^)]*\)[^>]*>([^<]+)</a>''',
    );
    for (final match in tabPattern.allMatches(html)) {
      final ulId = match.group(1)!;
      final label = _decodeHtmlEntities(match.group(2)!.trim());
      if (label.isNotEmpty) {
        tabLabels[ulId] = label;
      }
    }

    final chapters = <Chapter>[];
    final seenIds = <String>{};

    // Extract the comic's latest update date from the detail header (`detail-list-title-3`),
    // e.g. `13分钟前`, `12月03号`, or `2023-02-10`, so Bookshelf refresh always gets it.
    final detailLatestDate = ChapterClassifier.normalizeDate(
      RegExp(r'''class=["']detail-list-title-3["'][^>]*>([^<]+)<''')
          .firstMatch(html)
          ?.group(1),
    );

    final ulPattern = RegExp(
      r'''<ul[^>]*id=["'](detail-list-select-\d+)["'][^>]*>([\s\S]*?)</ul>''',
    );
    final ulMatches = ulPattern.allMatches(html).toList();

    for (var ulIndex = 0; ulIndex < ulMatches.length; ulIndex++) {
      final ulId = ulMatches[ulIndex].group(1)!;
      final ulBody = ulMatches[ulIndex].group(2)!;
      final groupLabel = tabLabels[ulId] ?? _fallbackGroupLabel(ulId);
      final isPrimaryGroup = ulId == 'detail-list-select-1' ||
          groupLabel == '连载' ||
          groupLabel == '連載' ||
          (ulIndex == 0 && tabLabels.isEmpty);
      final prefix =
          (!isPrimaryGroup && groupLabel.isNotEmpty) ? '[$groupLabel] ' : '';

      final anchorMatches = RegExp(
        r'''<a([^>]*href=["']/m(\d+)/?["'][^>]*)>([\s\S]*?)</a>''',
      ).allMatches(ulBody).toList();

      // Reverse descending list -> ascending order (oldest -> newest).
      final reversedAnchors = anchorMatches.reversed.toList();
      for (var i = 0; i < reversedAnchors.length; i++) {
        final match = reversedAnchors[i];
        final attrs = match.group(1) ?? '';
        final chapterId = match.group(2)!;
        final innerText = _stripHtml(match.group(3) ?? '').trim();
        if (seenIds.contains(chapterId)) continue;
        seenIds.add(chapterId);

        final titleAttr = _decodeHtmlEntities(
          RegExp(r'''title=["']([^"']*)["']''')
                  .firstMatch(attrs)
                  ?.group(1)
                  ?.trim() ??
              '',
        );

        String displayTitle;
        if (innerText.isNotEmpty &&
            titleAttr.isNotEmpty &&
            !innerText.contains(titleAttr)) {
          displayTitle = '$innerText $titleAttr';
        } else if (innerText.isNotEmpty) {
          displayTitle = innerText;
        } else if (titleAttr.isNotEmpty) {
          displayTitle = titleAttr;
        } else {
          displayTitle = '第${chapters.length + 1}話';
        }

        final isNewestChapter =
            (isPrimaryGroup || ulIndex == 0) && i == reversedAnchors.length - 1;

        chapters.add(
          Chapter(
            id: chapterId,
            title: '$prefix$displayTitle',
            url: '$normalizedBase/m$chapterId/',
            index: chapters.length,
            group: isPrimaryGroup ? null : groupLabel,
            publishedAt: isNewestChapter ? detailLatestDate : null,
          ),
        );
      }
    }

    return chapters;
  }

  /// Extracts ordered image URLs from an unpacked Manhuaren chapter script
  /// containing `var newImgs = ['https://...', ...];`.
  static List<String> parseImageUrlsFromUnpackedScript(String unpackedScript) {
    final arrayMatch =
        RegExp(r'newImgs\s*=\s*\[([\s\S]*?)\]').firstMatch(unpackedScript);
    if (arrayMatch == null) return const [];

    final arrayBody = arrayMatch.group(1)!;
    final urls = <String>[];
    for (final match in RegExp(r'''['"]([^'"]+)['"]''').allMatches(arrayBody)) {
      final raw = match.group(1)?.trim() ?? '';
      if (raw.isEmpty) continue;
      if (raw.startsWith('http://') ||
          raw.startsWith('https://') ||
          raw.startsWith('//')) {
        urls.add(normalizeImageUrl(raw));
      }
    }
    return urls;
  }

  // ---------------------------------------------------------------------------
  // MangaSource interface implementation
  // ---------------------------------------------------------------------------

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final params = buildBrowseParams(filter: filter, page: page);
    final raw = await _postForm(
      '$_baseUrl/dm5.ashx',
      data: params,
      referer: '$_baseUrl/manhua-list/',
    );
    return parseBrowseJson(raw, baseUrl: _baseUrl);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(page: page);
    }

    // Primary: structured JSON search endpoint (`pagerdata.ashx`, t=7).
    try {
      final raw = await _postForm(
        '$_baseUrl/pagerdata.ashx',
        data: {
          't': '7',
          'pageindex': page < 1 ? 1 : page,
          'f': '0',
          'title': trimmed,
        },
        referer: '$_baseUrl/search?title=${Uri.encodeQueryComponent(trimmed)}',
      );
      final parsed = parseSearchJson(raw, baseUrl: _baseUrl);
      if (parsed.isNotEmpty || page > 1) {
        return parsed;
      }
    } catch (_) {
      // Fall through to HTML search page below.
    }

    // Fallback: HTML search page (`/search?title=...&page=...`).
    final encoded = Uri.encodeQueryComponent(trimmed);
    final html = await _getHtml('$_baseUrl/search?title=$encoded&page=$page');
    return _parseSearchHtml(html);
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final slug = extractSlug(url);
    if (slug.isEmpty) {
      throw FormatException('無效的漫畫人作品網址：$url');
    }

    final detailUrl = '$_baseUrl/$slug/';
    final html = await _getHtml(detailUrl);

    final title = _decodeHtmlEntities(
      RegExp(r'''class=["']detail-main-info-title["'][^>]*>([^<]+)</p>''')
              .firstMatch(html)
              ?.group(1)
              ?.trim() ??
          slug,
    );

    final coverRaw = RegExp(
          r'''class=["']detail-main-cover["'][^>]*>[\s\S]*?<img[^>]*src=["']([^"']+)["']''',
        ).firstMatch(html)?.group(1) ??
        RegExp(
          r'''<img[^>]*class=["']detail-main-bg["'][^>]*src=["']([^"']+)["']''',
        ).firstMatch(html)?.group(1) ??
        '';

    final authorBlock = RegExp(
          r'''class=["']detail-main-info-author["'][^>]*>([\s\S]*?)</p>''',
        ).firstMatch(html)?.group(1) ??
        '';
    final authors = RegExp(r'<a[^>]*>([^<]+)</a>')
        .allMatches(authorBlock)
        .map((m) => _decodeHtmlEntities(m.group(1)!.trim()))
        .where((s) => s.isNotEmpty)
        .toList();

    final tagBlock = RegExp(
          r'''class=["']detail-main-info-class["'][^>]*>([\s\S]*?)</p>''',
        ).firstMatch(html)?.group(1) ??
        '';
    final tags = RegExp(r'<a[^>]*>([^<]+)</a>')
        .allMatches(tagBlock)
        .map((m) => _decodeHtmlEntities(m.group(1)!.trim()))
        .where((s) => s.isNotEmpty)
        .toList();

    final descRaw = RegExp(
          r'''<p[^>]*class=["']detail-desc["'][^>]*>([\s\S]*?)</p>''',
        ).firstMatch(html)?.group(1) ??
        '';
    final description = _stripHtml(descRaw);

    final statusRaw = RegExp(
          r'''class=["']detail-list-title-1["'][^>]*>([^<]+)<''',
        ).firstMatch(html)?.group(1)?.trim() ??
        '';
    final isFinished = statusRaw.contains('完');

    final latestChapter = _decodeHtmlEntities(
      RegExp(r'''class=["']detail-list-title-2["'][^>]*>([^<]+)<''')
              .firstMatch(html)
              ?.group(1)
              ?.trim() ??
          '',
    );

    final detailDate = ChapterClassifier.normalizeDate(
      RegExp(r'''class=["']detail-list-title-3["'][^>]*>([^<]+)<''')
              .firstMatch(html)
              ?.group(1) ??
          RegExp(r'20\d{2}[-/]\d{1,2}[-/]\d{1,2}').firstMatch(html)?.group(0),
    );

    return Manga(
      id: slug,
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
    final slug = extractSlug(url);
    if (slug.isEmpty) {
      throw FormatException('無效的漫畫人作品網址：$url');
    }

    final detailUrl = '$_baseUrl/$slug/';
    final html = await _getHtml(detailUrl);
    return parseChaptersFromHtml(html: html, baseUrl: _baseUrl);
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final targetUrl = chapterUrl.startsWith('http')
        ? chapterUrl
        : '$_baseUrl/${chapterUrl.replaceFirst(RegExp(r'^/+'), '')}';
    final html = await _getHtml(targetUrl, referer: '$_baseUrl/');

    final packedScripts = LzStringHelper.extractAllPackedScripts(html);
    for (final unpacked in packedScripts) {
      final urls = parseImageUrlsFromUnpackedScript(unpacked);
      if (urls.isNotEmpty) {
        return List<MangaPage>.generate(
          urls.length,
          (i) => MangaPage(
            index: i,
            imageUrl: urls[i],
            headers: imageHeaders,
          ),
        );
      }
    }

    // Fallback: direct `newImgs` literal if ever served unpacked.
    final directUrls = parseImageUrlsFromUnpackedScript(html);
    if (directUrls.isNotEmpty) {
      return List<MangaPage>.generate(
        directUrls.length,
        (i) => MangaPage(
          index: i,
          imageUrl: directUrls[i],
          headers: imageHeaders,
        ),
      );
    }

    if (html.contains('第三方搜索引擎') || html.contains('全网搜索')) {
      throw StateError(
        '漫畫人此部作品受版權限制，未提供本站圖源（建議切換至拷貝漫畫或漫畫櫃閱讀）',
      );
    }

    throw StateError('無法從漫畫人章節頁面解析圖片清單（可能需要登入或章節受限）');
  }

  // ---------------------------------------------------------------------------
  // Internal helpers
  // ---------------------------------------------------------------------------

  List<Manga> _parseSearchHtml(String html) {
    final listMatch = RegExp(
      r'''class=["']book-list["'][^>]*>([\s\S]*?)</ul>''',
    ).firstMatch(html);
    if (listMatch == null) return const [];

    final results = <Manga>[];
    for (final li in RegExp(r'<li[^>]*>([\s\S]*?)</li>')
        .allMatches(listMatch.group(1)!)) {
      final block = li.group(1)!;
      final linkMatch = RegExp(
        r'''<a[^>]*href=["'](/[^"']+)["'][^>]*title=["']([^"']+)["']''',
      ).firstMatch(block);
      if (linkMatch == null) continue;

      final slug = extractSlug(linkMatch.group(1)!);
      if (slug.isEmpty) continue;
      final title = _decodeHtmlEntities(linkMatch.group(2)!.trim());

      final coverRaw = RegExp(r'''<img[^>]*src=["']([^"']+)["']''')
              .firstMatch(block)
              ?.group(1) ??
          '';
      final descRaw = RegExp(
            r'''class=["']book-list-info-desc["'][^>]*>([\s\S]*?)</p>''',
          ).firstMatch(block)?.group(1) ??
          '';
      final tags = RegExp(
            r'''class=["']book-list-info-bottom-item["'][^>]*>([^<]+)<''',
          )
          .allMatches(block)
          .map((m) => _decodeHtmlEntities(m.group(1)!.trim()))
          .where((s) => s.isNotEmpty)
          .toList();
      final statusRaw = RegExp(
            r'''class=["']book-list-info-bottom-right-font[^"']*["'][^>]*>([^<]+)<''',
          ).firstMatch(block)?.group(1)?.trim() ??
          '';
      final htmlDate = ChapterClassifier.normalizeDate(
        RegExp(r'''(\d{4}-\d{1,2}-\d{1,2})''').firstMatch(block)?.group(1),
      );

      results.add(
        Manga(
          id: slug,
          sourceId: id,
          title: title,
          url: '$_baseUrl/$slug/',
          coverUrl: normalizeImageUrl(coverRaw),
          description: _stripHtml(descRaw),
          status: statusRaw.contains('完') ? '已完結' : '連載中',
          tags: tags,
          lastUpdatedAt: htmlDate,
        ),
      );
    }
    return results;
  }

  Future<String> _getHtml(String url, {String? referer}) async {
    final response = await _dio.get<String>(
      url,
      options: Options(
        headers: _pageHeaders(referer: referer),
        responseType: ResponseType.plain,
      ),
    );
    if (response.statusCode != 200) {
      throw StateError('漫畫人伺服器回應異常（HTTP ${response.statusCode}）');
    }
    return response.data ?? '';
  }

  Future<String> _postForm(
    String url, {
    required Map<String, dynamic> data,
    String? referer,
  }) async {
    final response = await _dio.post<String>(
      url,
      data: data,
      options: Options(
        headers: _ajaxHeaders(referer: referer),
        contentType: Headers.formUrlEncodedContentType,
        responseType: ResponseType.plain,
      ),
    );
    if (response.statusCode != 200) {
      throw StateError('漫畫人伺服器回應異常（HTTP ${response.statusCode}）');
    }
    return response.data ?? '';
  }

  static List<String> _extractStringList(dynamic value) {
    if (value is! List) return const [];
    return value
        .map((e) => _decodeHtmlEntities(e.toString().trim()))
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static String _fallbackGroupLabel(String ulId) {
    switch (ulId) {
      case 'detail-list-select-1':
        return '連載';
      case 'detail-list-select-2':
        return '單行本';
      case 'detail-list-select-3':
        return '番外';
      default:
        return '';
    }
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
    if (trimmed.isEmpty) return AppConstants.defaultManhuarenBaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }
}
