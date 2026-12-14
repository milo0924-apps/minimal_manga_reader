import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/text/chinese_converter.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/manga_page.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/models/source_browse.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/search_provider.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/manga_source.dart';
import 'package:minimal_manga_reader/sources/manhuagui_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/screens/reader_screen.dart';

class _SimplifiedOnlySource implements MangaSource {
  @override
  String get id => 'simp_only';

  @override
  String get name => 'Simplified Only';

  @override
  String baseUrl = 'https://simp.example';

  @override
  Map<String, String> get imageHeaders => const {};

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [SourceFilterOption(key: 'popular', label: '人氣')],
        genreOptions: [SourceFilterOption(key: 'action', label: '熱血')],
      );

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async =>
      const [];

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    if (page > 1) return const [];
    if (keyword.contains('鬼灭之刃')) {
      return const [
        Manga(
          id: '19430',
          sourceId: 'simp_only',
          title: '鬼灭之刃',
          url: 'https://simp.example/19430',
          coverUrl: '',
        ),
      ];
    }
    return const [];
  }

  @override
  Future<Manga> getMangaDetail(String url) async => throw UnimplementedError();

  @override
  Future<List<Chapter>> getChapterList(String url) async => const [];

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async => const [];
}

class _ConstHistoryStorage extends MemoryLocalStorageService {
  @override
  List<String> loadSearchHistory() => const [];
}

