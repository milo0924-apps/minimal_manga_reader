import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../constants/app_constants.dart';

/// Routes external HTTP requests and anti-hotlink image URLs through the
/// appropriate edge/serverless proxy:
/// - **Manhuagui & Hamreus origin hosts** (`*.manhuagui.com`, `www/m.mhgui.com`,
///   `i/eu/us.hamreus.com`): Frankfurt EU Edge Proxy (`/api/eu-proxy` on Web;
///   `https://minimalmangareader.vercel.app/api/eu-proxy` as native failover)
///   so requests resolve via European GeoDNS and bypass Hong Kong / Asia ISP
///   & HKG edge blackholes.
/// - **Cloudflare-fronted covers & Bilinovel** (`cf.mhgui.com`, `cf.hamreus.com`,
///   `bilinovel.com`, `linovelib.com`): Cloudflare Worker edge proxy
///   (`mmr-proxy.tobytoman24.workers.dev`).
/// - **All other Web sources**: same-origin Vercel `hkg1` proxy (`/api/proxy`).
class WebProxy {
  WebProxy._();

  static const String proxyEndpoint = '/api/proxy';
  static const String euProxyEndpoint = '/api/eu-proxy';
  static const String euProxyAbsoluteEndpoint =
      '${AppConstants.webAppUrl}/api/eu-proxy';
  static const String cloudflareProxyEndpoint =
      'https://mmr-proxy.tobytoman24.workers.dev';
  static DateTime? _preferCloudflareUntil;

  /// Records that direct native connections to a Cloudflare-proxied host (e.g.
  /// `manhuagui.com` / `i.hamreus.com` / `cf.mhgui.com`) failed on the current
  /// network so subsequent HTML, cover, page, and prefetch requests use edge
  /// proxying immediately without waiting for direct timeouts.
  static void markCloudflarePreferredFor(
    String targetUrl, {
    Duration ttl = const Duration(minutes: 15),
  }) {
    final trimmed = targetUrl.trim();
    final normalized = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
    final uri = Uri.tryParse(normalized);
    if (uri == null || !shouldUseCloudflareProxy(uri)) return;
    _preferCloudflareUntil = DateTime.now().add(ttl);
  }

  /// Clears sticky native proxy routing (mainly for tests).
  static void clearCloudflarePreference() {
    _preferCloudflareUntil = null;
  }

  /// Returns true on native builds while a recent edge proxy fallback is active
  /// for hosts matching [shouldUseCloudflareProxy].
  static bool isCloudflarePreferredFor(String targetUrl) {
    final until = _preferCloudflareUntil;
    if (until == null || !DateTime.now().isBefore(until)) {
      _preferCloudflareUntil = null;
      return false;
    }
    final trimmed = targetUrl.trim();
    final normalized = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
    final uri = Uri.tryParse(normalized);
    return uri != null && shouldUseCloudflareProxy(uri);
  }

  /// Returns true when [url] will be fetched through our Frankfurt EU Edge
  /// Proxy (`/api/eu-proxy`), which shares Cloudflare's global IPv6 pool and
  /// benefits from sequential (concurrency = 1) image prefetching + tight
  /// Webtoon `cacheExtent` to avoid tripping `i.hamreus.com` concurrency drops.
  static bool isThrottledEdgeProxyRequest(
    String url, [
    Map<String, String> headers = const {},
  ]) {
    if (url.trim().isEmpty) return false;
    final resolved = resolveImageRequest(url, headers);
    return resolved.isProxied &&
        (resolved.url.startsWith(euProxyEndpoint) ||
            resolved.url.startsWith(euProxyAbsoluteEndpoint));
  }

  /// Resolves the canonical URL & headers used by BOTH `MangaPageImage` and
  /// `ReaderScreen._precacheMangaPage` so their `imageCache` keys always match.
  static ({String url, Map<String, String>? headers, bool isProxied})
      resolveImageRequest(
    String url, [
    Map<String, String> headers = const {},
  ]) {
    if (kIsWeb) {
      return (
        url: buildProxyUrl(url, headers: headers),
        headers: null,
        isProxied: true,
      );
    }
    if (isCloudflarePreferredFor(url)) {
      final edgeUrl = buildNativeEdgeFallbackUrl(url, headers: headers);
      if (edgeUrl != null) {
        return (url: edgeUrl, headers: null, isProxied: true);
      }
    }
    return (
      url: url,
      headers: headers.isEmpty ? null : headers,
      isProxied: false,
    );
  }

