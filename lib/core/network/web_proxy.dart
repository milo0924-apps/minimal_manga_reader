import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Routes external HTTP requests and anti-hotlink image URLs through the
/// same-origin Vercel serverless proxy (`/api/proxy`) when running on Flutter Web
/// (e.g. iOS Safari / PWA), while remaining a complete no-op on Android/native builds.
class WebProxy {
  WebProxy._();

  static const String proxyEndpoint = '/api/proxy';
  static const String cloudflareProxyEndpoint =
      'https://mmr-proxy.tobytoman24.workers.dev';
  static DateTime? _preferCloudflareUntil;

  /// Records that direct native connections to a Cloudflare-proxied host (e.g.
  /// `manhuagui.com` / `i.hamreus.com` / `cf.mhgui.com`) failed on the current
  /// network so subsequent HTML, cover, page, and prefetch requests go straight
  /// through the Cloudflare Worker edge proxy without waiting for timeouts.
  static void markCloudflarePreferredFor(
    String targetUrl, {
    Duration ttl = const Duration(minutes: 10),
  }) {
    final trimmed = targetUrl.trim();
    final normalized = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
    final uri = Uri.tryParse(normalized);
    if (uri == null || !shouldUseCloudflareProxy(uri)) return;
    _preferCloudflareUntil = DateTime.now().add(ttl);
  }

  /// Clears sticky native Cloudflare Worker routing (mainly for tests).
  static void clearCloudflarePreference() {
    _preferCloudflareUntil = null;
  }

  /// Returns true on native builds while a recent Cloudflare Worker fallback is
  /// active for hosts matching [shouldUseCloudflareProxy].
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
      final cfUrl = buildCloudflareFallbackUrl(url, headers: headers);
      if (cfUrl != null) {
        return (url: cfUrl, headers: null, isProxied: true);
      }
    }
    return (
      url: url,
      headers: headers.isEmpty ? null : headers,
      isProxied: false,
    );
  }

  /// Hosts that natively support browser CORS and do not need proxying on Web.
  static bool _shouldBypassProxy(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return true;
    if (host == 'api.github.com') return true;
    if (host == 'mmr-proxy.tobytoman24.workers.dev') return true;
    return false;
  }

  /// Hosts blocked or dropped on Vercel's AWS egress IPs that connect cleanly
  /// through the Cloudflare Worker edge proxy (`mmr-proxy`).
  static bool shouldUseCloudflareProxy(Uri uri) {
    final host = uri.host.toLowerCase();
    return host == 'manhuagui.com' ||
        host.endsWith('.manhuagui.com') ||
        host == 'mhgui.com' ||
        host.endsWith('.mhgui.com') ||
        host == 'hamreus.com' ||
        host.endsWith('.hamreus.com') ||
        host == 'bilinovel.com' ||
        host.endsWith('.bilinovel.com') ||
        host == 'linovelib.com' ||
        host.endsWith('.linovelib.com');
  }

  /// Creates a [Dio] instance that automatically routes external requests through
  /// `/api/proxy` when compiled for Web (`kIsWeb == true`).
  static Dio createDio([BaseOptions? options]) {
    final dio = Dio(options);
    if (kIsWeb) {
      dio.interceptors.add(_WebProxyInterceptor());
    }
    return dio;
  }

  /// Rewrites an external image URL to the same-origin proxy on Web so browsers
  /// (especially iOS Safari) can load Referer/User-Agent protected manga CDNs.
  /// On Android/native builds this returns [url] unchanged.
  static String proxyImageUrl(
    String url, [
    Map<String, String> headers = const {},
  ]) {
    if (!kIsWeb) return url;
    return buildProxyUrl(url, headers: headers);
  }

  /// Builds a Cloudflare Worker fallback URL for hosts listed in
  /// [shouldUseCloudflareProxy] (e.g. Manhuagui / Hamreus / Bilinovel) so
  /// Android/native builds can automatically recover when a mobile carrier or
  /// Wi-Fi network resets or blocks direct connections (`ECONNABORTED` / timeout).
  /// Returns `null` for non-Cloudflare-proxied hosts or already-proxied URLs.
  static String? buildCloudflareFallbackUrl(
    String targetUrl, {
    Map<String, dynamic>? headers,
  }) {
    final trimmed = targetUrl.trim();
    if (trimmed.isEmpty ||
        trimmed.startsWith(cloudflareProxyEndpoint) ||
        trimmed.startsWith(proxyEndpoint) ||
        trimmed.startsWith('data:')) {
      return null;
    }
    final normalized = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
    final uri = Uri.tryParse(normalized);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return null;
    }
    if (!shouldUseCloudflareProxy(uri)) {
      return null;
    }
    return buildProxyUrl(normalized, headers: headers);
  }

  /// Pure URL builder exposed for deterministic unit testing.
  static String buildProxyUrl(
    String targetUrl, {
    Map<String, dynamic>? headers,
  }) {
    final trimmed = targetUrl.trim();
    if (trimmed.isEmpty) return trimmed;
    if (trimmed.startsWith(proxyEndpoint) ||
        trimmed.startsWith(cloudflareProxyEndpoint) ||
        trimmed.startsWith('data:')) {
      return trimmed;
    }

    final normalized = trimmed.startsWith('//') ? 'https:$trimmed' : trimmed;
    final uri = Uri.tryParse(normalized);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return normalized;
    }
    if (_shouldBypassProxy(uri)) {
      return normalized;
    }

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
      'url': normalized,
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

    // Forward safe source-specific API headers (e.g. MangaCopy `platform`/`version`/`webp`/`region`).
    const extraForwardKeys = ['platform', 'version', 'webp', 'region', 'source'];
    for (final key in extraForwardKeys) {
      final val = findHeader(key);
      if (val != null) params['h_$key'] = val;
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