void main() {
  group('ChineseConverter & Cross-Script Search', () {
    test('SearchProvider handles unmodifiable initial search history without hanging', () async {
      final storage = _ConstHistoryStorage();
      await storage.init();
      final registry = SourceRegistry();
      registry.register(_SimplifiedOnlySource());
      registry.setActiveSource('simp_only');

      final provider = SearchProvider(storage: storage, sourceRegistry: registry);
      await provider.search('鬼滅之刃');

      expect(provider.isLoading, isFalse);
      expect(provider.errorMessage, isNull);
      expect(provider.results.length, 1);
      expect(provider.history, ['鬼滅之刃']);
    });

    test('converts common manga titles accurately between Traditional and Simplified', () {
      expect(ChineseConverter.toSimplified('鬼滅之刃'), '鬼灭之刃');
      expect(ChineseConverter.toSimplified('海賊王'), '海贼王');
      expect(ChineseConverter.toSimplified('葬送的芙莉蓮'), '葬送的芙莉莲');
      expect(ChineseConverter.toSimplified('進擊的巨人'), '进击的巨人');
      expect(ChineseConverter.toSimplified('鏈鋸人'), '链锯人');
      expect(ChineseConverter.toSimplified('我獨自升級'), '我独自升级');
      expect(ChineseConverter.toTraditional('海贼王'), '海賊王');

      final variants = ChineseConverter.buildSearchVariants('鬼滅之刃');
      expect(variants, containsAll(['鬼滅之刃', '鬼灭之刃']));
    });

    test('SearchProvider matches Simplified title when user searches in Traditional Chinese', () async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry();
      registry.register(_SimplifiedOnlySource());
      registry.setActiveSource('simp_only');

      final provider = SearchProvider(storage: storage, sourceRegistry: registry);
      await provider.search('鬼滅之刃');

      expect(provider.results.length, 1);
      expect(provider.results.first.title, '鬼灭之刃');
    });
  });

  group('Source Native Browse URLs & Z Fold 6 Webtoon Ratio', () {
    test('ManhuaguiSource.buildBrowseUrl builds valid sort + genre + page URLs', () {
      expect(
        ManhuaguiSource.buildBrowseUrl(
          baseUrl: 'https://www.manhuagui.com',
          filter: const SourceBrowseFilter(sortKey: 'update'),
        ),
        'https://www.manhuagui.com/list/update.html',
      );
      expect(
        ManhuaguiSource.buildBrowseUrl(
          baseUrl: 'https://www.manhuagui.com',
          filter: const SourceBrowseFilter(sortKey: 'view', genreKey: 'rexue'),
          page: 2,
        ),
        'https://www.manhuagui.com/list/rexue/view_p2.html',
      );
    });

    test('ReaderScreen.resolveWebtoonWidth applies 4:3, 9:16, and custom widths on Z Fold 6', () {
      const zFold6Inner = Size(717, 834);

      expect(
        ReaderScreen.resolveWebtoonWidth(
          zFold6Inner,
          const ReaderSettings(webtoonAspectMode: WebtoonAspectMode.fullWidth),
        ),
        717,
      );
      expect(
        ReaderScreen.resolveWebtoonWidth(
          zFold6Inner,
          const ReaderSettings(webtoonAspectMode: WebtoonAspectMode.ratio4x3),
        ),
        closeTo(834 * 3 / 4, 0.01),
      );
      expect(
        ReaderScreen.resolveWebtoonWidth(
          zFold6Inner,
          const ReaderSettings(webtoonAspectMode: WebtoonAspectMode.ratio9x16),
        ),
        closeTo(834 * 9 / 16, 0.01),
      );
      expect(
        ReaderScreen.resolveWebtoonWidth(
          zFold6Inner,
          const ReaderSettings(
            webtoonAspectMode: WebtoonAspectMode.custom,
            webtoonWidthFraction: 0.70,
          ),
        ),
        closeTo(717 * 0.70, 0.01),
      );
    });

    test('ReaderScreen.isWebtoonCenterTap only accepts taps near screen center', () {
      const viewport = Size(400, 800);

      // Center & inner boundary taps succeed
      expect(
        ReaderScreen.isWebtoonCenterTap(const Offset(200, 400), viewport),
        isTrue,
      );
      expect(
        ReaderScreen.isWebtoonCenterTap(const Offset(120, 240), viewport),
        isTrue,
      );
      expect(
        ReaderScreen.isWebtoonCenterTap(const Offset(280, 560), viewport),
        isTrue,
      );

      // Edge / top / bottom / corner taps are ignored
      expect(
        ReaderScreen.isWebtoonCenterTap(const Offset(60, 400), viewport),
        isFalse,
      );
      expect(
        ReaderScreen.isWebtoonCenterTap(const Offset(340, 400), viewport),
        isFalse,
      );
      expect(
        ReaderScreen.isWebtoonCenterTap(const Offset(200, 100), viewport),
        isFalse,
      );
      expect(
        ReaderScreen.isWebtoonCenterTap(const Offset(200, 720), viewport),
        isFalse,
      );
    });
  });

  group('Bookshelf Sorting, Filtering & JSON Backup/Restore', () {
    test('sorts by addedAt/titleAsc and round-trips full JSON backup', () async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry(initialSourceId: 'mock');
      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      const mA = Manga(id: 'a', sourceId: 'mangacopy', title: 'Alpha', url: 'ua', coverUrl: '');
      const mB = Manga(id: 'b', sourceId: 'mangadex', title: 'Beta', url: 'ub', coverUrl: '');

      await bookshelf.toggleFavorite(mB);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await bookshelf.toggleFavorite(mA);

      // AddedAt descending -> Alpha (added later) comes first
      final byAdded = bookshelf.sortedFavorites(sortOrder: BookshelfSortOrder.addedAt);
      expect(byAdded.map((e) => e.manga.id).toList(), ['a', 'b']);

      // Filter by sourceId
      final onlyDex = bookshelf.sortedFavorites(
        sortOrder: BookshelfSortOrder.titleAsc,
        sourceFilter: 'mangadex',
      );
      expect(onlyDex.map((e) => e.manga.id).toList(), ['b']);

      // Backup & restore round-trip
      const customSettings = ReaderSettings(
        webtoonAspectMode: WebtoonAspectMode.ratio4x3,
        doublePageSpread: true,
        showBrightnessBar: false,
        showPageBar: false,
        chapterGridColumns: 4,
        bookshelfViewMode: MangaViewMode.compactGrid,
        searchViewMode: MangaViewMode.mediumGrid,
        bookshelfSortOrder: BookshelfSortOrder.addedAt,
      );
      final backupJson = bookshelf.exportBackupJson(settings: customSettings);

      final freshStorage = MemoryLocalStorageService();
      await freshStorage.init();
      final freshBookshelf = BookshelfProvider(
        storage: freshStorage,
        sourceRegistry: registry,
      );
      final restored = await freshBookshelf.importBackupJson(backupJson);
      expect(restored.importedEntries, 2);
      expect(restored.settings?.webtoonAspectMode, WebtoonAspectMode.ratio4x3);
      expect(restored.settings?.doublePageSpread, isTrue);
      expect(restored.settings?.showBrightnessBar, isFalse);
      expect(restored.settings?.showPageBar, isFalse);
      expect(restored.settings?.chapterGridColumns, 4);
      expect(restored.settings?.bookshelfViewMode, MangaViewMode.compactGrid);
    });
  });
}
