import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/app.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/manga_page.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/models/reading_progress.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/download_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/download_service.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/screens/manga_detail_screen.dart';
import 'package:minimal_manga_reader/ui/screens/reader_screen.dart';
import 'package:provider/provider.dart';

void main() {
  group('Stale NEW / 新 badge suppression & self-healing', () {
    test(
      'old completed manga (e.g. 2023-09-27) suppresses stale NEW and 新 flags',
      () {
        const oldManga = Manga(
          id: 'dog_life',
          sourceId: 'mangacopy',
          title: '生而為狗 我很幸福',
          url: 'https://www.mangacopy.com/comic/dog_life',
          coverUrl: '',
          status: '已完結',
          lastUpdatedAt: '2023-09-27',
        );

        final staleEntry = ReadingProgress(
          manga: oldManga,
          isFavorite: true,
          knownChapterCount: 72,
          latestChapterDate: '2023-09-27',
          hasNewChapters: true,
          newChapterIds: const ['vol_1', 'vol_2', 'vol_3'],
          updatedAt: DateTime.now(),
        );

        expect(staleEntry.hasStaleUpdateDate, isTrue);
        expect(staleEntry.hasActiveNewChapters, isFalse);
        expect(staleEntry.activeNewChapterIds, isEmpty);
        expect(staleEntry.isRecentlyUpdated, isFalse);

        final cleaned = staleEntry.sanitizeStaleNewFlags();
        expect(cleaned.hasNewChapters, isFalse);
        expect(cleaned.newChapterIds, isEmpty);
      },
    );

    test(
      'BookshelfProvider self-heals stale entries on reload & syncDetailMetadata',
      () async {
        final storage = MemoryLocalStorageService();
        await storage.init();

        const oldManga = Manga(
          id: 'dog_life',
          sourceId: 'mangacopy',
          title: '生而為狗 我很幸福',
          url: 'https://www.mangacopy.com/comic/dog_life',
          coverUrl: '',
          status: '已完結',
          lastUpdatedAt: '2023-09-27',
        );

        await storage.saveProgress(
          ReadingProgress(
            manga: oldManga,
            isFavorite: true,
            knownChapterCount: 72,
            latestChapterDate: '2023-09-27',
            hasNewChapters: true,
            newChapterIds: const ['vol_1', 'vol_2'],
            updatedAt: DateTime.now(),
          ),
        );

        final registry = SourceRegistry();
        final provider = BookshelfProvider(
          storage: storage,
          sourceRegistry: registry,
        );

        final loaded = provider.getProgress(oldManga)!;
        expect(loaded.hasNewChapters, isFalse);
        expect(loaded.newChapterIds, isEmpty);
        expect(loaded.isRecentlyUpdated, isFalse);

        // Even if chapter list grows (72 -> 84) when old tankobon volumes are included,
        // a 2023-09-27 manga must NOT get flagged as NEW again.
        final chapters = List<Chapter>.generate(
          84,
          (i) => Chapter(
            id: 'ch_$i',
            title: i < 72 ? '第${i + 1}話' : '第${i - 71}卷',
            url: 'https://example.com/c/$i',
            index: i,
            publishedAt: '2023-09-27',
          ),
        );

        await provider.syncDetailMetadata(manga: oldManga, chapters: chapters);
        final afterSync = provider.getProgress(oldManga)!;
        expect(afterSync.knownChapterCount, 84);
        expect(afterSync.hasNewChapters, isFalse);
        expect(afterSync.newChapterIds, isEmpty);
        expect(afterSync.isRecentlyUpdated, isFalse);
      },
    );

    test('recently updated manga (today) keeps 新 and active NEW flags', () {
      final now = DateTime.now();
      final todayStr = '${now.year.toString().padLeft(4, '0')}-'
          '${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';

      final freshEntry = ReadingProgress(
        manga: Manga(
          id: 'fresh_1',
          sourceId: 'mangacopy',
          title: '最新連載',
          url: 'https://example.com/fresh_1',
          coverUrl: '',
          lastUpdatedAt: todayStr,
        ),
        isFavorite: true,
        knownChapterCount: 10,
        latestChapterDate: todayStr,
        hasNewChapters: true,
        newChapterIds: const ['ch_11'],
        updatedAt: now,
      );

      expect(freshEntry.hasStaleUpdateDate, isFalse);
      expect(freshEntry.hasActiveNewChapters, isTrue);
      expect(freshEntry.activeNewChapterIds, ['ch_11']);
      expect(freshEntry.isRecentlyUpdated, isTrue);
    });
  });

  group('Dark Manga thumbnail size setting & Settings UI', () {
    test('DarkThumbnailSize persists through ReaderSettings JSON and resolves columns', () {
      const settings = ReaderSettings(
        darkThumbnailSize: DarkThumbnailSize.large,
      );
      final restored = ReaderSettings.fromJson(settings.toJson());
      expect(restored.darkThumbnailSize, DarkThumbnailSize.large);

      // Mobile (<600)
      expect(
        MangaDetailScreen.resolveDarkThumbnailColumns(400, DarkThumbnailSize.small),
        4,
      );
      expect(
        MangaDetailScreen.resolveDarkThumbnailColumns(400, DarkThumbnailSize.medium),
        3,
      );
      expect(
        MangaDetailScreen.resolveDarkThumbnailColumns(400, DarkThumbnailSize.large),
        2,
      );

      // Foldable / Tablet (600..999)
      expect(
        MangaDetailScreen.resolveDarkThumbnailColumns(720, DarkThumbnailSize.small),
        6,
      );
      expect(
        MangaDetailScreen.resolveDarkThumbnailColumns(720, DarkThumbnailSize.medium),
        5,
      );
      expect(
        MangaDetailScreen.resolveDarkThumbnailColumns(720, DarkThumbnailSize.large),
        3,
      );
    });

    testWidgets('SettingsScreen hides 暗黑漫單話直接顯示縮圖預覽 switch', (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry();

      await tester.pumpWidget(
        MangaReaderApp(
          storage: storage,
          sourceRegistry: registry,
          seedDemoOnLaunch: false,
          checkUpdatesOnLaunch: false,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();

      expect(find.text('暗黑漫單話直接顯示縮圖預覽'), findsNothing);
      expect(
        find.byKey(const ValueKey('settings_dark_thumbnails_switch')),
        findsNothing,
      );
    });
  });

  group('ReaderScreen last-page prompt on final chapter', () {
    testWidgets('shows last-page prompt SnackBar when turning to final page of last chapter',
        (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      await storage.saveSettings(
        const ReaderSettings(
          readingMode: ReadingMode.manga,
          rightToLeft: false,
        ),
      );

      final registry = SourceRegistry(initialSourceId: 'mock');
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final downloads = DownloadProvider(
        downloadService: MemoryDownloadService(),
        sourceRegistry: registry,
      );

      const manga = Manga(
        id: 'm1',
        sourceId: 'mock',
        title: '測試漫畫',
        url: 'https://mock.example/m1',
        coverUrl: '',
      );
      const chapters = [
        Chapter(id: 'c1', title: '第 1 話', url: 'https://mock.example/c1', index: 0),
        Chapter(id: 'c2', title: '最終話', url: 'https://mock.example/c2', index: 1),
      ];
      const pages = [
        MangaPage(index: 0, imageUrl: ''),
        MangaPage(index: 1, imageUrl: ''),
      ];

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: bookshelf),
            ChangeNotifierProvider.value(value: downloads),
          ],
          child: const MaterialApp(
            home: ReaderScreen(
              manga: manga,
              chapters: chapters,
              initialChapterIndex: 1,
              initialPageIndex: 0,
              preloadedPages: pages,
              saveProgress: false,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Tap right edge (LTR mode) to advance to the final page (page 2 of 2) of the last chapter.
      final size = tester.getSize(find.byType(ReaderScreen));
      await tester.tapAt(Offset(size.width * 0.85, size.height * 0.5));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('已到達最後一話的最後一頁'), findsOneWidget);
      expect(find.text('返回詳情'), findsOneWidget);
    });
  });
}
