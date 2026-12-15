import 'dart:convert';

import '../../models/manga_page.dart';
import '../../models/novel_content.dart';

class WebExtractionResult {
  const WebExtractionResult({
    required this.title,
    required this.pageUrl,
    required this.pages,
  });

  final String title;
  final String pageUrl;
  final List<MangaPage> pages;
}

class WebNovelExtractionResult {
  const WebNovelExtractionResult({
    required this.title,
    required this.pageUrl,
    required this.content,
  });

  final String title;
  final String pageUrl;
  final NovelChapterContent content;
}

/// Pure DOM query scripts and result parser for the visible [WebBrowserScreen].
/// Triggered ONLY when the user explicitly taps "提取本頁圖片閱讀" or toggles the
/// optional CSS ad-banner filter.
class WebImageExtractor {
  WebImageExtractor._();

  static const int minImageWidthPx = 200;
  static const int minImageHeightPx = 150;

  static final RegExp _ignoredUrlPattern = RegExp(
    r'(\.svg(\?|$)|\.ico(\?|$)|/ads?/|adservice|doubleclick|googlesyndication|'
    r'trafficjunky|exoclick|banner|avatar|logo|favicon|emoji|loading\.gif|'
    r'placeholder|qrcode|btn_|icon_)',
    caseSensitive: false,
  );

  /// JavaScript executed ONLY on user tap to read already-rendered `<img>` / `<amp-img>`
  /// elements from the currently visible webpage.
  static const String extractImagesJs = r'''
(function() {
  var nodes = document.querySelectorAll('img, amp-img');
  var list = [];
  for (var i = 0; i < nodes.length; i++) {
    var el = nodes[i];
    var raw =
      el.getAttribute('data-src') ||
      el.getAttribute('data-original') ||
      el.getAttribute('data-lazy-src') ||
      el.currentSrc ||
      el.getAttribute('src') ||
      '';
    raw = raw.trim();
    if (!raw || raw.indexOf('data:') === 0 || raw.indexOf('blob:') === 0) continue;
    var absUrl = raw;
    try {
      absUrl = new URL(raw, window.location.href).href;
    } catch (e) {}
    var rect = el.getBoundingClientRect ? el.getBoundingClientRect() : { width: 0, height: 0 };
    var w = Math.max(el.naturalWidth || 0, Math.round(rect.width || 0));
    var h = Math.max(el.naturalHeight || 0, Math.round(rect.height || 0));
    list.push({
      url: absUrl,
      width: w,
      height: h,
      alt: (el.getAttribute('alt') || '').trim()
    });
  }
  return JSON.stringify({
    title: document.title || '',
    url: window.location.href || '',
    userAgent: navigator.userAgent || '',
    cookie: document.cookie || '',
    images: list
  });
})();
''';

  /// Optional user-toggled cosmetic CSS filter to hide common floating ad banners.
  static const String applyAdFilterCssJs = r'''
(function() {
  var id = 'minimal_reader_ad_filter_css';
  if (document.getElementById(id)) return;
  var style = document.createElement('style');
  style.id = id;
  style.textContent =
    'iframe[src*="ads"], iframe[src*="doubleclick"], iframe[src*="googlesyndication"], ' +
    '[class*="ad-banner"], [class*="ad_banner"], [class*="ads-"], [class*="float-ad"], ' +
    '[class*="floating-ad"], [class*="fixed-ad"], [class*="popup-ad"], [id*="google_ads"], ' +
    '.adsbygoogle, .comicContainerAds { display: none !important; visibility: hidden !important; }';
  (document.head || document.documentElement).appendChild(style);
})();
''';

  static const String removeAdFilterCssJs = r'''
(function() {
  var el = document.getElementById('minimal_reader_ad_filter_css');
  if (el && el.parentNode) el.parentNode.removeChild(el);
})();
''';

  /// Parses the return value of `WebViewController.runJavaScriptReturningResult`.
  /// Handles both iOS raw JSON strings and Android double-encoded JSON strings.
  static WebExtractionResult parseExtractionResult(Object? rawResult) {
    final map = _decodeJsPayload(rawResult);
    final title = (map['title']?.toString().trim() ?? '').isNotEmpty
        ? map['title'].toString().trim()
        : '網頁閱讀模式';
    final pageUrl = map['url']?.toString().trim() ?? '';
    final userAgent = map['userAgent']?.toString().trim() ?? '';
    final cookie = map['cookie']?.toString().trim() ?? '';

    final headers = <String, String>{};
    if (userAgent.isNotEmpty) headers['User-Agent'] = userAgent;
    if (pageUrl.isNotEmpty) headers['Referer'] = pageUrl;
    if (cookie.isNotEmpty) headers['Cookie'] = cookie;

    final rawImages = map['images'] as List<dynamic>? ?? const [];
    final seenUrls = <String>{};
    final filteredPages = <MangaPage>[];

    for (final item in rawImages) {
      if (item is! Map) continue;
      final url = item['url']?.toString().trim() ?? '';
      if (url.isEmpty ||
          !(url.startsWith('http://') || url.startsWith('https://'))) {
        continue;
      }
      if (_ignoredUrlPattern.hasMatch(url)) continue;

      final width = (item['width'] as num?)?.toInt() ?? 0;
      final height = (item['height'] as num?)?.toInt() ?? 0;

      // Keep images that meet comic page dimensions OR have 0x0 (unloaded lazy data-src).
      final hasKnownTinySize =
          (width > 0 && width < minImageWidthPx) ||
          (height > 0 && height < minImageHeightPx);
      if (hasKnownTinySize) continue;

      if (!seenUrls.add(url)) continue;

      filteredPages.add(
        MangaPage(
          index: filteredPages.length,
          imageUrl: url,
          headers: Map<String, String>.unmodifiable(headers),
        ),
      );
    }

    return WebExtractionResult(
      title: title,
      pageUrl: pageUrl,
      pages: filteredPages,
    );
  }

