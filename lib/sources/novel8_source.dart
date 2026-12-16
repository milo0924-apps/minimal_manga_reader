import 'package:dio/dio.dart';

import '../core/chapters/chapter_classifier.dart';
import '../core/constants/app_constants.dart';
import '../core/network/web_proxy.dart';
import '../core/text/chinese_converter.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/novel_content.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Public HTML Light Novel adapter for 8novel (`https://www.8novel.com`).
///
/// Features:
/// - Accessible directly over HTTPS without Cloudflare Turnstile / CAPTCHA gates.
/// - Supports rankings (total / monthly / weekly), latest updates, new releases,
///   completed books, 10 category lists, keyword search, volume-grouped chapter
///   lists, full text extraction, and light novel color/b&w illustrations via
///   `https://img9.8novel.com`.
class Novel8Source extends MangaSource {
  Novel8Source({
    String baseUrl = AppConstants.defaultNovel8BaseUrl,
    Dio? dio,
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _isInjectedDio = dio != null {
    _dio = dio ??
        WebProxy.createDio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 12),
            receiveTimeout: const Duration(seconds: 18),
            sendTimeout: const Duration(seconds: 12),
            followRedirects: true,
            validateStatus: (status) => status != null && status < 600,
          ),
        );
  }

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';
  static const String _defaultImageHost = 'https://img9.8novel.com';

  late final Dio _dio;
  final bool _isInjectedDio;
  String _baseUrl;

  @override
  String get id => '8novel';

  @override
  String get name => '無限輕小說 (8novel)';

  @override
  bool get isNovelSource => true;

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
        'Accept': 'image/jpeg,image/png,image/webp,image/*,*/*;q=0.8',
      };

  Map<String, String> _pageHeaders({String? referer}) => {
        'User-Agent': _desktopUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-TW,zh;q=0.9,en;q=0.7',
        'Referer': referer ?? '$_baseUrl/',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'rank', label: '總排行'),
          SourceFilterOption(key: 'update', label: '最新更新'),
          SourceFilterOption(key: 'rank_month', label: '月排行'),
          SourceFilterOption(key: 'rank_week', label: '周排行'),
          SourceFilterOption(key: 'newrelease', label: '新書入庫'),
          SourceFilterOption(key: 'finish', label: '全本小說'),
        ],
        genreOptions: [
          SourceFilterOption(key: '', label: '全部'),
          SourceFilterOption(key: '1', label: '日輕小說'),
          SourceFilterOption(key: '2', label: '玄幻奇幻'),
          SourceFilterOption(key: '3', label: '武俠仙俠'),
          SourceFilterOption(key: '4', label: '穿越古代'),
          SourceFilterOption(key: '7', label: '都市現代'),
          SourceFilterOption(key: '5', label: '游戲競技'),
          SourceFilterOption(key: '6', label: '科幻懸疑'),
          SourceFilterOption(key: '8', label: '歷史紀實'),
          SourceFilterOption(key: '9', label: '動漫綜影'),
          SourceFilterOption(key: '10', label: '其他類型'),
        ],
      );

  // ---------------------------------------------------------------------------
  // Static testable helpers
  // ---------------------------------------------------------------------------

  static String extractBookId(String urlOrId) {
    final trimmed = urlOrId.trim();
    final match =
        RegExp(r'/(?:novelbooks|read)/(\d+)').firstMatch(trimmed);
    if (match != null) return match.group(1)!;
    return trimmed.replaceAll(RegExp(r'[^0-9]'), '');
  }

  static String extractEpisodeId(String chapterUrl) {
    final qMatch = RegExp(r'\?(\d+)').firstMatch(chapterUrl);
    if (qMatch != null) return qMatch.group(1)!;
    final tail = RegExp(r'(\d+)$').firstMatch(chapterUrl.trim());
    return tail?.group(1) ?? '';
  }

  static String buildBrowseUrl({
    required String baseUrl,
    required SourceBrowseFilter filter,
    int page = 1,
  }) {
    final base = _normalizeBaseUrl(baseUrl);
    final safePage = page < 1 ? 1 : page;
    if (filter.genreKey.isNotEmpty) {
      return '$base/booklists/list/${filter.genreKey}_all_all/$safePage.html';
    }
    switch (filter.sortKey) {
      case 'update':
        return '$base/booklists/update/$safePage.html';
      case 'rank_month':
        return '$base/booklists/rank/month-$safePage.html';
      case 'rank_week':
        return '$base/booklists/rank/week-$safePage.html';
      case 'newrelease':
        return '$base/booklists/newrelease/$safePage.html';
      case 'finish':
        return '$base/booklists/finish/$safePage.html';
      case 'rank':
      default:
        return '$base/booklists/rank/$safePage.html';
    }
  }

  /// Strips the top navigation / search modal hot-search box so only actual
  /// catalog or search result cards are scanned.
  static String _sliceMainContent(String html) {
    final modalEnd = html.indexOf('<!-- Search Modal -->');
    if (modalEnd >= 0) {
      return html.substring(modalEnd);
    }
    final formIdx = html.indexOf('id="Form1"');
    if (formIdx >= 0) {
      return html.substring(formIdx);
    }
    final mainIdx = html.indexOf('<main');
    if (mainIdx >= 0) {
      return html.substring(mainIdx);
    }
    return html;
  }

  static List<Manga> parseCardListHtml({
    required String html,
    required String baseUrl,
    String sourceId = '8novel',
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final body = _sliceMainContent(html);
    final results = <Manga>[];
    final seenIds = <String>{};

    // Layout 1: horizontal card (`border_gray ...`).
    final horizontalBlocks = RegExp(
      r'''<div[^>]*class=["'][^"']*border_gray[^"']*["'][^>]*>([\s\S]*?)</div>\s*(?:<span class=["']rank_num|<\/div>\s*<div[^>]*class=["']col-)''',
    ).allMatches(body).toList();

    if (horizontalBlocks.isNotEmpty) {
      for (final m in horizontalBlocks) {
        final manga = _parseHorizontalCard(
          block: m.group(1)!,
          baseUrl: normalizedBase,
          sourceId: sourceId,
        );
        if (manga != null && seenIds.add(manga.id)) {
          results.add(manga);
        }
      }
      if (results.isNotEmpty) return results;
    }

    // Layout 2: grid card (`<div class="picsize">...`) used in search and
    // category landing pages.
    final gridBlocks = RegExp(
      r'''<div[^>]*class=["'][^"']*picsize[^"']*["'][^>]*>([\s\S]*?)</a>\s*</div>\s*<div[^>]*class=["']row["'][^>]*>([\s\S]*?)</div>\s*</div>''',
    ).allMatches(body).toList();

    for (final m in gridBlocks) {
      final manga = _parseGridCard(
        block: '${m.group(1)}\n${m.group(2)}',
        baseUrl: normalizedBase,
        sourceId: sourceId,
      );
      if (manga != null && seenIds.add(manga.id)) {
        results.add(manga);
      }
    }
    if (results.isNotEmpty) return results;

    // Fallback: scan individual `/novelbooks/<id>` anchors paired with `<img>`.
    final fallbackBlocks = RegExp(
      r'''<a[^>]*href=["']/novelbooks/(\d+)/?["'][^>]*>\s*<img[^>]*src=["']([^"']+)["'][^>]*>([\s\S]{0,600}?)</a>''',
    ).allMatches(body);
    for (final m in fallbackBlocks) {
      final bookId = m.group(1)!;
      if (!seenIds.add(bookId)) continue;
      final cover = _normalizeImageUrl(m.group(2)!, normalizedBase);
      final titleAttr = RegExp(r'''title=["']([^"']+)["']''')
              .firstMatch(m.group(0)!)
              ?.group(1) ??
          '';
      final title = _decodeHtmlEntities(titleAttr).trim();
      if (title.isEmpty) continue;
      results.add(
        Manga(
          id: bookId,
          sourceId: sourceId,
          title: title,
          url: '$normalizedBase/novelbooks/$bookId',
          coverUrl: cover,
          isNovel: true,
        ),
      );
    }

    return results;
  }

  static Manga? _parseHorizontalCard({
    required String block,
    required String baseUrl,
    required String sourceId,
  }) {
    final idMatch =
        RegExp(r'''href=["']/novelbooks/(\d+)/?["']''').firstMatch(block);
    if (idMatch == null) return null;
    final bookId = idMatch.group(1)!;

    final coverRaw = RegExp(r'''<img[^>]*src=["']([^"']+)["']''')
            .firstMatch(block)
            ?.group(1) ??
        '';
    final title = _stripHtml(
      RegExp(r'''<li[^>]*class=["'][^"']*nowraphide[^"']*["'][^>]*>([\s\S]*?)</li>''')
              .firstMatch(block)
              ?.group(1) ??
          '',
    );
    if (title.isEmpty) return null;

    final tagOrAuthor = _stripHtml(
      RegExp(r'''<li[^>]*class=["'][^"']*cat-smbtn[^"']*["'][^>]*>([\s\S]*?)</li>''')
              .firstMatch(block)
              ?.group(1) ??
          '',
    );
    final epsBadge = _stripHtml(
      RegExp(r'''<small[^>]*class=["'][^"']*more-right-eps[^"']*["'][^>]*>([\s\S]*?)</small>''')
              .firstMatch(block)
              ?.group(1) ??
          '',
    );
    final isCompleted =
        block.contains('more-right-end') || block.contains('完結');
    final dateText = _stripHtml(
      RegExp(r'''<li[^>]*class=["'][^"']*text-gray[^"']*["'][^>]*>([\s\S]*?)</li>''')
              .firstMatch(block)
              ?.group(1) ??
          '',
    );
    final descText = _stripHtml(
      RegExp(r'''<div[^>]*class=["'][^"']*(?:rank_detail|row_detail)[^"']*["'][^>]*>([\s\S]*?)</div>''')
              .firstMatch(block)
              ?.group(1) ??
          '',
    );

    return Manga(
      id: bookId,
      sourceId: sourceId,
      title: title,
      url: '$baseUrl/novelbooks/$bookId',
      coverUrl: _normalizeImageUrl(coverRaw, baseUrl),
      author: tagOrAuthor.isNotEmpty && !tagOrAuthor.endsWith('小說')
          ? tagOrAuthor
          : '未知作者',
      description: descText,
      status: isCompleted ? '已完結' : '連載中',
      tags: tagOrAuthor.isNotEmpty ? [tagOrAuthor] : const [],
      latestChapterTitle: epsBadge.isNotEmpty ? epsBadge : null,
      lastUpdatedAt: ChapterClassifier.normalizeDate(dateText),
      isNovel: true,
    );
  }

  static Manga? _parseGridCard({
    required String block,
    required String baseUrl,
    required String sourceId,
  }) {
    final idMatch =
        RegExp(r'''href=["']/novelbooks/(\d+)/?["']''').firstMatch(block);
    if (idMatch == null) return null;
    final bookId = idMatch.group(1)!;

    final coverRaw = RegExp(r'''<img[^>]*src=["']([^"']+)["']''')
            .firstMatch(block)
            ?.group(1) ??
        '';
    final title = _stripHtml(
      RegExp(r'''<h[16][^>]*>([\s\S]*?)</h[16]>''')
              .firstMatch(block)
              ?.group(1) ??
          RegExp(r'''title=["']([^"']+)["']''')
              .firstMatch(block)
              ?.group(1) ??
          '',
    );
    if (title.isEmpty) return null;

    final eps = _stripHtml(
      RegExp(r'''<eps>([\s\S]*?)</eps>''').firstMatch(block)?.group(1) ?? '',
    );
    final isCompleted =
        block.contains('eps-end-btn') || eps.contains('完');

    return Manga(
      id: bookId,
      sourceId: sourceId,
      title: title,
      url: '$baseUrl/novelbooks/$bookId',
      coverUrl: _normalizeImageUrl(coverRaw, baseUrl),
      status: isCompleted ? '已完結' : '連載中',
      latestChapterTitle: eps.isNotEmpty ? eps : null,
      isNovel: true,
    );
  }

  static List<Chapter> parseChapterListHtml({
    required String html,
    required String baseUrl,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final chapters = <Chapter>[];
    final seenUrls = <String>{};

    final folderPattern = RegExp(
      r'''<div[^>]*class=["'][^"']*folder[^"']*["'][^>]*>([\s\S]*?)</ul>\s*</div>\s*</div>''',
    );
    final folders = folderPattern.allMatches(html).toList();

    if (folders.isNotEmpty) {
      for (final folder in folders) {
        final fBlock = folder.group(1)!;
        final volRaw = _stripHtml(
          RegExp(r'''<h3[^>]*>([\s\S]*?)</h3>''')
                  .firstMatch(fBlock)
                  ?.group(1) ??
              '',
        );
        final volName = volRaw.split('/').first.trim();
        _collectChaptersFromHtml(
          html: fBlock,
          baseUrl: normalizedBase,
          volumeName: volName,
          chapters: chapters,
          seenUrls: seenUrls,
        );
      }
      if (chapters.isNotEmpty) return chapters;
    }

    _collectChaptersFromHtml(
      html: html,
      baseUrl: normalizedBase,
      volumeName: '',
      chapters: chapters,
      seenUrls: seenUrls,
    );
    return chapters;
  }

  static void _collectChaptersFromHtml({
    required String html,
    required String baseUrl,
    required String volumeName,
    required List<Chapter> chapters,
    required Set<String> seenUrls,
  }) {
    final linkPattern = RegExp(
      r'''<a[^>]*class=["'][^"']*episode_li[^"']*["'][^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)</a>''',
    );
    for (final m in linkPattern.allMatches(html)) {
      var href = m.group(1)!.trim();
      var title = _stripHtml(m.group(2)!);
      if (href.isEmpty || title.isEmpty) continue;
      if (href.startsWith('/')) {
        href = '$baseUrl$href';
      } else if (href.startsWith('//')) {
        href = 'https:$href';
      }
      if (!seenUrls.add(href)) continue;

      if (volumeName.isNotEmpty &&
          volumeName != '正文' &&
          !title.startsWith(volumeName)) {
        title = '$volumeName · $title';
      }

      final epId = extractEpisodeId(href);
      chapters.add(
        Chapter(
          id: epId.isNotEmpty ? epId : 'ch_${chapters.length}',
          title: title,
          url: href,
          index: chapters.length,
        ),
      );
    }
  }

  /// Evaluates 8novel's read-page inline JS loader expression to resolve the
  /// relative/absolute `.html` path for the chapter text or illustration block.
  static String? resolveReadAjaxPath({
    required String readPageHtml,
    required String chapterId,
    required String baseUrl,
  }) {
    final normalizedBase = _normalizeBaseUrl(baseUrl);
    final splitMatch =
        RegExp(r'''=\s*["']([^"']+)["']\s*\.split\(\s*['"],['"]\s*\)''')
            .firstMatch(readPageHtml);
    if (splitMatch == null) return null;

    final listItems = splitMatch.group(1)!.split(',');
    if (listItems.isEmpty) return null;
    final tokenPool = listItems.last;
    if (tokenPool.isEmpty) return null;

    // Collect chapter-ID -> title mapping if available.
    // Parse all scalar integer `var name=123;` bindings across scripts.
    final intVars = <String, int>{};
    for (final vm
        in RegExp(r'''\bvar\s+([A-Za-z0-9_]+)\s*=\s*(\d+)\s*;''')
            .allMatches(readPageHtml)) {
      final val = int.tryParse(vm.group(2)!);
      if (val != null) {
        intVars[vm.group(1)!] = val;
      }
    }

    // Extract optional `td` domain override if present (`var td="..."`).
    final tdVal = RegExp(r'''\bvar\s+td\s*=\s*["']([^"']*)["']''')
            .firstMatch(readPageHtml)
            ?.group(1) ??
        '';

    final getMatch = RegExp(
      r'''\$\.get\(\s*unescape\(([\s\S]*?)\)\s*,\s*function\(''',
    ).firstMatch(readPageHtml);
    if (getMatch == null) return null;

    var expr = getMatch.group(1)!.trim();
    // Strip leading `(typeof(td)!='undefined'?td:'')+` guard.
    expr = expr.replaceFirst(
      RegExp(r'''^\(\s*typeof\(\s*td\s*\)[\s\S]*?\)\s*\+\s*'''),
      '',
    );

    final epNum = int.tryParse(chapterId);
    final tokens = _splitPlusTokens(expr);
    final rawUrl = StringBuffer();

    for (final tok in tokens) {
      if ((tok.startsWith("'") && tok.endsWith("'")) ||
          (tok.startsWith('"') && tok.endsWith('"'))) {
        rawUrl.write(tok.substring(1, tok.length - 1));
      } else if (tok.contains('.substr(')) {
        final substrMatch = RegExp(
          r'''\.substr\(\s*([A-Za-z0-9_]+)\s*\*\s*([A-Za-z0-9_]+)\s*%\s*([A-Za-z0-9_]+)\s*,\s*([A-Za-z0-9_]+)\s*\)''',
        ).firstMatch(tok);
        if (substrMatch == null) return null;
        int? resolveVar(String name) =>
            int.tryParse(name) ?? intVars[name] ?? epNum;

        final a = resolveVar(substrMatch.group(1)!);
        final b = resolveVar(substrMatch.group(2)!);
        final mod = resolveVar(substrMatch.group(3)!);
        final len = resolveVar(substrMatch.group(4)!);
        if (a == null || b == null || mod == null || len == null || mod == 0) {
          return null;
        }
        final offset = (a * b) % mod;
        if (offset < 0 || offset + len > tokenPool.length) return null;
        rawUrl.write(tokenPool.substring(offset, offset + len));
      } else if (RegExp(r'^[A-Za-z0-9_]+$').hasMatch(tok)) {
        final v = intVars[tok];
        rawUrl.write(v != null ? v.toString() : chapterId);
      }
    }

    final decodedPath = _decodeJsUnescape(rawUrl.toString()).trim();
    if (decodedPath.isEmpty) return null;

    if (tdVal.isNotEmpty && decodedPath.startsWith('/')) {
      final cleanTd = tdVal.endsWith('/')
          ? tdVal.substring(0, tdVal.length - 1)
          : tdVal;
      return '$cleanTd$decodedPath';
    }
    if (decodedPath.startsWith('http://') ||
        decodedPath.startsWith('https://')) {
      return decodedPath;
    }
    if (decodedPath.startsWith('//')) {
      return 'https:$decodedPath';
    }
    if (decodedPath.startsWith('/')) {
      return '$normalizedBase$decodedPath';
    }
    return '$normalizedBase/$decodedPath';
  }

  static String extractChapterTitleFromReadPage(
    String readPageHtml,
    String chapterId,
  ) {
    final matches =
        RegExp(r'''=\s*["']([^"']+)["']\s*\.split\(\s*['"],['"]\s*\)''')
            .allMatches(readPageHtml)
            .toList();
    if (matches.length >= 2) {
      final ids = matches[0].group(1)!.split(',');
      final titles = matches[1].group(1)!.split(',');
      final idx = ids.indexOf(chapterId);
      if (idx >= 0 && idx < titles.length) {
        final candidate = _decodeHtmlEntities(titles[idx]).trim();
        if (candidate.isNotEmpty) return candidate;
      }
    }
    final epMeta = RegExp(
      r'''<meta[^>]*name=["']ep["'][^>]*content=["']([^"']+)["']''',
    ).firstMatch(readPageHtml)?.group(1);
    return epMeta != null && epMeta.trim().isNotEmpty ? epMeta.trim() : '正文';
  }

  static NovelChapterContent parseChapterPayloadHtml({
    required String payloadHtml,
    required String chapterTitle,
    required Map<String, String> imageHeaders,
    String imageHost = _defaultImageHost,
  }) {
    if (payloadHtml.contains('<title>404.') || payloadHtml.trim().isEmpty) {
      return NovelChapterContent(
        title: chapterTitle,
        sections: const [],
        imageHeaders: imageHeaders,
      );
    }

    final sections = <NovelSection>[];
    final seenImgs = <String>{};

    // Illustrations are placed in `<div class="content-pics"><ul><li><img src="/pics/...">`
    // and rewritten on the web page by `/js/read.js` to `https://img9.8novel.com` + src.
    for (final imgMatch in RegExp(r'<img[^>]+>').allMatches(payloadHtml)) {
      final tag = imgMatch.group(0)!;
      final rawSrc = RegExp(r'''src=["']([^"']+)["']''')
              .firstMatch(tag)
              ?.group(1) ??
          '';
      final imgUrl = _normalizeImageUrl(rawSrc, imageHost);
      if (imgUrl.isNotEmpty && seenImgs.add(imgUrl)) {
        sections.add(
          NovelSection(
            title: '插圖 ${seenImgs.length}',
            imageUrl: imgUrl,
          ),
        );
      }
    }

    final cleanedText = _cleanChapterText(
      payloadHtml.replaceAll(
        RegExp(r'''<div[^>]*class=["']content-pics["'][^>]*>[\s\S]*?</div>'''),
        '',
      ),
    );
    if (cleanedText.isNotEmpty) {
      sections.insert(
        0,
        NovelSection(
          title: chapterTitle.isNotEmpty ? chapterTitle : '正文',
          text: cleanedText,
        ),
      );
    }

    return NovelChapterContent(
      title: chapterTitle.isNotEmpty ? chapterTitle : '正文',
      sections: sections,
      imageHeaders: imageHeaders,
    );
  }

  // ---------------------------------------------------------------------------
  // MangaSource interface implementation
  // ---------------------------------------------------------------------------

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    final url = buildBrowseUrl(baseUrl: _baseUrl, filter: filter, page: page);
    final html = await _getHtml(url);
    return parseCardListHtml(html: html, baseUrl: _baseUrl, sourceId: id);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return browseManga(page: page);
    }
    // 8novel `/search/?key=` renders all matched results on a single page.
    if (page > 1) return const [];

    for (final variant in ChineseConverter.buildSearchVariants(trimmed)) {
      final encoded = Uri.encodeQueryComponent(variant);
      final html = await _getHtml('$_baseUrl/search/?key=$encoded');
      final list =
          parseCardListHtml(html: html, baseUrl: _baseUrl, sourceId: id);
      if (list.isNotEmpty) return list;
    }
    return const [];
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final bookId = extractBookId(url);
    final detailUrl = '$_baseUrl/novelbooks/$bookId';
    final html = await _getHtml(detailUrl);

    final title = _decodeHtmlEntities(
      _extractMeta(html, 'name') ??
          _extractOgMeta(html, 'og:title') ??
          '輕小說 #$bookId',
    ).trim();
    final coverRaw =
        _extractMeta(html, 'pic') ?? _extractOgMeta(html, 'og:image') ?? '';
    final author = _decodeHtmlEntities(
      _extractMeta(html, 'author') ??
          _extractOgMeta(html, 'og:novel:author') ??
          '',
    ).trim();
    final desc = _decodeHtmlEntities(
      _extractOgMeta(html, 'og:description') ?? '',
    ).trim();
    final category = _decodeHtmlEntities(
      _extractMeta(html, 'cat') ??
          _extractOgMeta(html, 'og:novel:category') ??
          '',
    ).trim();
    final countBadge = _decodeHtmlEntities(
      _extractMeta(html, 'count') ?? '',
    ).trim();
    final updateRaw = _extractMeta(html, 'update') ??
        _extractOgMeta(html, 'og:novel:update_time');
    final lastChapter = _decodeHtmlEntities(
      _extractMeta(html, 'lastchapter') ??
          _extractOgMeta(html, 'og:novel:latest_chapter_name') ??
          '',
    ).trim();

    return Manga(
      id: bookId,
      sourceId: id,
      title: title.isNotEmpty ? title : '輕小說 #$bookId',
      url: detailUrl,
      coverUrl: _normalizeImageUrl(coverRaw, _baseUrl),
      author: author.isNotEmpty ? author : '未知作者',
      description: desc,
      status: html.contains('eps-end-btn') || html.contains('已完結')
          ? '已完結'
          : '連載中',
      tags: category.isNotEmpty ? [category] : const [],
      latestChapterTitle: lastChapter.isNotEmpty
          ? lastChapter
          : (countBadge.isNotEmpty ? countBadge : null),
      lastUpdatedAt: ChapterClassifier.normalizeDate(updateRaw),
      isNovel: true,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final bookId = extractBookId(url);
    final detailUrl = '$_baseUrl/novelbooks/$bookId';
    final html = await _getHtml(detailUrl);
    return parseChapterListHtml(html: html, baseUrl: _baseUrl);
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async => const [];

  @override
  Future<NovelChapterContent> getNovelContent(String chapterUrl) async {
    final resolvedChapterUrl = chapterUrl.startsWith('http')
        ? chapterUrl
        : '$_baseUrl${chapterUrl.startsWith('/') ? '' : '/'}$chapterUrl';
    final epId = extractEpisodeId(resolvedChapterUrl);
    final readHtml = await _getHtml(resolvedChapterUrl, referer: '$_baseUrl/');
    final chapterTitle = extractChapterTitleFromReadPage(readHtml, epId);

    final ajaxUrl = resolveReadAjaxPath(
      readPageHtml: readHtml,
      chapterId: epId,
      baseUrl: _baseUrl,
    );
    if (ajaxUrl == null) {
      throw Exception('無法解析 8novel 章節內容位址');
    }

    final payloadHtml =
        await _getHtml(ajaxUrl, referer: resolvedChapterUrl);
    return parseChapterPayloadHtml(
      payloadHtml: payloadHtml,
      chapterTitle: chapterTitle,
      imageHeaders: imageHeaders,
    );
  }

  // ---------------------------------------------------------------------------
  // Internal HTTP / text helpers
  // ---------------------------------------------------------------------------

  Future<String> _getHtml(String url, {String? referer}) async {
    final response = await _dio.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: _pageHeaders(referer: referer),
      ),
    );
    final code = response.statusCode ?? 0;
    if (code >= 400) {
      throw Exception('HTTP $code ($url)');
    }
    return response.data ?? '';
  }

  static List<String> _splitPlusTokens(String expr) {
    final tokens = <String>[];
    final buf = StringBuffer();
    var quote = '';
    var parenDepth = 0;

    for (var i = 0; i < expr.length; i++) {
      final ch = expr[i];
      if (quote.isNotEmpty) {
        buf.write(ch);
        if (ch == quote && (i == 0 || expr[i - 1] != r'\')) {
          quote = '';
        }
        continue;
      }
      if (ch == "'" || ch == '"') {
        quote = ch;
        buf.write(ch);
      } else if (ch == '(') {
        parenDepth++;
        buf.write(ch);
      } else if (ch == ')') {
        if (parenDepth > 0) parenDepth--;
        buf.write(ch);
      } else if (ch == '+' && parenDepth == 0) {
        final t = buf.toString().trim();
        if (t.isNotEmpty) tokens.add(t);
        buf.clear();
      } else {
        buf.write(ch);
      }
    }
    final last = buf.toString().trim();
    if (last.isNotEmpty) tokens.add(last);
    return tokens;
  }

  static String _decodeJsUnescape(String input) {
    return input.replaceAllMapped(
      RegExp(r'%([0-9a-fA-F]{2})'),
      (m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
    );
  }

  static String? _extractMeta(String html, String name) {
    return RegExp(
      '''<meta[^>]*name=["']${RegExp.escape(name)}["'][^>]*content=["']([^"']*)["']''',
      caseSensitive: false,
    ).firstMatch(html)?.group(1);
  }

  static String? _extractOgMeta(String html, String property) {
    return RegExp(
      '''<meta[^>]*property=["']${RegExp.escape(property)}["'][^>]*content=["']([^"']*)["']''',
      caseSensitive: false,
    ).firstMatch(html)?.group(1);
  }

  static String _normalizeBaseUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return AppConstants.defaultNovel8BaseUrl;
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  static String _normalizeImageUrl(String raw, String baseUrl) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    if (trimmed.startsWith('/')) return '$baseUrl$trimmed';
    return '$baseUrl/$trimmed';
  }

  static String _cleanChapterText(String raw) {
    final withoutComments = raw
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '')
        .replaceAll(RegExp(r'<script[^>]*>[\s\S]*?</script>'), '')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    final decoded = _decodeHtmlEntities(withoutComments);
    return decoded
        .replaceAll('\r', '')
        .split('\n')
        .map((line) => line.replaceFirst(RegExp(r'^[\s\u3000]+'), '').trimRight())
        .where((line) => line.isNotEmpty)
        .join('\n\n');
  }

  static String _stripHtml(String raw) {
    final text = raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(?:p|div|li|h\d)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    return _decodeHtmlEntities(text)
        .replaceAll(RegExp(r'[ \t\r]+'), ' ')
        .replaceAll(RegExp(r'\n+'), '\n')
        .trim();
  }

  static String _decodeHtmlEntities(String input) {
    return input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
          final code = int.tryParse(m.group(1)!);
          return code != null ? String.fromCharCode(code) : m.group(0)!;
        })
        .replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
          final code = int.tryParse(m.group(1)!, radix: 16);
          return code != null ? String.fromCharCode(code) : m.group(0)!;
        });
  }

  @override
  void close() {
    if (!_isInjectedDio) {
      _dio.close();
    }
  }
}
