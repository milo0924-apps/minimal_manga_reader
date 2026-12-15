import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/app.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/models/reading_progress.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/guazi_source.dart';
import 'package:minimal_manga_reader/sources/line_webtoon_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

void main() {
  group('LineWebtoonSource offline parsing', () {
    test('parses webtoon search/ranking list HTML, detail meta, episodes API JSON, and viewer images', () {
      const listHtml = '''
      <ul class="webtoon_list">
        <li>
          <a href="https://www.webtoons.com/zh-hant/fantasy/duzhe/list?title_no=2089" class="link _card_item" data-title-no="2089">
            <div class="image_wrap"><img src="https://webtoon-phinf.pstatic.net/cover.jpg?type=q90" alt=""></div>
            <div class="info_text">
              <strong class="title">全知讀者視角</strong>
              <div class="author">UMI / Sleepy-C</div>
              <div class="genre">奇幻</div>
            </div>
          </a>
        </li>
      </ul>
      ''';

      final list = LineWebtoonSource.parseWebtoonListHtml(
        listHtml,
        baseUrl: 'https://www.webtoons.com',
      );
      expect(list.length, 1);
      expect(list.first.id, '2089');
      expect(list.first.sourceId, 'linewebtoon');
      expect(list.first.title, '全知讀者視角');
      expect(list.first.author, 'UMI / Sleepy-C');
      expect(list.first.tags, ['奇幻']);

      const detailHtml = '''
      <meta property="og:title" content="全知讀者視角" />
      <meta property="og:image" content="https://swebtoon-phinf.pstatic.net/poster.jpg" />
      <meta property="og:description" content="「您收到了主線任務。」" />
      <h2 class="genre">奇幻</h2>
      <div class="author_area">UMI / Sleepy-C 作家資訊</div>
      <p class="day_info">每週三更新</p>
      ''';
      final detail = LineWebtoonSource.parseDetailHtml(
        detailHtml,
        url: 'https://www.webtoons.com/zh-hant/fantasy/duzhe/list?title_no=2089',
        baseUrl: 'https://www.webtoons.com',
      );
      expect(detail.title, '全知讀者視角');
      expect(detail.author, 'UMI / Sleepy-C');
      expect(detail.status, '每週三更新');
      expect(detail.description, contains('主線任務'));

      final epsParsed = LineWebtoonSource.parseEpisodesApiJson(
        {
          'result': {
            'episodeList': [
              {
                'episodeNo': 1,
                'episodeTitle': '000. 序幕',
                'viewerLink':
                    '/zh-hant/fantasy/duzhe/000/viewer?title_no=2089&episode_no=1',
                'exposureDateMillis': 1592748028000,
              },
              {
                'episodeNo': 2,
                'episodeTitle': '001. 開始付費服務',
                'viewerLink':
                    '/zh-hant/fantasy/duzhe/001/viewer?title_no=2089&episode_no=2',
                'exposureDateMillis': 1592834428000,
              },
            ],
            'nextCursor': null,
          },
        },
        baseUrl: 'https://www.webtoons.com',
        titleNo: '2089',
      );
      expect(epsParsed.chapters.length, 2);
      expect(epsParsed.chapters[0].id, 'wt_2089_1');
      expect(epsParsed.chapters[0].title, '000. 序幕');
      expect(epsParsed.chapters[0].publishedAt, isNotNull);

      const viewerHtml = '''
      <div id="_imageList">
        <img class="_images" data-url="https://webtoon-phinf.pstatic.net/p1.png?type=opti" src="bg.gif">
        <img class="_images" data-url="https://webtoon-phinf.pstatic.net/p2.png?type=opti" src="bg.gif">
      </div>
      ''';
      final pages = LineWebtoonSource.parseViewerImagesHtml(
        viewerHtml,
        headers: const {'Referer': 'https://www.webtoons.com/'},
      );
      expect(pages.length, 2);
      expect(pages[0].imageUrl, 'https://webtoon-phinf.pstatic.net/p1.png?type=opti');
    });
  });

  group('GuaziSource offline parsing', () {
    test('parses category cards, detail HTML, JSON-LD chapters, and reader pages excluding covers', () {
      const gridHtml = '''
      <section class="grid">
        <article class="card">
          <a class="cover-wrap" href="/comic.php?id=14109">
            <img class="cover" src="https://img.guazicdn.com/th/comics/cover/2345/260424/cover.webp">
            <span class="genre">连载</span>
          </a>
          <h3><a href="/comic.php?id=14109">从姑获鸟开始</a></h3>
          <div class="meta">之画文化 · 穿越 · 冒险</div>
        </article>
      </section>
      ''';
      final cards = GuaziSource.parseCardGridHtml(
        gridHtml,
        baseUrl: 'https://www.guazimanhua.com',
      );
      expect(cards.length, 1);
      expect(cards.first.id, '14109');
      expect(cards.first.sourceId, 'guazi');
      expect(cards.first.title, '从姑获鸟开始');
      expect(cards.first.author, '之画文化');
      expect(cards.first.tags, ['穿越', '冒险']);

      const detailHtml = '''
      <img class="cover cinema-cover" src="https://img.guazicdn.com/th/comics/cover/16118/cover.webp">
      <div class="cinema-info">
        <h1 id="cinema-title">測試瓜子漫畫</h1>
        <div class="meta"><span class="badge">连载</span></div>
        <p>這是一部測試簡介。</p>
      </div>
      <div class="cinema-strip">
        <div><span>作者</span><b>喵喵動漫</b></div>
        <div><span>分类</span><b>玄幻</b></div>
        <div><span>最新</span><b>第 117 話</b></div>
      </div>
      <script type="application/ld+json">
      {"@type":"ItemList","itemListElement":[
        {"@type":"ListItem","position":1,"url":"https://www.guazimanhua.com/chapter.php?id=101","name":"0 預告"},
        {"@type":"ListItem","position":2,"url":"https://www.guazimanhua.com/chapter.php?id=102","name":"1 第一話"}
      ]}
      </script>
      ''';
      final detail = GuaziSource.parseDetailHtml(
        detailHtml,
        url: 'https://www.guazimanhua.com/comic.php?id=18741',
        baseUrl: 'https://www.guazimanhua.com',
      );
      expect(detail.title, '測試瓜子漫畫');
      expect(detail.author, '喵喵動漫');
      expect(detail.latestChapterTitle, '第 117 話');

      final chapters = GuaziSource.parseChapterListHtml(
        detailHtml,
        baseUrl: 'https://www.guazimanhua.com',
      );
      expect(chapters.length, 2);
      expect(chapters[0].id, 'guazi_ch_101');
      expect(chapters[0].title, '0 預告');
      expect(chapters[1].id, 'guazi_ch_102');

      const chapterHtml = '''
      <div class="recs"><img src="https://img.guazicdn.com/th/comics/cover/999/cover.webp"></div>
      <section class="comic-page-stream" data-reader-images>
        <img id="page-2" class="reading-image" src="https://img.guazicdn.com/th/comics/chapters/1/2_2.webp" data-page="2">
        <img id="page-1" class="reading-image" src="https://img.guazicdn.com/th/comics/chapters/1/2_1.webp" data-page="1">
      </section>
      ''';
      final pages = GuaziSource.parseChapterImagesHtml(
        chapterHtml,
        headers: const {'Referer': 'https://www.guazimanhua.com/'},
      );
      expect(pages.length, 2);
      // Sorted by data-page attribute and strictly excludes /cover/ thumbnails.
      expect(pages[0].imageUrl, 'https://img.guazicdn.com/th/comics/chapters/1/2_1.webp');
      expect(pages[1].imageUrl, 'https://img.guazicdn.com/th/comics/chapters/1/2_2.webp');
    });
  });

  group('SourceRegistry & Bookshelf source classification in Light Novel and Dark Manga modes', () {
    test('registers linewebtoon and guazi under mangaSources with short labels', () {
      final registry = SourceRegistry();
      expect(registry.getById('linewebtoon'), isNotNull);
      expect(registry.getById('guazi'), isNotNull);
      expect(registry.shortLabelFor('linewebtoon'), 'WEBTOON');
      expect(registry.shortLabelFor('guazi'), '瓜子漫畫');
      expect(
        registry.mangaSources.map((s) => s.id),
        containsAll(['linewebtoon', 'guazi']),
      );
    });

    testWidgets('Bookshelf shows source filter chips in both Light Novel and Dark Manga modes and filters items',
        (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();

      // Seed 1 novel from bilinovel + 1 from esjzone, and 1 dark manga from nhentai + 1 from wnacg.
      await storage.saveProgress(
        ReadingProgress(
          manga: const Manga(
            id: 'nov1',
            sourceId: 'bilinovel',
            title: '嗶哩輕小說測試作品',
            url: 'https://www.bilinovel.com/novel/1.html',
            coverUrl: '',
            contentMode: AppContentMode.novel,
          ),
          isFavorite: true,
          updatedAt: DateTime(2026, 12, 15),
        ),
      );
      await storage.saveProgress(
        ReadingProgress(
          manga: const Manga(
            id: 'nov2',
            sourceId: 'esjzone',
            title: 'ESJ測試作品',
            url: 'https://www.esjzone.cc/detail/2.html',
            coverUrl: '',
            contentMode: AppContentMode.novel,
          ),
          isFavorite: true,
          updatedAt: DateTime(2026, 12, 14),
        ),
      );
      await storage.saveProgress(
        ReadingProgress(
          manga: const Manga(
            id: 'dk1',
            sourceId: 'nhentai',
            title: 'nhentai測試本',
            url: 'https://nhentai.net/g/1/',
            coverUrl: '',
            contentMode: AppContentMode.darkManga,
          ),
          isFavorite: true,
          updatedAt: DateTime(2026, 12, 15),
        ),
      );
      await storage.saveProgress(
        ReadingProgress(
          manga: const Manga(
            id: 'dk2',
            sourceId: 'wnacg',
            title: '紳士漫畫測試本',
            url: 'https://www.wnacg.com/photos-index-aid-2.html',
            coverUrl: '',
            contentMode: AppContentMode.darkManga,
          ),
          isFavorite: true,
          updatedAt: DateTime(2026, 12, 14),
        ),
      );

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

      // Switch to Light Novel mode -> source filter bar visible with all novel sources
      await tester.tap(find.byKey(const ValueKey('bookshelf_mode_novel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('bookshelf_source_filter_bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_bilinovel')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_esjzone')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_copynovel')), findsOneWidget);

      // Filter by ESJ Zone
      await tester.tap(find.byKey(const ValueKey('bookshelf_source_chip_esjzone')));
      await tester.pumpAndSettle();
      expect(find.text('ESJ測試作品'), findsOneWidget);
      expect(find.text('嗶哩輕小說測試作品'), findsNothing);

      // Switch to Dark Manga mode -> source filter bar visible with nhentai & wnacg
      await tester.tap(find.byKey(const ValueKey('bookshelf_mode_darkManga')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('bookshelf_source_filter_bar')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_nhentai')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_wnacg')), findsOneWidget);

      // Filter by wnacg
      await tester.tap(find.byKey(const ValueKey('bookshelf_source_chip_wnacg')));
      await tester.pumpAndSettle();
      expect(find.text('紳士漫畫測試本'), findsOneWidget);
      expect(find.text('nhentai測試本'), findsNothing);
    });
  });
}
