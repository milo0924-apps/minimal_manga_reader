import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/network/web_proxy.dart';

void main() {
  group('WebProxy URL rewriting for Vercel / iOS Safari Web', () {
    test('encodes standard target URL, Referer, User-Agent, and Cookie into /api/proxy', () {
      final proxied = WebProxy.buildProxyUrl(
        'https://cdn.manhuaren.com/ps1/demo/001.jpg?e=123&m=abc',
        headers: const {
          'Referer': 'https://www.manhuaren.com/',
          'User-Agent': 'TestUA/1.0',
          'Cookie': 'locale=zh-hant',
        },
      );
      final uri = Uri.parse(proxied);
      expect(uri.path, '/api/proxy');
      expect(
        uri.queryParameters['url'],
        'https://cdn.manhuaren.com/ps1/demo/001.jpg?e=123&m=abc',
      );
      expect(uri.queryParameters['ref'], 'https://www.manhuaren.com/');
      expect(uri.queryParameters['ua'], 'TestUA/1.0');
      expect(uri.queryParameters['cookie'], 'locale=zh-hant');
    });

    test('routes Manhuagui HTML and i.hamreus.com page CDN through Frankfurt EU Edge Proxy', () {
      for (final target in const [
        'https://www.manhuagui.com/list/view.html',
        'https://tw.manhuagui.com/comic/53864/',
        'https://i.hamreus.com/ps1/demo/001.jpg?e=123&m=abc',
        'https://eu.hamreus.com/ps1/demo/002.jpg',
      ]) {
        final proxied = WebProxy.buildProxyUrl(
          target,
          headers: const {'Referer': 'https://www.manhuagui.com/'},
        );
        final uri = Uri.parse(proxied);
        expect(uri.path, WebProxy.euProxyEndpoint);
        expect(uri.queryParameters['url'], target);
        expect(uri.queryParameters['ref'], 'https://www.manhuagui.com/');
        // Already-proxied EU Edge URL must not be double-proxied.
        expect(WebProxy.buildProxyUrl(proxied), proxied);
      }

      // Native fallback URLs point to absolute Frankfurt EU Edge Proxy for
      // Manhuagui/i.hamreus.com and Cloudflare Worker for cf.mhgui.com/Bilinovel.
      final nativePage = WebProxy.buildNativeEdgeFallbackUrl(
        'https://i.hamreus.com/ps1/demo/001.jpg?e=1&m=2',
        headers: const {'Referer': 'https://www.manhuagui.com/'},
      );
      expect(nativePage, startsWith('${WebProxy.euProxyAbsoluteEndpoint}?'));
      expect(WebProxy.buildEuEdgeProxyUrl(nativePage!), isNull);

      final nativeCover = WebProxy.buildNativeEdgeFallbackUrl(
        'https://cf.mhgui.com/cpic/b/7580.jpg',
      );
      expect(nativeCover, startsWith('${WebProxy.cloudflareProxyEndpoint}?'));
    });

    test('routes Cloudflare-fronted covers and Bilinovel hosts through Cloudflare Worker edge proxy', () {
      for (final target in const [
        'https://cf.mhgui.com/cpic/b/7580.jpg',
        'https://cf.hamreus.com/cpic/b/7580.jpg',
        'https://www.bilinovel.com/novel/2547.html',
        'https://www.linovelib.com/top/allvisit/1.html',
      ]) {
        final proxied = WebProxy.buildProxyUrl(
          target,
          headers: const {'Referer': 'https://www.manhuagui.com/'},
        );
        final uri = Uri.parse(proxied);
        expect(uri.host, 'mmr-proxy.tobytoman24.workers.dev');
        expect(uri.queryParameters['url'], target);
        expect(uri.queryParameters['ref'], 'https://www.manhuagui.com/');
        // Already-proxied Cloudflare URL must not be double-proxied.
        expect(WebProxy.buildProxyUrl(proxied), proxied);
      }
    });

    test('native sticky image resolution routes i.hamreus.com to EU Edge and cf.mhgui.com to CF Worker', () {
      WebProxy.clearCloudflarePreference();
      addTearDown(WebProxy.clearCloudflarePreference);

      WebProxy.markCloudflarePreferredFor('https://www.manhuagui.com/list/view.html');
      final pageReq = WebProxy.resolveImageRequest(
        'https://i.hamreus.com/ps1/demo/001.jpg?e=1&m=2',
        const {'Referer': 'https://www.manhuagui.com/'},
      );
      expect(pageReq.isProxied, isTrue);
      expect(pageReq.url, startsWith('${WebProxy.euProxyAbsoluteEndpoint}?'));
      expect(pageReq.headers, isNull);

      final coverReq = WebProxy.resolveImageRequest(
        'https://cf.mhgui.com/cpic/b/7580.jpg',
        const {'Referer': 'https://www.manhuagui.com/'},
      );
      expect(coverReq.isProxied, isTrue);
      expect(coverReq.url, startsWith('${WebProxy.cloudflareProxyEndpoint}?'));
      expect(coverReq.headers, isNull);
    });

    test('bypasses CORS-friendly api.github.com and already-proxied URLs', () {
      expect(
        WebProxy.buildProxyUrl(
          'https://api.github.com/repos/milo0924-apps/minimal_manga_reader/releases/latest',
        ),
        'https://api.github.com/repos/milo0924-apps/minimal_manga_reader/releases/latest',
      );
      expect(
        WebProxy.buildProxyUrl('/api/proxy?url=https%3A%2F%2Fexample.com'),
        '/api/proxy?url=https%3A%2F%2Fexample.com',
      );
    });

    test('normalizes protocol-relative // image URLs before proxying', () {
      final proxied = WebProxy.buildProxyUrl('//t4.qy0.ru/data/t/1/cover.jpg');
      final uri = Uri.parse(proxied);
      expect(uri.queryParameters['url'], 'https://t4.qy0.ru/data/t/1/cover.jpg');
    });
  });
}
