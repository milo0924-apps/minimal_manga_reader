import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/manga_page.dart';
import 'package:minimal_manga_reader/models/source_browse.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/download_provider.dart';
import 'package:minimal_manga_reader/providers/search_provider.dart';
import 'package:minimal_manga_reader/services/download_service.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/manga_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

class _PaginatedFakeSource implements MangaSource {
  @override
  String get id => 'fake_paged';

  @override
  String get name => 'Fake Paged';

  @override
  String baseUrl = 'https://fake.example';

  @override
  Map<String, String> get imageHeaders => const {'Referer': 'https://fake.example/'};

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions();

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) =>
      searchManga('', page: page);

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    if (page == 1) {
      return const [
        Manga(id: 'm1', sourceId: 'fake_paged', title: 'Manga 1', url: 'u1', coverUrl: 'c1'),
        Manga(id: 'm2', sourceId: 'fake_paged', title: 'Manga 2', url: 'u2', coverUrl: 'c2'),
      ];
    }
    if (page == 2) {
      // Include a duplicate m2 plus new m3 to verify deduplication.
      return const [
        Manga(id: 'm2', sourceId: 'fake_paged', title: 'Manga 2', url: 'u2', coverUrl: 'c2'),
        Manga(id: 'm3', sourceId: 'fake_paged', title: 'Manga 3', url: 'u3', coverUrl: 'c3'),
      ];
    }
    return const [];
  }

  @override
  Future<Manga> getMangaDetail(String url) async =>
      const Manga(id: 'm1', sourceId: 'fake_paged', title: 'Manga 1', url: 'u1', coverUrl: 'c1');

  @override
  Future<List<Chapter>> getChapterList(String url) async => const [
        Chapter(id: 'c1', title: '第 1 話', url: 'ch1', index: 0),
        Chapter(id: 'c2', title: '第 2 話', url: 'ch2', index: 1),
      ];

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async => [
        MangaPage(index: 0, imageUrl: 'https://fake.example/$chapterUrl/1.jpg', headers: imageHeaders),
        MangaPage(index: 1, imageUrl: 'https://fake.example/$chapterUrl/2.jpg', headers: imageHeaders),
      ];
}

void main() {
  group('Offline DownloadProvider queue & storage', () {
    test('downloads queued chapters, verifies offline paths, and clears storage', () async {
      final registry = SourceRegistry();
      final fake = _PaginatedFakeSource();
      registry.register(fake);
      final dlService = MemoryDownloadService();
      await dlService.init();

      final provider = DownloadProvider(
        downloadService: dlService,
        sourceRegistry: registry,
      );

      final manga = await fake.getMangaDetail('u1');
      final chapters = await fake.getChapterList('u1');

      final added = provider.enqueueChapters(manga: manga, chapters: chapters);
      expect(added, 2);

      // Allow async FIFO queue to finish.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(provider.totalDownloadedChapters, 2);
      expect(provider.isDownloaded(manga, chapters[0]), isTrue);
      expect(provider.isDownloaded(manga, chapters[1]), isTrue);
      expect(provider.getVerifiedLocalPaths(manga, chapters[0])?.length, 2);
      expect(provider.totalStorageBytes, greaterThan(0));

      await provider.deleteChapter(manga, chapters[0]);
      expect(provider.totalDownloadedChapters, 1);
      expect(provider.isDownloaded(manga, chapters[0]), isFalse);

      await provider.clearAllDownloads();
      expect(provider.totalDownloadedChapters, 0);
    });
  });

  group('SearchProvider infinite scroll pagination', () {
    test('loads multiple pages, deduplicates, and sets hasMore=false at end', () async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry();
      registry.register(_PaginatedFakeSource());
      registry.setActiveSource('fake_paged');

      final search = SearchProvider(storage: storage, sourceRegistry: registry);

      await search.search('test');
      expect(search.results.map((m) => m.id).toList(), ['m1', 'm2']);
      expect(search.currentPage, 1);
      expect(search.hasMore, isTrue);

      await search.loadMore();
      expect(search.results.map((m) => m.id).toList(), ['m1', 'm2', 'm3']);
      expect(search.currentPage, 2);
      expect(search.hasMore, isTrue);

      await search.loadMore();
      expect(search.results.map((m) => m.id).toList(), ['m1', 'm2', 'm3']);
      expect(search.hasMore, isFalse);
    });
  });

  group('Reading History independence from Bookshelf favorites', () {
    test('records non-favorite manga and preserves favorites when clearing history', () async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry(initialSourceId: 'mock');
      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      const favManga = Manga(
        id: 'fav1',
        sourceId: 'mangadex',
        title: 'Favorited Manga',
        url: 'u_fav',
        coverUrl: 'c_fav',
      );
      const nonFavManga = Manga(
        id: 'hist1',
        sourceId: 'manhuagui',
        title: 'Browsed Manga',
        url: 'u_hist',
        coverUrl: 'c_hist',
      );
      const ch = Chapter(id: 'c1', title: '第 1 話', url: 'ch1', index: 0);

      await bookshelf.toggleFavorite(favManga);
      await bookshelf.updateReadingProgress(
        manga: favManga,
        chapter: ch,
        pageIndex: 3,
        totalPages: 20,
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await bookshelf.updateReadingProgress(
        manga: nonFavManga,
        chapter: ch,
        pageIndex: 7,
        totalPages: 15,
      );

      // Both appear in readingHistory, most recent first.
      expect(bookshelf.favorites.length, 1);
      expect(bookshelf.readingHistory.map((e) => e.manga.id).toList(), ['hist1', 'fav1']);

      // Removing non-favorite deletes it cleanly.
      await bookshelf.removeFromHistory(nonFavManga);
      expect(bookshelf.readingHistory.map((e) => e.manga.id).toList(), ['fav1']);
      expect(bookshelf.getProgress(nonFavManga), isNull);

      // Clearing history removes fav1 from History WITHOUT removing it from Bookshelf!
      await bookshelf.clearReadingHistory();
      expect(bookshelf.readingHistory, isEmpty);
      expect(bookshelf.favorites.length, 1);
      expect(bookshelf.isFavorite(favManga), isTrue);
    });
  });
}
