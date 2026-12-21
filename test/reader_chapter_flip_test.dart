import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/manga_page.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/download_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/download_service.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/manga_source.dart';
import 'package:minimal_manga_reader/sources/mock_manga_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/screens/reader_screen.dart';
import 'package:provider/provider.dart';

class _TwoChapterFakeSource extends MockMangaSource {
  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final prefix = chapterUrl.endsWith('/ch1') ? 'c1' : 'c2';
    return List<MangaPage>.generate(
      3,
      (i) => MangaPage(
        index: i,
        imageUrl: '',
        localFilePath: '$prefix/p${i + 1}.jpg',
      ),
    );
  }
}

class _TwoChapterWebUrlFakeSource extends MockMangaSource {
  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async {
    final prefix = chapterUrl.endsWith('/ch1') ? 'c1' : 'c2';
    return List<MangaPage>.generate(
      3,
      (i) => MangaPage(
        index: i,
        imageUrl: 'https://fake.example.com/$prefix/p${i + 1}.jpg',
      ),
    );
  }
}

class _FakeFlipRegistry extends SourceRegistry {
  _FakeFlipRegistry(this._fake) : super(initialSourceId: 'mock');

  final MangaSource _fake;

  @override
  MangaSource resolve(String? sourceId) => _fake;
}

