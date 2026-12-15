import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/network/web_proxy.dart';

void main() {
  group('WebProxy URL rewriting for Vercel / iOS Safari Web', () {
    test('encodes target URL, Referer, User-Agent, and Cookie into /api/proxy', () {
      final proxied = WebProxy.buildProxyUrl(
        'https://i.hamreus.com/ps1/demo/001.jpg?e=123&m=abc',
        headers: const {
          'Referer': 'https://www.manhuagui.com/',
          'User-Agent': 'TestUA/1.0',
          'Cookie': 'locale=zh-hant',
        },
      );
      final uri = Uri.parse(proxied);
      expect(uri.path, '/api/proxy');
      expect(
        uri.queryParameters['url'],
        'https://i.hamreus.com/ps1/demo/001.jpg?e=123&m=abc',
      );
      expect(uri.queryParameters['ref'], 'https://www.manhuagui.com/');
      expect(uri.queryParameters['ua'], 'TestUA/1.0');
      expect(uri.queryParameters['cookie'], 'locale=zh-hant');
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
