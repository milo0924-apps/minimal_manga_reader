import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/app.dart';
import 'package:minimal_manga_reader/core/chapters/chapter_classifier.dart';
import 'package:minimal_manga_reader/core/web/web_image_extractor.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/bilinovel_source.dart';
import 'package:minimal_manga_reader/sources/copynovel_source.dart';
import 'package:minimal_manga_reader/sources/esjzone_source.dart';
import 'package:minimal_manga_reader/sources/manhuagui_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/widgets/manga_cover_image.dart';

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

    test('deduplicates concurrent detail + chapter HTML fetches and builds Web timeout hint', () async {
      var requestCount = 0;
      final dio = Dio()
        ..httpClientAdapter = _CountingManhuaguiAdapter((url) async {
          requestCount++;
          await Future<void>.delayed(const Duration(milliseconds: 25));
          return '''
<html><body>
  <div class="book-title"><h1>測試漫畫</h1></div>
  <div class="chapter-list"><ul><li><a href="/comic/123/456.html" title="第1話"><span>第1話</span></a></li></ul></div>
</body></html>''';
        });
      final source = ManhuaguiSource(dio: dio);
      final results = await Future.wait<dynamic>([
        source.getMangaDetail('https://www.manhuagui.com/comic/123/'),
        source.getChapterList('https://www.manhuagui.com/comic/123/'),
      ]);
      expect(requestCount, 1);
      expect((results[0] as Manga).title, '測試漫畫');
      expect((results[1] as List<Chapter>).length, 1);

      final webMsg = ManhuaguiSource.buildUnavailableMessage(isWeb: true);
      expect(webMsg, contains('漫畫櫃'));
      expect(webMsg, contains('Android App'));
    });
  });

  group('MangaCoverImage fallback URL helpers', () {
    test('rewrites legacy CopyManga hosts and strips thumbnail suffix', () {
      expect(
        MangaCoverImage.rewriteCopyMangaFallbackUrl(
          'https://hi77-overseas.mangafunb.fun/w/wubingdeqiyuan/cover/1706688745.jpg.328x422.jpg',
        ),
        'https://sw.mangafunb.fun/w/wubingdeqiyuan/cover/1706688745.jpg.328x422.jpg',
      );
      expect(
        MangaCoverImage.rewriteCopyMangaFallbackUrl(
          'https://hi77-overseas.mangafunb.fun/book/demo/cover/1.jpg',
        ),
        'https://s3.mangafunb.fun/book/demo/cover/1.jpg',
      );
      expect(
        MangaCoverImage.stripThumbnailSuffix(
          'https://sw.mangafunb.fun/w/demo/cover/1706688745.jpg.328x422.jpg',
        ),
        'https://sw.mangafunb.fun/w/demo/cover/1706688745.jpg',
      );
    });
  });

  group('BilinovelSource & EsjZoneSource offline parsing', () {
    test('parses Bilinovel list, catalog, and multi-page chapter HTML', () {
      const listHtml = '''
      <li class="book-li">
        <a href="/novel/5608.html" class="book-layout">
          <div class="book-cover">
            <img src="/themes/zhmb/images/book-cover-no.svg" data-src="https://www.bilinovel.com/files/article/image/5/5608/5608s.jpg" alt="測試輕小說">
          </div>
          <div class="book-cell">
            <h4 class="book-title">測試輕小說</h4>
            <p class="book-intro">這是一段測試簡介</p>
            <span class="book-author">作者：山田太郎</span>
          </div>
        </a>
      </li>
      ''';
      final books = BilinovelSource.parseBookListHtml(
        html: listHtml,
        baseUrl: 'https://www.bilinovel.com',
      );
      expect(books.length, 1);
      expect(books.first.id, '5608');
      expect(books.first.isNovel, isTrue);
      expect(books.first.author, '山田太郎');
      expect(
        books.first.coverUrl,
        'https://www.bilinovel.com/files/article/image/5/5608/5608s.jpg',
      );

      const catalogHtml = '''
      <div class="catalog-volume">
        <ul class="volume-chapters">
          <li class="chapter-bar"><a href="/novel/1/vol_1.html"><h3>第一卷</h3></a></li>
          <li><a href="/novel/1/2.html">序章</a></li>
          <li><a href="/novel/1/3.html">第一章</a></li>
        </ul>
      </div>
      ''';
      final chs = BilinovelSource.parseCatalogHtml(
        html: catalogHtml,
        baseUrl: 'https://www.bilinovel.com',
      );
      expect(chs.length, 2);
      expect(chs.first.title, '[第一卷] 序章');

      const chapterHtml = '''
      <h1>序章</h1>
      <div id="acontent"><p>第一段文字。</p><p>第二段文字。</p></div>
      <script>var ReadParams={url_next:'/novel/1/2_2.html'};</script>
      ''';
      final parsed = BilinovelSource.parseChapterPageHtml(
        html: chapterHtml,
        baseUrl: 'https://www.bilinovel.com',
        chapterId: '2',
      );
      expect(parsed.paragraphs, ['第一段文字。', '第二段文字。']);
      expect(parsed.nextSubpagePath, '/novel/1/2_2.html');
    });

    test('parses ESJ Zone list, chapter list, and chapter content HTML', () {
      const listHtml = '''
      <div class="card mb-30" title="異世界冒險譚">
        <a class="card-img-tiles" href="/detail/12345.html">
          <div class="inner"><div class="main-img"><div class="lazyload" data-src="https://i.meee.com.tw/demo.jpg"></div></div></div>
        </a>
        <div class="card-body">
          <h5 class="card-title"><a href="/detail/12345.html">異世界冒險譚</a></h5>
          <div class="card-ep mt-2"><a href="/forum/12345/99.html">第 10 話</a></div>
        </div>
      </div>
      ''';
      final books = EsjZoneSource.parseCardListHtml(
        html: listHtml,
        baseUrl: 'https://www.esjzone.cc',
      );
      expect(books.length, 1);
      expect(books.first.id, '12345');
      expect(books.first.title, '異世界冒險譚');
      expect(books.first.isNovel, isTrue);

      const detailHtml = '''
      <div id="chapterList">
        <a href="https://www.esjzone.cc/forum/12345/101.html">第 1 話 啟程</a>
        <a href="https://external.example.com/other">外部連結</a>
        <a href="/forum/12345/102.html">第 2 話 遇見夥伴</a>
      </div>
      ''';
      final chs = EsjZoneSource.parseChapterListHtml(
        html: detailHtml,
        baseUrl: 'https://www.esjzone.cc',
      );
      expect(chs.length, 2);
      expect(chs[0].id, '101');
      expect(chs[1].url, 'https://www.esjzone.cc/forum/12345/102.html');

      const chHtml = '''
      <h2>第 1 話 啟程</h2>
      <div class="forum-content"><p>繁體中文第一段。</p><p>繁體中文第二段。</p></div>
      ''';
      final content = EsjZoneSource.parseChapterContentHtml(
        html: chHtml,
        baseUrl: 'https://www.esjzone.cc',
        imageHeaders: const {},
      );
      expect(content.sections.length, 1);
      expect(content.sections.first.text, '繁體中文第一段。\n\n繁體中文第二段。');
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
          showMockSources: true,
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
          checkUpdatesOnLaunch: false,
        ),
      );
      await tester.pumpAndSettle();

      // Initially in Manga mode
      expect(find.text('我的書架'), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_mode_novel')), findsOneWidget);

      // Tap the 輕小說 pill on Bookshelf
      await tester.tap(find.byKey(const ValueKey('bookshelf_mode_novel')));
      await tester.pumpAndSettle();

      expect(find.text('輕小說書架'), findsOneWidget);
      expect(find.text('小說歷史'), findsOneWidget);
      expect(find.text('搜小說'), findsOneWidget);

      // Switch to Search tab -> should show MockNovelSource results
      await tester.tap(find.text('搜小說'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('星海圖書館的最後一頁'), findsOneWidget);
      expect(find.text('嗶哩輕小說 (Bilinovel)'), findsOneWidget);
      expect(find.text('ESJ Zone (繁中輕小說)'), findsOneWidget);
    });
  });

  group('Update date normalization, NEW chapter tracking & 話/卷/番外 classification', () {
    test('classifies 話 (serial), 卷 (volume), and 番外 (extra) accurately', () {
      expect(
        ChapterClassifier.classify(title: '第194話 決戰前夜'),
        ChapterCategory.serial,
      );
      expect(
        ChapterClassifier.classify(title: '[恶魔高校DxD 1 旧校舍的恶魔] Life.1 不当人类。'),
        ChapterCategory.serial,
      );
      expect(
        ChapterClassifier.classify(title: '第01卷'),
        ChapterCategory.volume,
      );
      expect(
        ChapterClassifier.classify(title: '[单行本] 第3卷', group: '单行本'),
        ChapterCategory.volume,
      );
      expect(
        ChapterClassifier.classify(title: '[番外] 特別篇'),
        ChapterCategory.extra,
      );
      expect(
        ChapterClassifier.classify(title: '外傳：少女的午後'),
        ChapterCategory.extra,
      );
      expect(
        ChapterClassifier.classify(title: '插圖'),
        ChapterCategory.extra,
      );
      expect(
        ChapterClassifier.classify(title: 'SP 特典小劇場'),
        ChapterCategory.extra,
      );
    });

    test('normalizes dates and evaluates 7-day recent updates', () {
      expect(
        ChapterClassifier.normalizeDate('2026-12-15T02:10:00+08:00'),
        '2026-12-15',
      );
      expect(
        ChapterClassifier.normalizeDate('2026年12月5日'),
        '2026-12-05',
      );
      final now = DateTime(2026, 12, 15);
      expect(
        ChapterClassifier.isWithinDays('2026-12-12', days: 7, now: now),
        isTrue,
      );
      expect(
        ChapterClassifier.isWithinDays('2026-11-01', days: 7, now: now),
        isFalse,
      );
      expect(
        ChapterClassifier.formatShortDate('2026-12-15', now: now),
        '12-15',
      );
      expect(
        ChapterClassifier.formatShortDate('2025-12-15', now: now),
        '2025-12-15',
      );
    });

    test('tracks newChapterIds across refresh and clears individually when read', () async {
      final storage = MemoryLocalStorageService();
      final registry = SourceRegistry(initialSourceId: 'mock');
      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      final demoList = await registry.activeSource.searchManga('');
      final target = demoList.first;
      final initialChapters = await registry.activeSource.getChapterList(target.url);

      await bookshelf.toggleFavorite(target, knownChapters: initialChapters);
      expect(bookshelf.getProgress(target)?.hasNewChapters, isFalse);
      expect(bookshelf.getProgress(target)?.newChapterIds, isEmpty);

      // Simulate pull-to-refresh discovering a new chapter
      final updatedCount = await bookshelf.checkForUpdates(isNovelMode: false);
      expect(updatedCount, 1);

      final afterRefresh = bookshelf.getProgress(target)!;
      expect(afterRefresh.hasNewChapters, isTrue);
      expect(afterRefresh.newChapterIds.length, 1);
      final newChId = afterRefresh.newChapterIds.first;

      // Clearing Bookshelf NEW badge keeps newChapterIds for Detail screen highlight
      await bookshelf.clearNewBadge(target);
      expect(bookshelf.getProgress(target)!.hasNewChapters, isFalse);
      expect(bookshelf.getProgress(target)!.newChapterIds, contains(newChId));

      // Reading the new chapter removes it from newChapterIds
      final latestChapters = await registry.activeSource.getChapterList(target.url);
      final newChapter = latestChapters.firstWhere((c) => c.id == newChId);
      await bookshelf.updateReadingProgress(
        manga: target,
        chapter: newChapter,
        pageIndex: 0,
        totalPages: 5,
      );
      expect(bookshelf.getProgress(target)!.newChapterIds, isEmpty);
    });

    test('BilinovelSource detects Cloudflare challenge and produces clear Web hint', () {
      expect(
        BilinovelSource.isCloudflareChallengeHtml(
          '<!DOCTYPE html><html><head><title>Just a moment...</title></head></html>',
        ),
        isTrue,
      );
      expect(
        BilinovelSource.isCloudflareChallengeHtml(
          '<script>window._cf_chl_opt = {cType: "managed"};</script>',
        ),
        isTrue,
      );
      // Normal HTTP 200 Bilinovel pages contain Cloudflare's passive JSD script
      // and must NOT trigger false-positive blocking on Android/native.
      expect(
        BilinovelSource.isCloudflareChallengeHtml(
          '<html><body><li class="book-li">正常書目</li>'
          '<script>var u="/cdn-cgi/challenge-platform/scripts/jsd/main.js?ray=abc";</script>'
          '</body></html>',
        ),
        isFalse,
      );

      final webMsg = BilinovelSource.buildBlockedMessage(statusCode: 403, isWeb: true);
      expect(webMsg, contains('Cloudflare'));
      expect(webMsg, contains('無限輕小說'));
      expect(webMsg, contains('Android App'));

      final nativeMsg = BilinovelSource.buildBlockedMessage(statusCode: 403, isWeb: false);
      expect(nativeMsg, contains('HTTP 403'));
    });
  });
}

class _CountingManhuaguiAdapter implements HttpClientAdapter {
  _CountingManhuaguiAdapter(this._handler);

  final Future<String> Function(String url) _handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final html = await _handler(options.uri.toString());
    return ResponseBody.fromString(html, 200);
  }
}