void main() {
  group('ReaderScreen swipe & flip chapter transitions', () {
    const manga = Manga(
      id: 'm1',
      sourceId: 'mock',
      title: '翻頁換話測試',
      url: 'https://fake.example.com/m1',
      coverUrl: '',
    );
    const chapters = [
      Chapter(
        id: 'ch1',
        title: '第1話',
        url: 'https://fake.example.com/m1/ch1',
        index: 0,
      ),
      Chapter(
        id: 'ch2',
        title: '第2話',
        url: 'https://fake.example.com/m1/ch2',
        index: 1,
      ),
    ];

    Future<void> pumpReader(
      WidgetTester tester, {
      required int initialChapterIndex,
      required int initialPageIndex,
    }) async {
      final storage = MemoryLocalStorageService();
      final registry = _FakeFlipRegistry(_TwoChapterFakeSource());
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      await settings.setReadingMode(ReadingMode.manga);
      await settings.setRightToLeft(true);
      await settings.setPrefetchAheadCount(0);

      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final downloads = DownloadProvider(
        downloadService: MemoryDownloadService(),
        sourceRegistry: registry,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<BookshelfProvider>.value(value: bookshelf),
            ChangeNotifierProvider<DownloadProvider>.value(value: downloads),
          ],
          child: MaterialApp(
            home: ReaderScreen(
              manga: manga,
              chapters: chapters,
              initialChapterIndex: initialChapterIndex,
              initialPageIndex: initialPageIndex,
              saveProgress: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
        'Swiping past last page of Chapter 1 advances to Chapter 2 Page 1, and swiping back from Chapter 2 Page 1 lands on Chapter 1 LAST page (3/3)',
        (tester) async {
      // Start on Chapter 1, last page (index 2 => "3 / 3").
      await pumpReader(tester, initialChapterIndex: 0, initialPageIndex: 2);
      expect(find.text('3 / 3'), findsOneWidget);

      // In RTL Manga mode (reverse: true), dragging RIGHT (dx > 0) advances forward.
      final center = tester.getCenter(find.byType(ReaderScreen));
      await tester.dragFrom(center, const Offset(220, 0));
      await tester.pumpAndSettle();

      // Should now be on Chapter 2, Page 1 / 3!
      expect(find.text('1 / 3'), findsOneWidget);

      // Open overlay briefly to confirm we are on 第2話, then close it.
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('第2話'), findsOneWidget);
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      // Now swipe backward (in RTL, dragging LEFT dx < 0 goes to previous page).
      await tester.dragFrom(center, const Offset(-220, 0));
      await tester.pumpAndSettle();

      // MUST land on Chapter 1's LAST page ("3 / 3"), NOT "1 / 3"!
      expect(find.text('3 / 3'), findsOneWidget);
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('第1話'), findsOneWidget);
    });

    testWidgets(
        'Keyboard & side-tap flip back from Chapter 2 Page 1 lands on Chapter 1 LAST page (3/3), and keyboard flip forward from Chapter 1 Page 3 advances to Chapter 2 Page 1',
        (tester) async {
      await pumpReader(tester, initialChapterIndex: 1, initialPageIndex: 0);
      expect(find.text('1 / 3'), findsOneWidget);

      // In RTL, ArrowRight goes to previous page -> Chapter 1 LAST page (3 / 3)!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);

      // In RTL, ArrowLeft goes to next page -> Chapter 2 Page 1 (1 / 3)!
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(find.text('1 / 3'), findsOneWidget);

      // In RTL, tapping right edge (> 70% width) flips backward -> Chapter 1 LAST page (3 / 3)!
      final size = tester.getSize(find.byType(ReaderScreen));
      await tester.tapAt(Offset(size.width * 0.88, size.height * 0.5));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('3 / 3'), findsOneWidget);
    });

    testWidgets(
        'Last-page SnackBar automatically dismisses when exiting ReaderScreen',
        (tester) async {
      final storage = MemoryLocalStorageService();
      final registry = _FakeFlipRegistry(_TwoChapterFakeSource());
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      await settings.setReadingMode(ReadingMode.manga);
      await settings.setRightToLeft(true);
      await settings.setPrefetchAheadCount(0);

      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final downloads = DownloadProvider(
        downloadService: MemoryDownloadService(),
        sourceRegistry: registry,
      );

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<BookshelfProvider>.value(value: bookshelf),
            ChangeNotifierProvider<DownloadProvider>.value(value: downloads),
          ],
          child: MaterialApp(
            navigatorKey: navKey,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const ValueKey('open_reader_last_ch'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const ReaderScreen(
                            manga: manga,
                            chapters: chapters,
                            initialChapterIndex: 1, // Last chapter
                            initialPageIndex: 2, // Last page
                            saveProgress: false,
                          ),
                        ),
                      );
                    },
                    child: const Text('DETAIL_SCREEN'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open last chapter at last page and flip forward to trigger last-page prompt.
      await tester.tap(find.byKey(const ValueKey('open_reader_last_ch')));
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        find.byKey(const ValueKey('reader_last_page_snackbar')),
        findsOneWidget,
      );

      // Exit ReaderScreen -> last-page SnackBar MUST automatically disappear!
      navKey.currentState!.pop();
      await tester.pumpAndSettle();

      expect(find.text('DETAIL_SCREEN'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reader_last_page_snackbar')),
        findsNothing,
      );
    });

    testWidgets(
        'Webtoon mode resets scroll offset to top (Page 1) when advancing from near-bottom of Chapter 1 to Chapter 2',
        (tester) async {
      final storage = MemoryLocalStorageService();
      final registry = _FakeFlipRegistry(_TwoChapterWebUrlFakeSource());
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      await settings.setReadingMode(ReadingMode.webtoon);
      await settings.setPrefetchAheadCount(0);
      await settings.setPrefetchNextChapter(false);

      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final downloads = DownloadProvider(
        downloadService: MemoryDownloadService(),
        sourceRegistry: registry,
      );

      // Use a realistic mobile viewport so 3 x 460px page placeholders + footer overflow vertically.
      tester.view.physicalSize = const Size(400, 500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<BookshelfProvider>.value(value: bookshelf),
            ChangeNotifierProvider<DownloadProvider>.value(value: downloads),
          ],
          child: const MaterialApp(
            home: ReaderScreen(
              manga: manga,
              chapters: chapters,
              initialChapterIndex: 0,
              initialPageIndex: 0,
              saveProgress: false,
            ),
          ),
        ),
      );
      // Use bounded pumps because MangaPageImage placeholders contain repeating spinners.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Scroll Chapter 1 ListView down near the bottom.
      final ch1ListFinder = find.byKey(const ValueKey('webtoon_list_ch1'));
      expect(ch1ListFinder, findsOneWidget);
      final ch1List = tester.widget<ListView>(ch1ListFinder);
      final ch1Controller = ch1List.controller!;
      expect(ch1Controller.keepScrollOffset, isFalse);
      expect(ch1Controller.position.maxScrollExtent, greaterThan(400));
      ch1Controller.jumpTo(ch1Controller.position.maxScrollExtent);
      await tester.pump();
      expect(ch1Controller.position.pixels, greaterThan(400));

      // Tap the "閱讀下一話" button in the chapter-end footer.
      final nextChapterBtn = find.widgetWithText(FilledButton, '閱讀下一話');
      expect(nextChapterBtn, findsOneWidget);
      await tester.ensureVisible(nextChapterBtn);
      await tester.pump();
      await tester.tap(nextChapterBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      // Chapter 2 ListView must mount freshly with a new ScrollController at offset 0.0 (Page 1 / 3),
      // NOT inherit Chapter 1's bottom scroll offset or fling momentum.
      final ch2ListFinder = find.byKey(const ValueKey('webtoon_list_ch2'));
      expect(ch2ListFinder, findsOneWidget);
      final ch2List = tester.widget<ListView>(ch2ListFinder);
      expect(ch2List.controller, isNot(same(ch1Controller)));
      expect(ch2List.controller!.keepScrollOffset, isFalse);
      expect(ch2List.controller!.position.pixels, 0.0);
      expect(find.text('1 / 3'), findsOneWidget);
    });
  });
}
