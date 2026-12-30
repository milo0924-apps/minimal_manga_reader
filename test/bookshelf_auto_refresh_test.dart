import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/app.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/manga_page.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/models/reading_progress.dart';
import 'package:minimal_manga_reader/models/source_browse.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/manga_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

class _ScriptedSource extends MangaSource {
  _ScriptedSource({
    required this.sourceId,
    required this.chaptersByUrl,
    this.delay = Duration.zero,
    this.hangForever = false,
    this.detailDate,
  });

  final String sourceId;
  final Map<String, List<Chapter>> chaptersByUrl;
  final Duration delay;
  final bool hangForever;
  final String? detailDate;
  int chapterFetchCount = 0;

  @override
  String get id => sourceId;

  @override
  String get name => sourceId;

  @override
  String baseUrl = 'https://example.com';

  @override
  Map<String, String> get imageHeaders => const {};

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions();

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
  Future<Manga> getMangaDetail(String url) async => Manga(
        id: 'd1',
        sourceId: sourceId,
        title: 'Detail',
        url: url,
        coverUrl: '',
        lastUpdatedAt: detailDate,
      );

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    chapterFetchCount++;
    if (hangForever) {
      await Completer<void>().future;
    }
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    return chaptersByUrl[url] ?? const [];
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async => const [];
}

