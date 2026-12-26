import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/network/web_proxy.dart';
import 'package:minimal_manga_reader/core/reader/reader_page_prefetcher.dart';
import 'package:minimal_manga_reader/models/manga_page.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';

List<MangaPage> _fakePages(String prefix, int count) => List.generate(
      count,
      (i) => MangaPage(
        index: i,
        imageUrl: 'https://img.example.com/$prefix/p$i.jpg',
      ),
    );

void main() {
  group('ReaderPagePrefetcher', () {
    test(
        'respects maxConcurrency, prioritizes upcoming pages in order, then previous page and next chapter',
        () async {
      final startedOrder = <String>[];
      final completers = <String, Completer<void>>{};
      var peakConcurrency = 0;
      var active = 0;

      final prefetcher = ReaderPagePrefetcher(
        maxConcurrency: 2,
        loadImage: (page) {
          startedOrder.add(page.imageUrl);
          active++;
          if (active > peakConcurrency) peakConcurrency = active;
          final c = Completer<void>();
          completers[page.imageUrl] = c;
          return c.future.whenComplete(() => active--);
        },
      );

      final chapter1 = _fakePages('c1', 6); // p0..p5
      final chapter2 = _fakePages('c2', 5); // p0..p4
      prefetcher.setChapter(chapter1);
      prefetcher.setNextChapterPages(chapter2, count: 2);
      prefetcher.prefetchFrom(anchorIndex: 2, aheadCount: 3);

      // Should start p3 and p4 immediately (maxConcurrency = 2), NOT p5 yet.
      expect(startedOrder, [
        'https://img.example.com/c1/p3.jpg',
        'https://img.example.com/c1/p4.jpg',
      ]);
      expect(prefetcher.inFlightCount, 2);

      // Complete p3 -> p5 starts next.
      completers['https://img.example.com/c1/p3.jpg']!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(startedOrder.last, 'https://img.example.com/c1/p5.jpg');

      // Complete p4 -> anchor-1 (p1) warms up for quick back-flip.
      completers['https://img.example.com/c1/p4.jpg']!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(startedOrder.last, 'https://img.example.com/c1/p1.jpg');

      // Complete p5 and p1 -> next chapter p0 and p1 warm up.
      completers['https://img.example.com/c1/p5.jpg']!.complete();
      completers['https://img.example.com/c1/p1.jpg']!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(
        startedOrder.sublist(4),
        [
          'https://img.example.com/c2/p0.jpg',
          'https://img.example.com/c2/p1.jpg',
        ],
      );

      completers['https://img.example.com/c2/p0.jpg']!.complete();
      completers['https://img.example.com/c2/p1.jpg']!.complete();
      await Future<void>.delayed(Duration.zero);

      expect(peakConcurrency, 2);
      expect(prefetcher.inFlightCount, 0);
      expect(prefetcher.completedCount, 6);
      prefetcher.dispose();
    });

    test('dynamically re-prioritizes immediately when user jumps to a far page',
        () async {
      final startedOrder = <String>[];
      final completers = <String, Completer<void>>{};

      final prefetcher = ReaderPagePrefetcher(
        maxConcurrency: 2,
        loadImage: (page) {
          startedOrder.add(page.imageUrl);
          final c = Completer<void>();
          completers[page.imageUrl] = c;
          return c.future;
        },
      );

      prefetcher.setChapter(_fakePages('c1', 20));
      prefetcher.prefetchFrom(anchorIndex: 0, aheadCount: 10);
      expect(startedOrder, [
        'https://img.example.com/c1/p1.jpg',
        'https://img.example.com/c1/p2.jpg',
      ]);

      // User drags slider and jumps to page 12!
      prefetcher.prefetchFrom(anchorIndex: 12, aheadCount: 10);

      // As soon as p1 finishes, the freed worker MUST jump straight to p13 (not p3).
      completers['https://img.example.com/c1/p1.jpg']!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(startedOrder.last, 'https://img.example.com/c1/p13.jpg');

      prefetcher.dispose();
    });

    test('retries transient error once and stops on persistent failure',
        () async {
      final attempts = <String, int>{};

      final prefetcher = ReaderPagePrefetcher(
        maxConcurrency: 1,
        maxRetriesPerPage: 1,
        loadImage: (page) async {
          final n = (attempts[page.imageUrl] ?? 0) + 1;
          attempts[page.imageUrl] = n;
          if (page.index == 1 && n == 1) {
            throw Exception('transient 503');
          }
          if (page.index == 2) {
            throw Exception('permanent 404');
          }
        },
      );

      prefetcher.setChapter(_fakePages('c1', 4));
      prefetcher.prefetchFrom(anchorIndex: 0, aheadCount: 3);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // p1 failed once then succeeded on retry; p2 tried twice then stopped; p3 succeeded.
      expect(attempts['https://img.example.com/c1/p1.jpg'], 2);
      expect(prefetcher.isUrlCompleted('https://img.example.com/c1/p1.jpg'),
          isTrue);
      expect(attempts['https://img.example.com/c1/p2.jpg'], 2);
      expect(prefetcher.isUrlCompleted('https://img.example.com/c1/p2.jpg'),
          isFalse);
      expect(prefetcher.isUrlCompleted('https://img.example.com/c1/p3.jpg'),
          isTrue);
      prefetcher.dispose();
    });

    test('aheadCount == 0 disables prefetching completely', () async {
      var calls = 0;
      final prefetcher = ReaderPagePrefetcher(
        loadImage: (_) async => calls++,
      );
      prefetcher.setChapter(_fakePages('c1', 10));
      prefetcher.prefetchFrom(anchorIndex: 0, aheadCount: 0);
      await Future<void>.delayed(Duration.zero);
      expect(calls, 0);
      prefetcher.dispose();
    });

    test('ReaderSettings persists prefetchAheadCount and prefetchNextChapter',
        () {
      const defaults = ReaderSettings();
      expect(defaults.prefetchAheadCount, 10);
      expect(defaults.prefetchNextChapter, isTrue);

      final custom = defaults.copyWith(
        prefetchAheadCount: 15,
        prefetchNextChapter: false,
      );
      final restored = ReaderSettings.fromJson(custom.toJson());
      expect(restored.prefetchAheadCount, 15);
      expect(restored.prefetchNextChapter, isFalse);

      // Out-of-range values clamp cleanly.
      final clamped = ReaderSettings.fromJson({
        'prefetchAheadCount': 999,
      });
      expect(clamped.prefetchAheadCount, 30);
    });

    test(
        'WebProxy.resolveImageRequest shares sticky EU Edge / Cloudflare routing for Manhuagui pages and prefetch',
        () {
      WebProxy.clearCloudflarePreference();
      addTearDown(WebProxy.clearCloudflarePreference);

      const pageUrl = 'https://i.hamreus.com/ps1/demo/001.jpg?e=1&m=2';
      const headers = {'Referer': 'https://www.manhuagui.com/'};

      // Before fallback: direct URL + headers
      final direct = WebProxy.resolveImageRequest(pageUrl, headers);
      expect(direct.isProxied, isFalse);
      expect(direct.url, pageUrl);
      expect(direct.headers, headers);

      // Once Manhuagui HTML (or any cover/page) activates edge proxy fallback:
      WebProxy.markCloudflarePreferredFor('https://www.manhuagui.com/list/view.html');
      final proxied = WebProxy.resolveImageRequest(pageUrl, headers);
      expect(proxied.isProxied, isTrue);
      expect(proxied.url, startsWith('${WebProxy.euProxyAbsoluteEndpoint}?'));
      expect(proxied.url, contains('i.hamreus.com'));
      expect(proxied.headers, isNull);

      // Non-edge hosts (e.g. MangaDex) remain direct.
      final dex = WebProxy.resolveImageRequest(
        'https://uploads.mangadex.org/data/abc/1.jpg',
        const {},
      );
      expect(dex.isProxied, isFalse);
      expect(dex.url, 'https://uploads.mangadex.org/data/abc/1.jpg');
      expect(WebProxy.isThrottledEdgeProxyRequest(pageUrl, headers), isTrue);
      expect(
        WebProxy.isThrottledEdgeProxyRequest(
          'https://uploads.mangadex.org/data/abc/1.jpg',
        ),
        isFalse,
      );
    });

    test('setConcurrency(1) with interRequestDelay enforces strict sequential prefetching', () async {
      var active = 0;
      var peak = 0;
      final completed = <String>[];
      final prefetcher = ReaderPagePrefetcher(
        loadImage: (page) async {
          active++;
          if (active > peak) peak = active;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          active--;
          completed.add(page.imageUrl);
        },
      );
      prefetcher.setConcurrency(
        1,
        interRequestDelay: const Duration(milliseconds: 10),
      );
      expect(prefetcher.maxConcurrency, 1);

      prefetcher.setChapter(_fakePages('mhg', 5));
      prefetcher.prefetchFrom(anchorIndex: 0, aheadCount: 3);

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(peak, 1);
      expect(completed, [
        'https://img.example.com/mhg/p1.jpg',
        'https://img.example.com/mhg/p2.jpg',
        'https://img.example.com/mhg/p3.jpg',
      ]);
      prefetcher.dispose();
    });
  });
}
