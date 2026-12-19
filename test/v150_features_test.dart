import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/app.dart';
import 'package:minimal_manga_reader/core/crypto/jmcomic_descrambler.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/manga_page.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/models/source_browse.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/download_provider.dart';
import 'package:minimal_manga_reader/providers/search_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/download_service.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/jmcomic_source.dart';
import 'package:minimal_manga_reader/sources/klz9_source.dart';
import 'package:minimal_manga_reader/sources/manga_source.dart';
import 'package:minimal_manga_reader/sources/nhentai_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/sources/wnacg_source.dart';
import 'package:minimal_manga_reader/ui/screens/bookshelf_screen.dart';
import 'package:minimal_manga_reader/ui/screens/manga_detail_screen.dart';
import 'package:minimal_manga_reader/ui/screens/search_screen.dart';
import 'package:minimal_manga_reader/ui/widgets/manga_page_image.dart';
import 'package:minimal_manga_reader/ui/widgets/reader_zoomable_page.dart';
import 'package:provider/provider.dart';

class _SingleChapterDarkSource extends MangaSource {
  @override
  String get id => 'nhentai';
  @override
  String get name => 'nhentai';
  @override
  AppContentMode get contentMode => AppContentMode.darkManga;
  @override
  String baseUrl = 'https://nhentai.net';
  @override
  Map<String, String> get imageHeaders => const {};

  static const sampleWork = Manga(
    id: '999001',
    sourceId: 'nhentai',
    contentMode: AppContentMode.darkManga,
    title: 'Single Chapter Sample',
    coverUrl: 'https://t3.nhentai.net/galleries/1/cover.jpg',
    url: 'https://nhentai.net/g/999001/',
  );

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions();

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async =>
      [sampleWork];

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async =>
      [sampleWork];

  @override
  Future<Manga> getMangaDetail(String mangaUrl) async => sampleWork;

  @override
  Future<List<Chapter>> getChapterList(String mangaUrl) async => const [
        Chapter(
          id: '999001',
          title: '全一冊',
          url: 'https://nhentai.net/g/999001/',
          index: 0,
        ),
      ];

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async => const [
        MangaPage(
          index: 0,
          imageUrl: 'https://i3.nhentai.net/galleries/1/1.jpg',
          headers: {},
        ),
        MangaPage(
          index: 1,
          imageUrl: 'https://i3.nhentai.net/galleries/1/2.jpg',
          headers: {},
        ),
      ];
}