void main() {
  group('BookshelfProvider fast parallel refresh & accurate detection', () {
    test(
        'detects newly inserted serial chapter BEFORE trailing volume/extra chapters accurately',
        () async {
      final storage = MemoryLocalStorageService();
      await storage.init();

      final today = DateTime.now();
      final todayStr =
          '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

      const manga = Manga(
        id: 'm_mixed',
        sourceId: 'src_fast',
        title: '混合分組測試',
        url: 'https://example.com/m_mixed',
        coverUrl: '',
      );

      // Previously had 第99話, 第100話, 第01卷, 番外1 (4 items total).
      await storage.saveProgress(
        ReadingProgress(
          manga: manga,
          isFavorite: true,
          knownChapterCount: 4,
          latestChapterTitle: '第100話',
          latestChapterDate: todayStr,
          updatedAt: today.subtract(const Duration(days: 1)),
        ),
      );

      // Now 第101話 is inserted into the serial section BEFORE 第01卷 & 番外1!
      final src = _ScriptedSource(
        sourceId: 'src_fast',
        chaptersByUrl: {
          manga.url: [
            const Chapter(
              id: 'ch_99',
              title: '第99話',
              url: 'https://example.com/99',
              index: 0,
            ),
            const Chapter(
              id: 'ch_100',
              title: '第100話',
              url: 'https://example.com/100',
              index: 1,
            ),
            Chapter(
              id: 'ch_101',
              title: '第101話',
              url: 'https://example.com/101',
              index: 2,
              publishedAt: todayStr,
            ),
            const Chapter(
              id: 'vol_1',
              title: '[單行本] 第01卷',
              url: 'https://example.com/v1',
              index: 3,
              group: '單行本',
            ),
            const Chapter(
              id: 'ex_1',
              title: '番外1',
              url: 'https://example.com/ex1',
              index: 4,
            ),
          ],
        },
      );

      final registry = SourceRegistry()..register(src);
      final provider = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      final found = await provider.checkForUpdates(
        contentMode: AppContentMode.manga,
      );
      expect(found, 1);
      final updated = provider.getProgress(manga)!;
      expect(updated.hasNewChapters, isTrue);
      expect(updated.latestChapterTitle, '第101話');
      // Must highlight ch_101 (NOT trailing ex_1)!
      expect(updated.newChapterIds, contains('ch_101'));
      expect(updated.newChapterIds, isNot(contains('ex_1')));
    });

    test(
        'detects update when latestChapterTitle changes even if total chapter count stays equal',
        () async {
      final storage = MemoryLocalStorageService();
      await storage.init();

      final today = DateTime.now();
      final todayStr =
          '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

      const manga = Manga(
        id: 'm_equal',
        sourceId: 'src_equal',
        title: '同數量更新測試',
        url: 'https://example.com/m_equal',
        coverUrl: '',
      );

      await storage.saveProgress(
        ReadingProgress(
          manga: manga,
          isFavorite: true,
          knownChapterCount: 2,
          latestChapterTitle: '第10話',
          latestChapterDate: todayStr,
          updatedAt: today.subtract(const Duration(days: 1)),
        ),
      );

      final src = _ScriptedSource(
        sourceId: 'src_equal',
        chaptersByUrl: {
          manga.url: [
            const Chapter(
              id: 'c10',
              title: '第10話',
              url: 'https://example.com/10',
              index: 0,
            ),
            Chapter(
              id: 'c11',
              title: '第11話',
              url: 'https://example.com/11',
              index: 1,
              publishedAt: todayStr,
            ),
          ],
        },
      );

      final registry = SourceRegistry()..register(src);
      final provider = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      final found = await provider.checkForUpdates(
        contentMode: AppContentMode.manga,
      );
      expect(found, 1);
      final after = provider.getProgress(manga)!;
      expect(after.hasNewChapters, isTrue);
      expect(after.latestChapterTitle, '第11話');
      expect(after.newChapterIds, ['c11']);
    });

    test(
        'runs independent sources in parallel, isolates hung source via timeout, and reports failed count',
        () async {
      final storage = MemoryLocalStorageService();
      await storage.init();

      final today = DateTime.now();
      final todayStr =
          '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

      const hungManga = Manga(
        id: 'm_hung',
        sourceId: 'src_hung',
        title: '卡住來源作品',
        url: 'https://example.com/hung',
        coverUrl: '',
      );
      const okManga = Manga(
        id: 'm_ok',
        sourceId: 'src_ok',
        title: '正常來源作品',
        url: 'https://example.com/ok',
        coverUrl: '',
      );

      await storage.saveProgress(
        ReadingProgress(
          manga: hungManga,
          isFavorite: true,
          knownChapterCount: 5,
          latestChapterTitle: '第5話',
          updatedAt: today,
        ),
      );
      await storage.saveProgress(
        ReadingProgress(
          manga: okManga,
          isFavorite: true,
          knownChapterCount: 1,
          latestChapterTitle: '第1話',
          latestChapterDate: todayStr,
          updatedAt: today,
        ),
      );

      final hungSrc = _ScriptedSource(
        sourceId: 'src_hung',
        chaptersByUrl: const {},
        hangForever: true,
      );
      final okSrc = _ScriptedSource(
        sourceId: 'src_ok',
        chaptersByUrl: {
          okManga.url: [
            const Chapter(
              id: 'ok1',
              title: '第1話',
              url: 'https://example.com/ok1',
              index: 0,
            ),
            Chapter(
              id: 'ok2',
              title: '第2話',
              url: 'https://example.com/ok2',
              index: 1,
              publishedAt: todayStr,
            ),
          ],
        },
      );

      final registry = SourceRegistry()
        ..register(hungSrc)
        ..register(okSrc);
      final provider = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      final found = await provider.checkForUpdates(
        contentMode: AppContentMode.manga,
        itemTimeout: const Duration(milliseconds: 120),
      );
      expect(found, 1);
      expect(provider.lastRefreshFailedCount, 1);
      expect(provider.lastRefreshMessage, contains('發現 1 部漫畫有新章節'));
      expect(provider.lastRefreshMessage, contains('1 部連線失敗'));
      expect(provider.getProgress(okManga)!.hasNewChapters, isTrue);
      // Hung manga preserves its prior cached metadata untouched.
      expect(provider.getProgress(hungManga)!.latestChapterTitle, '第5話');
    });

    test('ReaderSettings persists autoRefreshBookshelfOnStartup (default true)',
        () {
      const defaults = ReaderSettings();
      expect(defaults.autoRefreshBookshelfOnStartup, isTrue);

      final disabled = defaults.copyWith(autoRefreshBookshelfOnStartup: false);
      final restored = ReaderSettings.fromJson(disabled.toJson());
      expect(restored.autoRefreshBookshelfOnStartup, isFalse);
    });

    testWidgets(
        'HomeScreen automatically checks bookshelf updates on app launch when enabled',
        (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();

      final today = DateTime.now();
      final todayStr =
          '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

      const manga = Manga(
        id: 'm_startup',
        sourceId: 'src_startup',
        title: '啟動自動檢查測試',
        url: 'https://example.com/startup',
        coverUrl: '',
      );
      await storage.saveProgress(
        ReadingProgress(
          manga: manga,
          isFavorite: true,
          knownChapterCount: 1,
          latestChapterTitle: '第1話',
          latestChapterDate: todayStr,
          updatedAt: today.subtract(const Duration(days: 1)),
        ),
      );
      // Disable GitHub update check so only bookshelf auto-refresh runs.
      await storage.saveSettings(
        const ReaderSettings(
          autoCheckUpdateOnStartup: false,
          autoRefreshBookshelfOnStartup: true,
        ),
      );

      final src = _ScriptedSource(
        sourceId: 'src_startup',
        chaptersByUrl: {
          manga.url: [
            const Chapter(
              id: 's1',
              title: '第1話',
              url: 'https://example.com/s1',
              index: 0,
            ),
            Chapter(
              id: 's2',
              title: '第2話',
              url: 'https://example.com/s2',
              index: 1,
              publishedAt: todayStr,
            ),
          ],
        },
      );
      final registry = SourceRegistry()..register(src);

      await tester.pumpWidget(
        MangaReaderApp(
          storage: storage,
          sourceRegistry: registry,
          seedDemoOnLaunch: false,
          checkUpdatesOnLaunch: true,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();

      expect(src.chapterFetchCount, greaterThanOrEqualTo(1));
      expect(find.text('發現 1 部漫畫有新章節'), findsOneWidget);
    });
  });
}