  /// Hosts that natively support browser CORS or are our own proxy endpoints.
  static bool _shouldBypassProxy(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return true;
    if (host == 'api.github.com') return true;
    if (host == 'mmr-proxy.tobytoman24.workers.dev') return true;
    if (host == 'minimalmangareader.vercel.app' &&
        uri.path.startsWith('/api/')) {
      return true;
    }
    return false;
  }

  /// Hosts whose origin servers drop/blackhole Hong Kong & Asian ISP / HKG
  /// edge traffic (`*.manhuagui.com`, `www/m.mhgui.com`, and
  /// `i/eu/us.hamreus.com`) and therefore must route through our Frankfurt,
  /// Europe (`fra1`) Edge Proxy.
  ///
  /// Cover CDNs already fronted by Cloudflare (`cf.mhgui.com`, `cf.hamreus.com`)
  /// stay on the low-latency HKG Cloudflare Worker.
  static bool isEuEdgeProxyHost(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host == 'cf.mhgui.com' || host == 'cf.hamreus.com') return false;
    return host == 'manhuagui.com' ||
        host.endsWith('.manhuagui.com') ||
        host == 'mhgui.com' ||
        host.endsWith('.mhgui.com') ||
        host == 'hamreus.com' ||
        host.endsWith('.hamreus.com');
  }

  /// Hosts blocked or dropped on Vercel's AWS `hkg1` egress IPs (or HK/Asia
  /// ISPs) that need edge proxying (Frankfurt EU Edge for Manhuagui/Hamreus
  /// origins, Cloudflare Worker for `cf.mhgui.com`/`cf.hamreus.com` & Bilinovel).
  static bool shouldUseCloudflareProxy(Uri uri) {
    final host = uri.host.toLowerCase();
    return isEuEdgeProxyHost(uri) ||
        host == 'cf.mhgui.com' ||
        host == 'cf.hamreus.com' ||
        host == 'bilinovel.com' ||
        host.endsWith('.bilinovel.com') ||
        host == 'linovelib.com' ||
        host.endsWith('.linovelib.com');
  }

  /// Creates a [Dio] instance that automatically routes external requests through
  /// the appropriate proxy when compiled for Web (`kIsWeb == true`).
  static Dio createDio([BaseOptions? options]) {
    final dio = Dio(options);
    if (kIsWeb) {
      dio.interceptors.add(_WebProxyInterceptor());
    }
    return dio;
  }

  /// Rewrites an external image URL to the appropriate proxy on Web so browsers
  /// (especially iOS Safari) can load Referer/User-Agent protected manga CDNs.
  /// On Android/native builds this returns [url] unchanged.
  static String proxyImageUrl(
    String url, [
    Map<String, String> headers = const {},
  ]) {
    if (!kIsWeb) return url;
    return buildProxyUrl(url, headers: headers);
  }

  static bool _isAlreadyProxied(String trimmed) {
    return trimmed.startsWith(proxyEndpoint) ||
        trimmed.startsWith(euProxyEndpoint) ||
        trimmed.startsWith(euProxyAbsoluteEndpoint) ||
        trimmed.startsWith(cloudflareProxyEndpoint) ||
        trimmed.startsWith('data:');
  }

  static Map<String, String> _encodeProxyParams(
    String normalizedUrl, {
    Map<String, dynamic>? headers,
  }) {
    String? findHeader(String name) {
      if (headers == null) return null;
      final lower = name.toLowerCase();
      for (final entry in headers.entries) {
        if (entry.key.toLowerCase() == lower) {
          final v = entry.value?.toString().trim();
          if (v != null && v.isNotEmpty) return v;
        }
      }
      return null;
    }

    final params = <String, String>{
      'url': normalizedUrl,
    };
    final ref = findHeader('referer');
    if (ref != null) params['ref'] = ref;
    final ua = findHeader('user-agent');
    if (ua != null) params['ua'] = ua;
    final cookie = findHeader('cookie');
    if (cookie != null) params['cookie'] = cookie;
    final xrw = findHeader('x-requested-with');
    if (xrw != null) params['xrw'] = xrw;
    final accept = findHeader('accept');
    if (accept != null && !accept.contains('avif')) params['accept'] = accept;

    const extraForwardKeys = ['platform', 'version', 'webp', 'region', 'source'];
    for (final key in extraForwardKeys) {
      final val = findHeader(key);
      if (val != null) params['h_$key'] = val;
    }
    return params;
  }

  /// Builds a Frankfurt Europe (`fra1`) Edge Proxy URL for Manhuagui /
  /// Cloudflare-proxied hosts so native Android/Windows builds (e.g. on HKBN
  /// home Wi-Fi where HKG GeoDNS routes to unreachable Asian IPs) recover in
  /// `< 1s` via Europe's healthy `107.189.8.124` origin.
  static String? buildEuEdgeProxyUrl(
    String targetUrl, {
    Map<String, dynamic>? headers,
    bool relative = false,
  }) {
    final trimmed = targetUrl.trim();
    if (trimmed.isEmpty || _isAlreadyProxied(trimmed)) return null;
    final normalized = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
    final uri = Uri.tryParse(normalized);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return null;
    }
    if (!shouldUseCloudflareProxy(uri)) return null;
    final params = _encodeProxyParams(normalized, headers: headers);
    if (relative) {
      return Uri(path: euProxyEndpoint, queryParameters: params).toString();
    }
    return Uri.parse(euProxyAbsoluteEndpoint)
        .replace(queryParameters: params)
        .toString();
  }

  /// Builds a Cloudflare Worker fallback URL (`mmr-proxy.tobytoman24.workers.dev`)
  /// for hosts listed in [shouldUseCloudflareProxy].
  static String? buildCloudflareFallbackUrl(
    String targetUrl, {
    Map<String, dynamic>? headers,
  }) {
    final trimmed = targetUrl.trim();
    if (trimmed.isEmpty || _isAlreadyProxied(trimmed)) return null;
    final normalized = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
    final uri = Uri.tryParse(normalized);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return null;
    }
    if (!shouldUseCloudflareProxy(uri)) return null;
    final params = _encodeProxyParams(normalized, headers: headers);
    return Uri.parse(cloudflareProxyEndpoint)
        .replace(queryParameters: params)
        .toString();
  }

  /// Chooses the best native edge fallback proxy URL for [targetUrl]:
  /// - Frankfurt EU Edge Proxy (`/api/eu-proxy`) for Manhuagui HTML & Hamreus
  ///   page CDN (`i.hamreus.com`) hosts blocked from HK/Asia.
  /// - Cloudflare Worker (`mmr-proxy.tobytoman24.workers.dev`) for
  ///   `cf.mhgui.com`, `cf.hamreus.com`, and Bilinovel/Linovelib.
  static String? buildNativeEdgeFallbackUrl(
    String targetUrl, {
    Map<String, dynamic>? headers,
  }) {
    final trimmed = targetUrl.trim();
    if (trimmed.isEmpty || _isAlreadyProxied(trimmed)) return null;
    final normalized = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
    final uri = Uri.tryParse(normalized);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return null;
    }
    if (isEuEdgeProxyHost(uri)) {
      return buildEuEdgeProxyUrl(normalized, headers: headers);
    }
    return buildCloudflareFallbackUrl(normalized, headers: headers);
  }

  /// Pure URL builder exposed for deterministic unit testing (Web routing).
  static String buildProxyUrl(
    String targetUrl, {
    Map<String, dynamic>? headers,
  }) {
    final trimmed = targetUrl.trim();
    if (trimmed.isEmpty || _isAlreadyProxied(trimmed)) return trimmed;

    final normalized = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
    final uri = Uri.tryParse(normalized);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return normalized;
    }
    if (_shouldBypassProxy(uri)) {
      return normalized;
    }

    final params = _encodeProxyParams(normalized, headers: headers);
    if (isEuEdgeProxyHost(uri)) {
      return Uri(path: euProxyEndpoint, queryParameters: params).toString();
    }
    if (shouldUseCloudflareProxy(uri)) {
      return Uri.parse(cloudflareProxyEndpoint)
          .replace(queryParameters: params)
          .toString();
    }
    return Uri(path: proxyEndpoint, queryParameters: params).toString();
  }
}

class _WebProxyInterceptor extends Interceptor {
  static const Set<String> _browserForbiddenHeaders = {
    'user-agent',
    'referer',
    'cookie',
    'origin',
    'connection',
    'accept-encoding',
    'host',
  };

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final targetUri = options.uri;
    if ((targetUri.isScheme('http') || targetUri.isScheme('https')) &&
        !targetUri.path.startsWith(WebProxy.proxyEndpoint) &&
        !targetUri.path.startsWith(WebProxy.euProxyEndpoint) &&
        !WebProxy._shouldBypassProxy(targetUri)) {
      final proxied = WebProxy.buildProxyUrl(
        targetUri.toString(),
        headers: options.headers,
      );

      // Clear baseUrl & queryParameters because they are already encoded into `url=`.
      options.baseUrl = '';
      options.path = proxied;
      options.queryParameters = <String, dynamic>{};

      // Strip headers forbidden by browser XHR/Fetch so Safari never throws.
      options.headers.removeWhere(
        (key, _) => _browserForbiddenHeaders.contains(key.toLowerCase()),
      );
    }
    handler.next(options);
  }
}
