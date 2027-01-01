import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/notifications/bookshelf_update_notification_formatter.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/manga_page.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/models/reading_progress.dart';
import 'package:minimal_manga_reader/models/source_browse.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/background_update_service.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/manga_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/screens/bookshelf_screen.dart';
import 'package:provider/provider.dart';

class _FakeModeSource extends MangaSource {
  _FakeModeSource({
    required this.id,
    required this.contentMode,
    required this.chaptersByUrl,
  });

  @override
  final String id;

  @override
  String get name => id;

  @override
  final AppContentMode contentMode;

  @override
  String baseUrl = 'https://fake.example.com';

  @override
  Map<String, String> get imageHeaders => const {};

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions();

  final Map<String, List<Chapter>> chaptersByUrl;

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async =>
      const [];

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async =>
      const [];

  @override
  Future<Manga> getMangaDetail(String mangaUrl) async => Manga(
        id: '1',
        sourceId: id,
        title: 'Demo',
        url: mangaUrl,
        coverUrl: '',
        contentMode: contentMode,
      );

  @override
  Future<List<Chapter>> getChapterList(String mangaUrl) async =>
      chaptersByUrl[mangaUrl] ?? const [];

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async => const [];
}

void main() {
  group('Background periodic bookshelf update & notification settings', () {
    test('ReaderSettings persists background update fields and respects hideDarkManga', () {
      const defaults = ReaderSettings();
      expect(defaults.backgroundUpdateCheckEnabled, isFalse);
      expect(defaults.backgroundUpdateIntervalHours, 6);
      expect(defaults.backgroundUpdateWifiOnly, isFalse);
      expect(
        defaults.backgroundUpdateModes,
        const [
          AppContentMode.manga,
          AppContentMode.novel,
          AppContentMode.anime,
        ],
      );

      final custom = defaults.copyWith(
        backgroundUpdateCheckEnabled: true,
        backgroundUpdateIntervalHours: 3,
        backgroundUpdateWifiOnly: true,
        backgroundUpdateModes: const [
          AppContentMode.manga,
          AppContentMode.darkManga,
        ],
        hideDarkManga: true,
      );

      final restored = ReaderSettings.fromJson(custom.toJson());
      expect(restored.backgroundUpdateCheckEnabled, isTrue);
      expect(restored.backgroundUpdateIntervalHours, 3);
      expect(restored.backgroundUpdateWifiOnly, isTrue);
      expect(
        restored.backgroundUpdateModes,
        const [AppContentMode.manga, AppContentMode.darkManga],
      );
      // Dark Manga is automatically excluded when hideDarkManga is enabled.
      expect(
        restored.effectiveBackgroundUpdateModes,
        const [AppContentMode.manga],
      );

      // Out-of-range interval hours clamp cleanly into 1..24.
      final clamped = ReaderSettings.fromJson({
        'backgroundUpdateIntervalHours': 999,
      });
      expect(clamped.backgroundUpdateIntervalHours, 24);
    });

    test('BookshelfUpdateNotificationFormatter formats single, multi, and overflow hits in Traditional Chinese', () {
      expect(
        BookshelfUpdateNotificationFormatter.format(const []),
        isNull,
      );

      final single = BookshelfUpdateNotificationFormatter.format(
        const [
          BookshelfUpdateHit(
            mangaId: '1',
            mangaTitle: '一拳超人',
            sourceId: 'manhuaren',
            contentMode: AppContentMode.manga,
            latestChapterTitle: '第291话',
          ),
        ],
        preferTraditionalChinese: true,
      )!;
      expect(single.title, '書架有 1 部作品更新');
      expect(single.body, '《一拳超人》已更新：第291話');
      expect(single.count, 1);

      final multi = BookshelfUpdateNotificationFormatter.format(
        const [
          BookshelfUpdateHit(
            mangaId: '1',
            mangaTitle: '作品A',
            sourceId: 'manhuaren',
            contentMode: AppContentMode.manga,
            latestChapterTitle: '第10話',
          ),
          BookshelfUpdateHit(
            mangaId: '2',
            mangaTitle: '作品B',
            sourceId: 'bilinovel',
            contentMode: AppContentMode.novel,
            latestChapterTitle: '第3卷',
          ),
          BookshelfUpdateHit(
            mangaId: '3',
            mangaTitle: '作品C',
            sourceId: 'girigiri',
            contentMode: AppContentMode.anime,
            latestChapterTitle: '第08集',
          ),
          BookshelfUpdateHit(
            mangaId: '4',
            mangaTitle: '作品D',
            sourceId: 'mangacopy',
            contentMode: AppContentMode.manga,
            latestChapterTitle: '第55話',
          ),
        ],
      )!;
      expect(multi.title, '書架有 4 部作品更新');
      expect(multi.body, contains('《作品A》（第10話）'));
      expect(multi.body, contains('《作品B》（第3卷）'));
      expect(multi.body, contains('《作品C》（第08集）'));
      expect(multi.body, endsWith('等共 4 部作品'));
    });

    test('BookshelfProvider.checkForUpdatesAcrossModes returns hits only for selected modes', () async {
      final today = DateTime.now().toIso8601String().substring(0, 10);
      final storage = MemoryLocalStorageService();
      await storage.init();

      final mangaSource = _FakeModeSource(
        id: 'fake_manga',
        contentMode: AppContentMode.manga,
        chaptersByUrl: {
          'https://fake.example.com/m1': [
            Chapter(id: 'c1', title: '第1話', url: 'u1', index: 0, publishedAt: today),
            Chapter(id: 'c2', title: '第2話', url: 'u2', index: 1, publishedAt: today),
          ],
        },
      );
      final novelSource = _FakeModeSource(
        id: 'fake_novel',
        contentMode: AppContentMode.novel,
        chaptersByUrl: {
          'https://fake.example.com/n1': [
            Chapter(id: 'n1', title: '第1章', url: 'nu1', index: 0, publishedAt: today),
            Chapter(id: 'n2', title: '第2章', url: 'nu2', index: 1, publishedAt: today),
          ],
        },
      );
      final darkSource = _FakeModeSource(
        id: 'fake_dark',
        contentMode: AppContentMode.darkManga,
        chaptersByUrl: {
          'https://fake.example.com/d1': [
            Chapter(id: 'd1', title: 'Ch1', url: 'du1', index: 0, publishedAt: today),
            Chapter(id: 'd2', title: 'Ch2', url: 'du2', index: 1, publishedAt: today),
          ],
        },
      );

      final registry = SourceRegistry()
        ..register(mangaSource)
        ..register(novelSource)
        ..register(darkSource);

      await storage.saveProgress(
        ReadingProgress(
          manga: const Manga(
            id: 'm1',
            sourceId: 'fake_manga',
            title: '測試漫畫',
            url: 'https://fake.example.com/m1',
            coverUrl: '',
            contentMode: AppContentMode.manga,
          ),
          isFavorite: true,
          knownChapterCount: 1,
          latestChapterTitle: '第1話',
          updatedAt: DateTime.now(),
        ),
      );
      await storage.saveProgress(
        ReadingProgress(
          manga: const Manga(
            id: 'n1',
            sourceId: 'fake_novel',
            title: '測試輕小說',
            url: 'https://fake.example.com/n1',
            coverUrl: '',
            contentMode: AppContentMode.novel,
          ),
          isFavorite: true,
          knownChapterCount: 1,
          latestChapterTitle: '第1章',
          updatedAt: DateTime.now(),
        ),
      );
      await storage.saveProgress(
        ReadingProgress(
          manga: const Manga(
            id: 'd1',
            sourceId: 'fake_dark',
            title: '測試暗黑漫',
            url: 'https://fake.example.com/d1',
            coverUrl: '',
            contentMode: AppContentMode.darkManga,
          ),
          isFavorite: true,
          knownChapterCount: 1,
          latestChapterTitle: 'Ch1',
          updatedAt: DateTime.now(),
        ),
      );

      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      final hits = await bookshelf.checkForUpdatesAcrossModes(
        modes: const [AppContentMode.manga, AppContentMode.novel],
        silent: true,
      );
      expect(hits.length, 2);
      expect(hits.map((h) => h.mangaTitle), containsAll(['測試漫畫', '測試輕小說']));
      expect(hits.any((h) => h.contentMode == AppContentMode.darkManga), isFalse);
      expect(bookshelf.lastUpdatedHits.length, 2);
      expect(bookshelf.lastRefreshCheckedCount, 2);
    });

    test('BackgroundUpdateStatus.fromMap & formatRunSummary format diagnostics accurately', () {
      final status = BackgroundUpdateStatus.fromMap({
        'workState': 'ENQUEUED',
        'nextRunAtMs': 1800000000000,
        'lastRunAtMs': 1799990000000,
        'lastStatus': 'ok_notified',
        'lastSummary': '已檢查 25 部，發現 2 部更新',
        'runCount': 4,
        'hasNotificationPermission': true,
        'isBatteryOptimizationIgnored': true,
      });
      expect(status.workState, 'ENQUEUED');
      expect(status.nextRunAt, isNotNull);
      expect(status.lastRunAt, isNotNull);
      expect(status.runCount, 4);
      expect(status.hasNotificationPermission, isTrue);
      expect(status.isBatteryOptimizationIgnored, isTrue);

      expect(
        BackgroundUpdateService.formatRunSummary(
          checkedCount: 25,
          updatedCount: 2,
          failedCount: 0,
        ),
        '已檢查 25 部，發現 2 部更新',
      );
      expect(
        BackgroundUpdateService.formatRunSummary(
          checkedCount: 12,
          updatedCount: 0,
          failedCount: 1,
          isTest: true,
        ),
        '[實測] 已檢查 12 部，皆為最新（1 部連線失敗）',
      );
    });

    test('checkForUpdatesAcrossModes skips completed works and honors maxItems for fast background budget', () async {
      final today = DateTime.now().toIso8601String().substring(0, 10);
      final storage = MemoryLocalStorageService();
      await storage.init();

      final src = _FakeModeSource(
        id: 'fake_budget',
        contentMode: AppContentMode.manga,
        chaptersByUrl: {
          'https://fake.example.com/ongoing1': [
            Chapter(id: 'o1', title: '第1話', url: 'u1', index: 0, publishedAt: today),
            Chapter(id: 'o2', title: '第2話', url: 'u2', index: 1, publishedAt: today),
          ],
          'https://fake.example.com/ongoing2': [
            Chapter(id: 'p1', title: '第1話', url: 'v1', index: 0, publishedAt: today),
            Chapter(id: 'p2', title: '第2話', url: 'v2', index: 1, publishedAt: today),
          ],
          'https://fake.example.com/completed1': [
            Chapter(id: 'c1', title: '第1話', url: 'w1', index: 0, publishedAt: today),
            Chapter(id: 'c2', title: '第2話', url: 'w2', index: 1, publishedAt: today),
          ],
        },
      );
      final registry = SourceRegistry()..register(src);

      await storage.saveProgress(
        ReadingProgress(
          manga: const Manga(
            id: 'o1',
            sourceId: 'fake_budget',
            title: '連載中A',
            url: 'https://fake.example.com/ongoing1',
            coverUrl: '',
            status: '連載中',
          ),
          isFavorite: true,
          knownChapterCount: 1,
          latestChapterTitle: '第1話',
          updatedAt: DateTime.now(),
        ),
      );
      await storage.saveProgress(
        ReadingProgress(
          manga: const Manga(
            id: 'o2',
            sourceId: 'fake_budget',
            title: '連載中B',
            url: 'https://fake.example.com/ongoing2',
            coverUrl: '',
            status: '連載中',
          ),
          isFavorite: true,
          knownChapterCount: 1,
          latestChapterTitle: '第1話',
          updatedAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
      );
      await storage.saveProgress(
        ReadingProgress(
          manga: const Manga(
            id: 'c1',
            sourceId: 'fake_budget',
            title: '已完結舊作',
            url: 'https://fake.example.com/completed1',
            coverUrl: '',
            status: '已完結',
          ),
          isFavorite: true,
          knownChapterCount: 1,
          latestChapterTitle: '第1話',
          updatedAt: DateTime.now(),
        ),
      );

      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      final hits = await bookshelf.checkForUpdatesAcrossModes(
        modes: const [AppContentMode.manga],
        skipCompleted: true,
        maxItems: 1,
        maxWallTime: const Duration(seconds: 10),
        itemTimeout: const Duration(seconds: 6),
      );
      expect(bookshelf.lastRefreshCheckedCount, 1);
      expect(hits.length, 1);
      expect(hits.first.mangaTitle, '連載中A');
    });

    testWidgets('Bookshelf bell icon opens background update settings sheet and toggles interval', (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry();
      final settingsProvider = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final bookshelfProvider = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settingsProvider),
            ChangeNotifierProvider.value(value: bookshelfProvider),
          ],
          child: const MaterialApp(
            home: BookshelfScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap the notification bell button on Bookshelf AppBar.
      final bellBtn = find.byKey(const ValueKey('bookshelf_bg_notify_button'));
      expect(bellBtn, findsOneWidget);
      await tester.tap(bellBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('background_update_settings_card')), findsOneWidget);
      expect(settingsProvider.settings.backgroundUpdateCheckEnabled, isFalse);

      // Enable periodic background update check.
      await tester.tap(find.byKey(const ValueKey('settings_bg_update_switch')));
      await tester.pumpAndSettle();
      expect(settingsProvider.settings.backgroundUpdateCheckEnabled, isTrue);

      // Select 3-hour interval chip.
      expect(find.text('每 3 小時'), findsOneWidget);
      await tester.tap(find.text('每 3 小時'));
      await tester.pumpAndSettle();
      expect(settingsProvider.settings.backgroundUpdateIntervalHours, 3);
    });
  });
}
