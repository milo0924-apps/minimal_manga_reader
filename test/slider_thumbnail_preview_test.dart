import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/manga_page.dart';
import 'package:minimal_manga_reader/models/novel_content.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/download_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/download_service.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/screens/novel_reader_screen.dart';
import 'package:minimal_manga_reader/ui/screens/reader_screen.dart';
import 'package:provider/provider.dart';

void main() {
  group('Page Slider Floating Thumbnail Preview (Zero-Lag Scrubbing)', () {
    testWidgets(
        'ReaderScreen shows thumbnail preview card while dragging page slider and only jumps on release',
        (tester) async {
      final storage = MemoryLocalStorageService();
      final registry = SourceRegistry();
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      await settings.setReadingMode(ReadingMode.manga);
      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final downloads = DownloadProvider(
        downloadService: MemoryDownloadService(),
        sourceRegistry: registry,
      );

      const manga = Manga(
        id: 'm_preview',
        sourceId: 'mock',
        title: '縮圖預覽測試漫畫',
        url: 'https://example.com/m_preview',
        coverUrl: '',
      );
      const chapters = [
        Chapter(
          id: 'ch1',
          title: '第1話',
          url: 'https://example.com/m_preview/1',
          index: 0,
        ),
      ];
      final pages = List<MangaPage>.generate(
        20,
        (i) => MangaPage(
          index: i,
          imageUrl: 'https://example.com/p${i + 1}.jpg',
          headers: const {},
        ),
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
              initialChapterIndex: 0,
              preloadedPages: pages,
              saveProgress: false,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      // Open overlay by tapping center of screen (wait past kDoubleTapTimeout + AnimatedSlide).
      final center = tester.getCenter(find.byType(ReaderScreen));
      await tester.tapAt(center);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 300));

      final sliderFinder = find.byKey(const ValueKey('reader_page_slider'));
      expect(sliderFinder, findsOneWidget);
      expect(
        find.byKey(const ValueKey('reader_slider_preview_card')),
        findsNothing,
      );

      // Start dragging slider without releasing: preview card appears immediately
      // while the underlying PageView stays on page 1 until release!
      final sliderRect = tester.getRect(sliderFinder);
      final start = Offset(sliderRect.left + 12, sliderRect.center.dy);
      final dragTarget = Offset(sliderRect.right - 20, sliderRect.center.dy);
      final gesture = await tester.startGesture(start);
      await gesture.moveTo(dragTarget);
      await tester.pump(const Duration(milliseconds: 120));

      expect(
        find.byKey(const ValueKey('reader_slider_preview_card')),
        findsOneWidget,
      );
      expect(find.text('放開手指跳轉至此頁'), findsOneWidget);

      // Release finger -> preview card disappears and reader commits jump.
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const ValueKey('reader_slider_preview_card')),
        findsNothing,
      );
      final sliderWidget = tester.widget<Slider>(sliderFinder);
      expect(sliderWidget.value, greaterThan(10));
    });

    testWidgets(
        'NovelReaderScreen shows floating page preview while dragging page slider and only jumps on release',
        (tester) async {
      final storage = MemoryLocalStorageService();
      final registry = SourceRegistry();
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      const novel = Manga(
        id: 'n_preview',
        sourceId: 'bilinovel',
        title: '輕小說預覽測試',
        url: 'https://www.bilinovel.com/novel/99.html',
        coverUrl: '',
        contentMode: AppContentMode.novel,
      );
      const chapters = [
        Chapter(
          id: 'v1',
          title: '第一卷',
          url: 'https://www.bilinovel.com/novel/99/1.html',
          index: 0,
        ),
      ];
      final content = NovelChapterContent(
        title: '第一卷',
        sections: [
          NovelSection(
            title: '第一章 測試預覽',
            text: List.generate(
              45,
              (i) => '這是第 ${i + 1} 段測試文字，用來產生多頁內容並驗證拖曳頁數拉條時先顯示預覽卡、放開才真正跳頁。',
            ).join('\n\n'),
          ),
        ],
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<BookshelfProvider>.value(value: bookshelf),
          ],
          child: MaterialApp(
            home: NovelReaderScreen(
              manga: novel,
              chapters: chapters,
              initialChapterIndex: 0,
              preloadedContent: content,
              saveProgress: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tap center to open HUD.
      await tester.tap(find.byKey(const ValueKey('novel_paged_surface')));
      await tester.pumpAndSettle();

      final sliderFinder =
          find.byKey(const ValueKey('novel_reader_page_slider'));
      expect(sliderFinder, findsOneWidget);
      expect(
        find.byKey(const ValueKey('novel_slider_preview_card')),
        findsNothing,
      );

      final rect = tester.getRect(sliderFinder);
      final gesture =
          await tester.startGesture(Offset(rect.left + 12, rect.center.dy));
      await gesture.moveTo(Offset(rect.right - 20, rect.center.dy));
      await tester.pump(const Duration(milliseconds: 80));

      expect(
        find.byKey(const ValueKey('novel_slider_preview_card')),
        findsOneWidget,
      );
      expect(find.text('放開跳轉'), findsOneWidget);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('novel_slider_preview_card')),
        findsNothing,
      );
      final sliderWidget = tester.widget<Slider>(sliderFinder);
      expect(sliderWidget.value, greaterThan(0));
    });
  });
}
