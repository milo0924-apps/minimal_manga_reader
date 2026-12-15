import 'dart:convert';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/app.dart';
import 'package:minimal_manga_reader/core/web/web_image_extractor.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/copynovel_source.dart';
import 'package:minimal_manga_reader/sources/manhuagui_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

void main() {
  group('Manhuagui mirror fallback helper', () {
    test('swaps between www.manhuagui.com and tw.manhuagui.com cleanly', () {
      expect(
        ManhuaguiSource.alternateMirrorUrl(
          'https://www.manhuagui.com/list/view_p2.html',
        ),
        'https://tw.manhuagui.com/list/view_p2.html',
      );
      expect(
        ManhuaguiSource.alternateMirrorUrl(
          'https://tw.manhuagui.com/list/view_p3.html',
        ),
        'https://www.manhuagui.com/list/view_p3.html',
      );
      expect(
        ManhuaguiSource.alternateMirrorUrl('https://custom.example.com/list/'),
        isNull,
      );
    });
  });

  group('CopyNovelSource offline parsing & GBK/UTF-8 decoding', () {
    test('decodes both UTF-8 and GBK volume bytes cleanly', () {
      const sample = '第一卷 序章\n魯迪烏斯醒來後發現自己身處異世界。';
      final utf8Bytes = utf8.encode(sample);
      expect(
        CopyNovelSource.decodeVolumeBytes(utf8Bytes, 'UTF-8'),
        sample,
      );

      final gbkBytes = gbk.encode('第一卷 序章\n欢迎来到实力至上主义的教室');
      expect(
        CopyNovelSource.decodeVolumeBytes(gbkBytes, 'GBK'),
        '第一卷 序章\n欢迎来到实力至上主义的教室',
      );
    });

    test('splits volume contents into text sections and inline illustrations', () {
      const rawText = 'header\n'
          '序章第一行\n'
          '序章第二行\n'
          '第一章第一行\n'
          '第一章第二行\n';

      final sections = CopyNovelSource.buildVolumeSections(
        rawText: rawText,
        contents: const [
          {
            'name': '插圖 01',
            'content_type': 2,
            'content': 'https://s3.mangafunb.fun/book/demo/imgs/01.jpg',
          },
          {
            'name': '序章',
            'content_type': 1,
            'start_lines': 1,
            'end_lines': 3,
          },
          {
            'name': '第一章',
            'content_type': 1,
            'start_lines': 3,
            'end_lines': 5,
          },
        ],
      );

      expect(sections.length, 3);
      expect(sections[0].isImage, isTrue);
      expect(
        sections[0].imageUrl,
        'https://s3.mangafunb.fun/book/demo/imgs/01.jpg',
      );
      expect(sections[1].title, '序章');
      expect(sections[1].text, '序章第一行\n\n序章第二行');
      expect(sections[2].title, '第一章');
      expect(sections[2].text, '第一章第一行\n\n第一章第二行');
    });

    test('extracts book pathWord and volumeId from URLs', () {
      expect(
        CopyNovelSource.extractPathWord(
          'https://www.mangacopy.com/book/wuzhizhuansheng',
        ),
        'wuzhizhuansheng',
      );
      final ids = CopyNovelSource.extractVolumeIds(
        'https://www.mangacopy.com/book/wuzhizhuansheng/volume/3792',
      );
      expect(ids.pathWord, 'wuzhizhuansheng');
      expect(ids.volumeId, '3792');
    });
  });

  group('WebView novel text extraction parser', () {
    test('parses rendered novel paragraphs and filters tiny/ad images', () {
      final rawJson = jsonEncode({
        'title': '第一卷 序章',
        'url': 'https://www.wenku8.net/novel/1/1234/5678.htm',
        'userAgent': 'TestUA',
        'cookie': 'sid=1',
        'text': '　　第一段正文內容。\r\n\r\n　　第二段正文內容。',
        'images': [
          'https://pic.wenku8.com/pictures/1/1234/001.jpg',
          'https://pic.wenku8.com/logo.svg',
        ],
      });
      final result = WebImageExtractor.parseNovelExtractionResult(rawJson);
      expect(result.title, '第一卷 序章');
      expect(result.content.sections.length, 2);
      expect(result.content.sections[0].text, '第一段正文內容。\n\n第二段正文內容。');
      expect(result.content.sections[1].isImage, isTrue);
      expect(
        result.content.sections[1].imageUrl,
        'https://pic.wenku8.com/pictures/1/1234/001.jpg',
      );
    });
  });

  group('Light Novel Mode separation across Bookshelf, History & Sources', () {
    test('isolates manga vs novel favorites, history, and active source', () async {
      final storage = MemoryLocalStorageService();
      final registry = SourceRegistry(
        initialSourceId: 'mock',
        initialNovelSourceId: 'mock_novel',
      );
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      const manga = Manga(
        id: 'm1',
        sourceId: 'mock',
        title: '測試漫畫A',
        url: 'https://example.com/m1',
        coverUrl: 'https://example.com/m1.jpg',
        isNovel: false,
      );
      const novel = Manga(
        id: 'n1',
        sourceId: 'mock_novel',
        title: '測試輕小說B',
        url: 'https://example.com/n1',
        coverUrl: 'https://example.com/n1.jpg',
        isNovel: true,
      );

      await bookshelf.toggleFavorite(manga);
      await bookshelf.toggleFavorite(novel);
      await bookshelf.updateReadingProgress(
        manga: manga,
        chapter: const Chapter(
          id: 'c1',
          title: '第1話',
          url: 'https://example.com/m1/c1',
          index: 0,
        ),
        pageIndex: 2,
        totalPages: 10,
      );
      await bookshelf.updateReadingProgress(
        manga: novel,
        chapter: const Chapter(
          id: 'v1',
          title: '第1卷',
          url: 'https://example.com/n1/v1',
          index: 0,
        ),
        pageIndex: 1,
        totalPages: 5,
      );

      expect(bookshelf.favoritesForMode(isNovelMode: false).length, 1);
      expect(bookshelf.favoritesForMode(isNovelMode: false).first.manga.id, 'm1');
      expect(bookshelf.favoritesForMode(isNovelMode: true).length, 1);
      expect(bookshelf.favoritesForMode(isNovelMode: true).first.manga.id, 'n1');

      expect(bookshelf.readingHistoryForMode(isNovelMode: false).length, 1);
      expect(bookshelf.readingHistoryForMode(isNovelMode: true).length, 1);

      // Switching mode updates activeSource automatically to novel source
      expect(settings.isNovelMode, isFalse);
      expect(settings.activeSource.isNovelSource, isFalse);

      await settings.toggleContentMode();
      expect(settings.isNovelMode, isTrue);
      expect(settings.activeSource.isNovelSource, isTrue);
      expect(settings.sourcesForCurrentMode.every((s) => s.isNovelSource), isTrue);

      // Clearing novel history preserves manga history
      await bookshelf.clearReadingHistory(isNovelMode: true);
      expect(bookshelf.readingHistoryForMode(isNovelMode: true), isEmpty);
      expect(bookshelf.readingHistoryForMode(isNovelMode: false).length, 1);
    });

    testWidgets('one-tap Light Novel toggle button on Bookshelf switches Bookshelf, History & Search',
        (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.saveSettings(
        const ReaderSettings(
          activeSourceId: 'mock',
          activeNovelSourceId: 'mock_novel',
        ),
      );
      final registry = SourceRegistry(
        initialSourceId: 'mock',
        initialNovelSourceId: 'mock_novel',
      );

      await tester.pumpWidget(
        MangaReaderApp(
          storage: storage,
          sourceRegistry: registry,
          seedDemoOnLaunch: false,
        ),
      );
      await tester.pumpAndSettle();

      // Initially in Manga mode
      expect(find.text('我的書架'), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_mode_toggle_btn')), findsOneWidget);

      // Tap the 輕小說 button on Bookshelf
      await tester.tap(find.byKey(const ValueKey('bookshelf_mode_toggle_btn')));
      await tester.pumpAndSettle();

      expect(find.text('輕小說書架'), findsOneWidget);
      expect(find.text('切回漫畫'), findsOneWidget);
      expect(find.text('小說歷史'), findsOneWidget);
      expect(find.text('搜小說'), findsOneWidget);

      // Switch to Search tab -> should show MockNovelSource results
      await tester.tap(find.text('搜小說'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('星海圖書館的最後一頁'), findsOneWidget);
      expect(find.text('輕小說文庫 (網頁模式)'), findsOneWidget);
    });
  });
}
