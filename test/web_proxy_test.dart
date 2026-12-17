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

    test('routes Manhuagui, Hamreus, and Bilinovel hosts through Cloudflare Worker edge proxy', () {
      for (final target in const [
        'https://www.manhuagui.com/list/view.html',
        'https://tw.manhuagui.com/comic/53864/',
        'https://i.hamreus.com/ps1/demo/001.jpg?e=123&m=abc',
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
