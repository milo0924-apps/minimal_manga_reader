import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/novel/novel_paginator.dart';
import 'package:minimal_manga_reader/core/text/chinese_converter.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/novel_content.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/screens/novel_reader_screen.dart';
import 'package:provider/provider.dart';

void main() {
  group('Light Novel UX Upgrade (v1.5.9)', () {
    test(
        'ChineseConverter produces natural Traditional Chinese without ambiguous glitches and defaults preferTraditionalChinese to true',
        () {
      expect(const ReaderSettings().preferTraditionalChinese, isTrue);
      expect(const ReaderSettings().novelReadingMode, NovelReadingMode.paged);

      // Must NOT turn 了->瞭, 面->麵, 回->迴, 只->隻, 卷->捲!
      final trad = ChineseConverter.toTraditional(
        '第一卷 他走了回家，面前只有轻松的头发和面包，发现关系没问题。',
      );
      expect(trad, contains('第一卷'));
      expect(trad, contains('他走了回家'));
      expect(trad, contains('面前只有輕鬆的頭髮和麵包'));
      expect(trad, contains('發現關係沒問題'));

      // 1-tap script conversion helper switches cleanly between 繁體 and 簡體.
      final simp = ChineseConverter.convert(trad, preferTraditional: false);
      expect(simp, contains('发现关系没问题'));
    });

    test(
        'NovelPaginator paginates long text into multiple pages and extracts concise episode badges',
        () {
      expect(
        NovelPaginator.extractEpisodeBadge(
          '第一卷 轉生後成為最弱史萊姆卻在異世界開掛無雙的故事',
        ),
        '第一卷',
      );
      expect(
        NovelPaginator.extractEpisodeBadge('第12話 決戰前夜的秘密約定'),
        '第12話',
      );
      expect(
        NovelPaginator.extractEpisodeBadge('序章 命運的邂逅'),
        '序章',
      );
      expect(
        NovelPaginator.extractEpisodeBadge('Vol.3 盛夏的王國祭典'),
        'Vol.3',
      );

      final longBody = List.generate(
        40,
        (i) => '這是第 ${i + 1} 段輕小說測試內文，用來確認翻頁模式能夠精準依照螢幕高度與字級切分頁面，不會截斷文字。',
      ).join('\n\n');

      final pages = NovelPaginator.paginate(
        bodyText: longBody,
        textStyle: const TextStyle(fontSize: 18, height: 1.75),
        maxWidth: 340,
        maxHeight: 520,
      );
      expect(pages.length, greaterThan(1));
      expect(pages.first.isFirstPageOfSection, isTrue);
      expect(pages.last.isFirstPageOfSection, isFalse);
      // Concatenated pages preserve the full text content.
      final joined = pages.map((p) => p.text).join('\n');
      expect(joined, contains('第 1 段'));
      expect(joined, contains('第 40 段'));
    });

    testWidgets(
        'NovelReaderScreen defaults to Paged + Traditional Chinese, opens settings on center tap, and toggles 繁/簡 & 翻頁/條頁',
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
        id: 'n1',
        sourceId: 'bilinovel',
        title: '关于我转生变成史莱姆这档事',
        url: 'https://www.bilinovel.com/novel/1.html',
        coverUrl: '',
        contentMode: AppContentMode.novel,
      );
      const chapters = [
        Chapter(
          id: 'v1',
          title: '第一卷 异世界冒险的开始与奇妙相遇',
          url: 'https://www.bilinovel.com/novel/1/1.html',
          index: 0,
        ),
      ];
      final content = NovelChapterContent(
        title: '第一卷 异世界冒险的开始与奇妙相遇',
        sections: [
          NovelSection(
            title: '第一章 命运的邂逅',
            text: List.generate(
              16,
              (i) => '这是第 ${i + 1} 段测试内容，发现关系非常轻松，没有问题。',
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

      // 1. Defaults to Paged mode (翻頁) and displays auto-converted Traditional Chinese!
      expect(find.byKey(const ValueKey('novel_paged_surface')), findsOneWidget);
      expect(find.textContaining('發現關係非常輕鬆'), findsWidgets);
      expect(find.byKey(const ValueKey('novel_reader_top_hud')), findsNothing);

      // 2. Tapping center of page reliably opens HUD settings (no SelectableText swallow!).
      await tester.tap(find.byKey(const ValueKey('novel_paged_surface')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('novel_reader_top_hud')), findsOneWidget);
      expect(find.byKey(const ValueKey('novel_reader_bottom_hud')), findsOneWidget);

      // 3. 1-tap 繁體 -> 簡體 button immediately converts displayed text.
      await tester.tap(find.byKey(const ValueKey('novel_reader_script_toggle_btn')));
      await tester.pumpAndSettle();
      expect(settings.settings.preferTraditionalChinese, isFalse);
      expect(find.textContaining('发现关系非常轻松'), findsWidgets);

      // 4. 1-tap switch from 翻頁模式 -> 條頁拉動.
      await tester.tap(find.byKey(const ValueKey('novel_mode_scroll_btn')));
      await tester.pumpAndSettle();
      expect(settings.settings.novelReadingMode, NovelReadingMode.scroll);
      expect(find.byKey(const ValueKey('novel_scroll_surface')), findsOneWidget);
    });

    testWidgets(
        'NovelReaderScreen hides chapter slider & prev/next volume, moves 章節 to bottom, and opens 頁數/光暗/底色/字型 on-demand from top icons',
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
        id: 'n2',
        sourceId: 'copynovel',
        title: '測試輕小說多節整卷',
        url: 'https://www.mangacopy.com/book/n2',
        coverUrl: '',
        contentMode: AppContentMode.novel,
      );
      const chapters = [
        Chapter(
          id: 'v1',
          title: '第一卷 起始',
          url: 'https://www.mangacopy.com/book/n2/v1',
          index: 0,
        ),
        Chapter(
          id: 'v2',
          title: '第二卷 續章',
          url: 'https://www.mangacopy.com/book/n2/v2',
          index: 1,
        ),
      ];
      final content = NovelChapterContent(
        title: '第一卷 起始',
        sections: [
          NovelSection(
            title: '序章',
            text: List.generate(
              18,
              (i) => '序章第 ${i + 1} 段測試內容，用來確認單節與整卷總頁數切換。',
            ).join('\n\n'),
          ),
          NovelSection(
            title: '第一章',
            text: List.generate(
              18,
              (i) => '第一章第 ${i + 1} 段測試內容，用來累計整卷的總頁數。',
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

      // Open HUD
      await tester.tap(find.byKey(const ValueKey('novel_paged_surface')));
      await tester.pumpAndSettle();

      // 1. Prev/Next volume buttons & chapter slider are hidden; bottom 章節 button exists.
      expect(find.text('上一卷'), findsNothing);
      expect(find.text('下一卷'), findsNothing);
      expect(find.byKey(const ValueKey('novel_bottom_chapters_btn')), findsOneWidget);
      expect(find.descendant(
        of: find.byKey(const ValueKey('novel_bottom_chapters_btn')),
        matching: find.text('章節'),
      ), findsOneWidget);
      // Only 1 slider (page slider) is visible; chapter slider is removed.
      expect(find.byType(Slider), findsOneWidget);

      // 2. All 4 top setting sub-panels are collapsed until their top icon is tapped.
      expect(find.byKey(const ValueKey('novel_panel_pages')), findsNothing);
      expect(find.byKey(const ValueKey('novel_panel_brightness')), findsNothing);
      expect(find.byKey(const ValueKey('novel_panel_theme')), findsNothing);
      expect(find.byKey(const ValueKey('novel_panel_typography')), findsNothing);

      // 3. Tap top 頁數 icon -> switch to 整卷總頁數.
      await tester.tap(find.byKey(const ValueKey('novel_hud_pages_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('novel_panel_pages')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('novel_pages_mode_volume_btn')));
      await tester.pumpAndSettle();
      expect(settings.settings.novelShowVolumeTotalPages, isTrue);
      expect(find.text('整卷頁數'), findsWidgets);

      // 4. Tap top 光暗 / 底色 / 字型 icons to open each dedicated setting panel on demand.
      await tester.tap(find.byKey(const ValueKey('novel_hud_brightness_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('novel_panel_brightness')), findsOneWidget);
      expect(find.byKey(const ValueKey('novel_panel_pages')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('novel_hud_theme_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('novel_panel_theme')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('novel_hud_typography_btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('novel_panel_typography')), findsOneWidget);
    });
  });
}
