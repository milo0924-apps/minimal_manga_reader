import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/sources/mock_manga_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

void main() {
  group('MockMangaSource & SourceRegistry', () {
    late MockMangaSource source;

    setUp(() {
      source = MockMangaSource(baseUrl: 'https://www.mangacopy.com');
    });

    test('searchManga returns matching items and full catalog on empty query', () async {
      final all = await source.searchManga('');
      expect(all.length, greaterThanOrEqualTo(3));

      final filtered = await source.searchManga('星際');
      expect(filtered, isNotEmpty);
      expect(filtered.first.title, contains('星際'));
    });

    test('getMangaDetail and getChapterList return valid metadata and chapters', () async {
      final results = await source.searchManga('');
      final first = results.first;

      final detail = await source.getMangaDetail(first.url);
      expect(detail.id, first.id);
      expect(detail.description, isNotEmpty);

      final chaptersBefore = await source.getChapterList(first.url);
      expect(chaptersBefore, isNotEmpty);

      // Simulate pull-to-refresh update check detecting a new chapter.
      source.simulateNewReleaseTick();
      final chaptersAfter = await source.getChapterList(first.url);
      expect(chaptersAfter.length, greaterThan(chaptersBefore.length));
    });

    test('getPageImages returns PNG placeholder URLs with Referer & User-Agent headers', () async {
      final chapters = await source.getChapterList('mock://manga/mock_01');
      final pages = await source.getPageImages(chapters.first.url);

      expect(pages, isNotEmpty);
      for (final page in pages) {
        expect(page.imageUrl, endsWith('.png').orElse(contains('.png?')));
        expect(page.headers['User-Agent'], isNotNull);
        expect(page.headers['Referer'], contains('https://www.mangacopy.com'));
      }
    });

    test('SourceRegistry propagates configurable Base URL updates', () {
      final registry = SourceRegistry(
        initialBaseUrl: 'https://www.mangacopy.com',
        initialSourceId: 'mock',
      );
      registry.updateActiveBaseUrl('https://www.example-mirror.com');
      expect(registry.activeSource.baseUrl, 'https://www.example-mirror.com');
      expect(
        registry.activeSource.imageHeaders['Referer'],
        'https://www.example-mirror.com/',
      );
    });
  });
}

extension _MatcherExt on Matcher {
  Matcher orElse(Matcher other) => anyOf(this, other);
}