  /// JavaScript executed ONLY on user tap in Light Novel WebView mode to read
  /// already-rendered chapter text (e.g. Wenku8 `#content`, `<article>`, or body).
  static const String extractNovelTextJs = r'''
(function() {
  var selectors = ['#content', '#acontent', '#TextContent', '.read-content', '.chapter-content', 'article', 'main'];
  var root = null;
  for (var i = 0; i < selectors.length; i++) {
    var el = document.querySelector(selectors[i]);
    if (el && (el.innerText || '').trim().length > 80) {
      root = el;
      break;
    }
  }
  if (!root) root = document.body;

  var titleEl = document.querySelector('#title, h1, .chapter-title');
  var heading = (titleEl && titleEl.innerText ? titleEl.innerText.trim() : '') || (document.title || '');
  var text = root && root.innerText ? root.innerText : '';

  var imgs = [];
  if (root) {
    var nodes = root.querySelectorAll('img');
    for (var j = 0; j < nodes.length; j++) {
      var img = nodes[j];
      var src = (img.getAttribute('data-src') || img.currentSrc || img.getAttribute('src') || '').trim();
      if (!src || src.indexOf('data:') === 0) continue;
      try { src = new URL(src, window.location.href).href; } catch (e) {}
      var w = img.naturalWidth || 0;
      var h = img.naturalHeight || 0;
      if ((w > 0 && w < 180) || (h > 0 && h < 180)) continue;
      imgs.push(src);
    }
  }

  return JSON.stringify({
    title: heading,
    url: window.location.href || '',
    userAgent: navigator.userAgent || '',
    cookie: document.cookie || '',
    text: text,
    images: imgs
  });
})();
''';

  static WebNovelExtractionResult parseNovelExtractionResult(Object? rawResult) {
    final map = _decodeJsPayload(rawResult);
    final title = (map['title']?.toString().trim() ?? '').isNotEmpty
        ? map['title'].toString().trim()
        : '網頁輕小說章節';
    final pageUrl = map['url']?.toString().trim() ?? '';
    final userAgent = map['userAgent']?.toString().trim() ?? '';
    final cookie = map['cookie']?.toString().trim() ?? '';
    final rawText = map['text']?.toString() ?? '';
    final rawImages = map['images'] as List<dynamic>? ?? const [];

    final headers = <String, String>{};
    if (userAgent.isNotEmpty) headers['User-Agent'] = userAgent;
    if (pageUrl.isNotEmpty) headers['Referer'] = pageUrl;
    if (cookie.isNotEmpty) headers['Cookie'] = cookie;

    final paragraphs = rawText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((line) => line.replaceAll('\u3000', ' ').trim())
        .where((line) => line.isNotEmpty)
        .toList();

    final sections = <NovelSection>[];
    if (paragraphs.isNotEmpty) {
      sections.add(
        NovelSection(
          title: title,
          text: paragraphs.join('\n\n'),
        ),
      );
    }
    final seenImgs = <String>{};
    for (final rawImg in rawImages) {
      final url = rawImg.toString().trim();
      if (url.isEmpty ||
          !(url.startsWith('http://') || url.startsWith('https://')) ||
          _ignoredUrlPattern.hasMatch(url) ||
          !seenImgs.add(url)) {
        continue;
      }
      sections.add(NovelSection(title: '插圖', imageUrl: url));
    }

    return WebNovelExtractionResult(
      title: title,
      pageUrl: pageUrl,
      content: NovelChapterContent(
        title: title,
        sections: sections,
        imageHeaders: Map<String, String>.unmodifiable(headers),
      ),
    );
  }

  static Map<String, dynamic> _decodeJsPayload(Object? rawResult) {
    if (rawResult == null) return const {};
    if (rawResult is Map<String, dynamic>) return rawResult;
    if (rawResult is Map) return Map<String, dynamic>.from(rawResult);

    dynamic decoded = rawResult;
    // Android WebView often returns a JSON-encoded string wrapping our JSON string.
    for (var depth = 0; depth < 2 && decoded is String; depth++) {
      final trimmed = decoded.trim();
      if (trimmed.isEmpty || trimmed == 'null') return const {};
      try {
        decoded = jsonDecode(trimmed);
      } catch (_) {
        break;
      }
    }

    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return const {};
  }
}