void main() {
  group('JmComicDescrambler (pure Dart MD5 & slice math)', () {
    test('computes RFC 1321 MD5 correctly', () {
      expect(JmComicDescrambler.md5Hex(''), 'd41d8cd98f00b204e9800998ecf8427e');
      expect(
        JmComicDescrambler.md5Hex('hello'),
        '5d41402abc4b2a76b9719d911017c592',
      );
    });

    test('computes slice counts accurately across all JMComic photoId bands', () {
      expect(JmComicDescrambler.sliceCount(100000, '00001'), 0);
      expect(JmComicDescrambler.sliceCount(250000, '00001'), 10);
      final v1 = JmComicDescrambler.sliceCount(350000, '00001');
      expect(v1, inInclusiveRange(2, 20));
      expect(v1.isEven, isTrue);
      final v2 = JmComicDescrambler.sliceCount(1498803, '00001');
      expect(v2, inInclusiveRange(2, 16));
      expect(v2.isEven, isTrue);

      // GIFs & non-JMComic URLs return 0 (unscrambled)
      expect(
        JmComicDescrambler.sliceCountFromUrl(
          'https://cdn-msp3.18comic.ink/media/photos/1498803/00001.gif',
        ),
        0,
      );
      expect(
        JmComicDescrambler.sliceCountFromUrl(
          'https://cdn-msp3.18comic.ink/media/photos/1498803/00001.webp',
        ),
        v2,
      );
      expect(
        JmComicDescrambler.sliceCountFromUrl(
          'https://i3.nhentai.net/galleries/12345/1.jpg',
        ),
        0,
      );
    });
  });

  group('Klz9Source & JmComicSource offline parsers', () {
    test('Klz9Source parses Jestful/KLZ9 list, base64 cover, detail, chapters & images',
        () {
      const listHtml = '''
      <article class="manga-update-card">
        <a href="/hwms-kimetsu-no-yaiba-raw.html" class="update-cover-link">
          <img src="/app/manga/themes/modern/cover.php?u=aHR0cHM6Ly9qNC5qZmltdjIueHl6L2ltYWdlcy9jb3Zlci5qcGc&amp;w=120" alt="Kimetsu No Yaiba - Raw">
        </a>
        <div class="update-content">
          <h2 class="update-title"><a href="/hwms-kimetsu-no-yaiba-raw.html">Kimetsu No Yaiba - Raw</a></h2>
          <a href="/bsaq-kimetsu-no-yaiba-raw-chapter-205.5.html">Ch. 205.5</a>
        </div>
      </article>
      ''';
      final list = Klz9Source.parseListHtml(listHtml);
      expect(list.length, 1);
      expect(list.first.sourceId, 'klz9');
      expect(list.first.title, 'Kimetsu No Yaiba - Raw');
      expect(list.first.coverUrl, 'https://j4.jfimv2.xyz/images/cover.jpg');
      expect(list.first.latestChapterTitle, 'Ch. 205.5');

      const detailHtml = '''
      <h1 class="manga-detail-title">Kimetsu No Yaiba - Raw</h1>
      <div class="manga-detail-alt"><b>Alternative:</b> 鬼滅の刃</div>
      <div><b>Author:</b> <a href="/author">GOTOUGE Koyoharu</a></div>
      <span class="badge-status ongoing">Ongoing</span>
      <div class="meta-row" title="2026-07-06 13:42:14"><b>Updated:</b> 5 months ago</div>
      <a href="/bsaq-kny-chapter-1.html" class="btn-primary-glow" id="cta-first-chapter">Read First</a>
      <a href="/bsaq-kny-chapter-2.html">Chapter 2</a>
      <a href="/bsaq-kny-chapter-1.html">Chapter 1</a>
      ''';
      final detail = Klz9Source.parseDetailHtml(
        detailHtml,
        mangaUrl: 'https://jestful.net/hwms-kimetsu-no-yaiba-raw.html',
      );
      expect(detail.author, 'GOTOUGE Koyoharu');
      expect(detail.lastUpdatedAt, '2026-07-06');
      expect(detail.description, contains('鬼滅の刃'));

      final chapters = Klz9Source.parseChapterListHtml(detailHtml);
      expect(chapters.length, 2);
      expect(chapters.first.title, 'Chapter 1');
      expect(chapters.last.title, 'Chapter 2');

      const chapterHtml = '''
      <img src="https://j4.jfimv2.xyz/images/1.jpg" data-src="https://j4.jfimv2.xyz/images/1.jpg" class="reader-img" data-page-index="1"/>
      <img src="https://j4.jfimv2.xyz/images/2.jpg" data-src="https://j4.jfimv2.xyz/images/2.jpg" class="reader-img" data-page-index="2"/>
      ''';
      final imgs = Klz9Source.parseChapterImagesHtml(chapterHtml);
      expect(imgs, [
        'https://j4.jfimv2.xyz/images/1.jpg',
        'https://j4.jfimv2.xyz/images/2.jpg',
      ]);
    });

    test('JmComicSource parses albums, detail, multi-chapter episodes, photos & login gate',
        () {
      const listHtml = '''
      <div class="thumb-overlay-albums">
        <a href="/album/1498803/test-title">
          <img src="https://cdn-msp3.18comic.ink/media/albums/blank.jpg"
               data-original="https://cdn-msp3.18comic.ink/media/albums/1498803_3x4.jpg"
               title="測試禁漫作品" alt="測試禁漫作品"/>
        </a>
        <div class="title-truncate"><a href="/search">測試畫師</a></div>
        <a class="tag" href="/search">無修正</a>
      </div>
      ''';
      final list = JmComicSource.parseListHtml(listHtml);
      expect(list.length, 1);
      expect(list.first.id, '1498803');
      expect(list.first.sourceId, 'jmcomic');
      expect(list.first.contentMode, AppContentMode.darkManga);
      expect(
        list.first.coverUrl,
        'https://cdn-msp3.18comic.ink/media/albums/1498803_3x4.jpg',
      );

      const multiDetailHtml = '''
      <h1>測試連載禁漫</h1>
      <span class="pagecount">頁數:48</span>
      <p>更新日期 : 2026-12-15</p>
      <span data-type="author"><a href="/a">某畫師</a></span>
      <span data-type="tags"><a href="/t">無修正</a></span>
      <div class="episode">
        <ul>
          <a href="/photo/1114751"><li><h3>第1話 2026-12-01</h3></li></a>
          <a href="/photo/1114752"><li><h3>第2話 2026-12-15</h3></li></a>
        </ul>
      </div>
      ''';
      final detail = JmComicSource.parseDetailHtml(
        multiDetailHtml,
        mangaUrl: 'https://18comic.ink/album/1114751/',
      );
      expect(detail.title, '測試連載禁漫');
      expect(detail.lastUpdatedAt, '2026-12-15');
      expect(detail.tags, contains('畫師:某畫師'));

      final eps = JmComicSource.parseChapterListHtml(
        multiDetailHtml,
        mangaUrl: 'https://18comic.ink/album/1114751/',
      );
      expect(eps.length, 2);
      expect(eps.first.id, '1114751');
      expect(eps.last.title, '第2話');

      const photoHtml = '''
      <title>測試作品 - 禁漫天堂</title>
      <img data-original="https://cdn-msp3.18comic.ink/media/photos/1498803/00001.webp" />
      <img data-original="https://cdn-msp3.18comic.ink/media/photos/1498803/00002.webp" />
      ''';
      expect(JmComicSource.isLoginGatedHtml(photoHtml), isFalse);
      expect(JmComicSource.isLoginGatedHtml('<title>Login - 禁漫天堂</title>'), isTrue);
      expect(JmComicSource.parsePhotoImagesHtml(photoHtml).length, 2);
    });
  });

  group('Dark Manga categories (#6, #7, #8) & SourceRegistry', () {
    test('all Dark Manga sources pin 全部 at index 0 and remove 畫師/社團 chips', () {
      final nhentai = NhentaiSource();
      final wnacg = WnacgSource();
      final jmcomic = JmComicSource();

      for (final src in [nhentai, wnacg, jmcomic]) {
        final genres = src.browseOptions.genreOptions;
        expect(genres.first.label, '全部');
        expect(genres.any((g) => g.key == 'artist'), isFalse);
        expect(genres.any((g) => g.key == 'group'), isFalse);
      }
      final registry = SourceRegistry();
      expect(registry.getById('klz9'), isNotNull);
      expect(registry.getById('jmcomic'), isNotNull);
    });
  });

  group('UI features (#4 largeGrid, #5 18+ warning, #10 dark thumbnails, #13 guide, #14 scroll arrows)', () {
    testWidgets('First tap on 暗黑漫 shows 18+ warning; accept persists & skips next time',
        (tester) async {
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

      // First tap -> dialog appears
      await tester.tap(find.byKey(const ValueKey('bookshelf_mode_darkManga')));
      await tester.pumpAndSettle();
      expect(find.text('成人內容提醒（18+）'), findsOneWidget);

      // Cancel -> stays on Manga bookshelf
      await tester.tap(find.byKey(const ValueKey('dark_manga_warning_cancel')));
      await tester.pumpAndSettle();
      expect(find.text('我的書架'), findsOneWidget);

      // Tap again -> Accept -> enters Dark Manga bookshelf
      await tester.tap(find.byKey(const ValueKey('bookshelf_mode_darkManga')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dark_manga_warning_accept')));
      await tester.pumpAndSettle();
      expect(find.text('暗黑漫書架'), findsOneWidget);

      // Switch back to Manga then Dark Manga -> NO dialog this time!
      await tester.tap(find.byKey(const ValueKey('bookshelf_mode_manga')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bookshelf_mode_darkManga')));
      await tester.pumpAndSettle();
      expect(find.text('成人內容提醒（18+）'), findsNothing);
      expect(find.text('暗黑漫書架'), findsOneWidget);
    });

    testWidgets('Settings opens UserGuideScreen with iOS PWA & WebView instructions',
        (tester) async {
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
      await tester.tap(find.byKey(const ValueKey('settings_user_guide_tile')));
      await tester.pumpAndSettle();

      expect(find.text('使用說明與教學'), findsOneWidget);
      expect(find.textContaining('加入主畫面'), findsWidgets);
      expect(find.textContaining('網頁模式'), findsWidgets);
    });

    testWidgets('SearchScreen displays desktop horizontal source scroll arrows',
        (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry();
      final settings = SettingsProvider(storage: storage, sourceRegistry: registry);
      final search = SearchProvider(storage: storage, sourceRegistry: registry);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: search),
          ],
          child: const MaterialApp(home: SearchScreen(isActive: false)),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('search_sources_scroll_left')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('search_sources_scroll_right')),
        findsOneWidget,
      );
    });

    testWidgets('Single-chapter Dark Manga detail shows thumbnail preview grid & toggles to chapters',
        (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry(initialContentMode: AppContentMode.darkManga);
      registry.register(_SingleChapterDarkSource());
      registry.setContentMode(AppContentMode.darkManga);
      registry.setActiveSource('nhentai');

      final settings = SettingsProvider(storage: storage, sourceRegistry: registry);
      await settings.setContentMode(AppContentMode.darkManga);
      final bookshelf = BookshelfProvider(storage: storage, sourceRegistry: registry);
      final search = SearchProvider(storage: storage, sourceRegistry: registry);
      final downloads = DownloadProvider(
        downloadService: MemoryDownloadService(),
        sourceRegistry: registry,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: bookshelf),
            ChangeNotifierProvider.value(value: search),
            ChangeNotifierProvider.value(value: downloads),
          ],
          child: const MaterialApp(
            home: MangaDetailScreen(manga: _SingleChapterDarkSource.sampleWork),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.text('縮圖預覽（共 2 頁）'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('detail_dark_thumbnail_grid')),
        findsOneWidget,
      );

      // Toggle back to chapter list mode
      await tester.tap(find.byKey(const ValueKey('detail_dark_thumbnail_toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('章節列表（共 1 話）'), findsOneWidget);
    });

    testWidgets('Settings displays Web URL & scannable QR Code card with zoom dialog',
        (tester) async {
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

      expect(find.byKey(const ValueKey('web_share_qr_card')), findsOneWidget);
      expect(find.text('https://minimalmangareader.vercel.app'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('web_qr_zoom_btn')));
      await tester.pumpAndSettle();
      expect(find.text('掃描開啟網頁版'), findsOneWidget);
    });

    testWidgets('Wide desktop viewport (>= 900dp) switches HomeScreen to Left NavigationRail',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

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

      expect(
        find.byKey(const ValueKey('desktop_navigation_rail')),
        findsOneWidget,
      );
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('手機掃碼開啟'), findsOneWidget);
    });

    testWidgets('Manga mode PageView swipes from top/bottom edges as well as center',
        (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      await storage.saveSettings(
        const ReaderSettings(
          readingMode: ReadingMode.manga,
          rightToLeft: false,
        ),
      );
      final registry = SourceRegistry();
      final settings = SettingsProvider(storage: storage, sourceRegistry: registry);
      final bookshelf = BookshelfProvider(storage: storage, sourceRegistry: registry);
      final downloads = DownloadProvider(
        downloadService: MemoryDownloadService(),
        sourceRegistry: registry,
      );

      final pageController = PageController();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: bookshelf),
            ChangeNotifierProvider.value(value: downloads),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: PageView.builder(
                controller: pageController,
                itemCount: 3,
                itemBuilder: (_, idx) => ReaderZoomablePage(
                  imageUrl: 'https://example.com/page_${idx + 1}.jpg',
                  headers: const {},
                  pageNumber: idx + 1,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Drag near very top edge (y = 24)
      await tester.dragFrom(const Offset(600, 24), const Offset(-450, 0));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(pageController.page?.round(), 1);

      // Drag near very bottom edge (y = 576)
      await tester.dragFrom(const Offset(600, 576), const Offset(-450, 0));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(pageController.page?.round(), 2);

      pageController.dispose();
    });

    test('MangaDetailScreen.extractSearchableAuthors splits multi-authors and ignores placeholders', () {
      expect(
        MangaDetailScreen.extractSearchableAuthors('ONE / 村田雄介'),
        ['ONE', '村田雄介'],
      );
      expect(
        MangaDetailScreen.extractSearchableAuthors('原作：山田鐘人, 作畫：阿部司'),
        ['山田鐘人', '阿部司'],
      );
      expect(
        MangaDetailScreen.extractSearchableAuthors('未知作者'),
        isEmpty,
      );
    });

    testWidgets('MangaDetailScreen renders normal manga authors as 1-tap search buttons',
        (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry(initialSourceId: 'mock');
      final settings = SettingsProvider(storage: storage, sourceRegistry: registry);
      final bookshelf = BookshelfProvider(storage: storage, sourceRegistry: registry);
      final search = SearchProvider(storage: storage, sourceRegistry: registry);
      final downloads = DownloadProvider(
        downloadService: MemoryDownloadService(),
        sourceRegistry: registry,
      );

      const sampleManga = Manga(
        id: 'mock-author-test',
        sourceId: 'mock',
        title: '一拳超人測試',
        coverUrl: '',
        url: 'https://mock.local/opm',
        author: 'ONE / 村田雄介',
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: bookshelf),
            ChangeNotifierProvider.value(value: search),
            ChangeNotifierProvider.value(value: downloads),
          ],
          child: const MaterialApp(
            home: MangaDetailScreen(manga: sampleManga),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const ValueKey('author_search_ONE')), findsOneWidget);
      expect(find.byKey(const ValueKey('author_search_村田雄介')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('author_search_ONE')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(SearchScreen), findsOneWidget);
    });

    testWidgets('MangaPageImage exposes auto-retry configuration cleanly',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MangaPageImage(
              imageUrl: 'https://example.com/broken.jpg',
              headers: {},
              maxAutoRetries: 2,
              retryDelays: [
                Duration(milliseconds: 50),
                Duration(milliseconds: 50),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(MangaPageImage), findsOneWidget);
    });

    testWidgets(
        'hideDarkManga hides Dark Manga pill on Bookshelf and exits darkManga mode cleanly',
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

      await settings.setAcceptedDarkMangaWarning(true);
      await settings.setContentMode(AppContentMode.darkManga);
      expect(settings.contentMode, AppContentMode.darkManga);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settings),
            ChangeNotifierProvider.value(value: bookshelf),
          ],
          child: const MaterialApp(
            home: BookshelfScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('bookshelf_mode_darkManga')),
        findsOneWidget,
      );

      await settings.setHideDarkManga(true);
      await tester.pumpAndSettle();

      expect(settings.settings.hideDarkManga, isTrue);
      expect(settings.contentMode, AppContentMode.manga);
      expect(
        find.byKey(const ValueKey('bookshelf_mode_darkManga')),
        findsNothing,
      );

      // Persists across JSON roundtrip
      final restored = ReaderSettings.fromJson(settings.settings.toJson());
      expect(restored.hideDarkManga, isTrue);

      // Re-enabling restores the entry pill
      await settings.setHideDarkManga(false);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('bookshelf_mode_darkManga')),
        findsOneWidget,
      );
    });
  });
}
