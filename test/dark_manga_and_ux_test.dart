import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/app.dart';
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
import 'package:minimal_manga_reader/sources/manga_source.dart';
import 'package:minimal_manga_reader/sources/nhentai_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/sources/wnacg_source.dart';
import 'package:minimal_manga_reader/ui/screens/manga_detail_screen.dart';
import 'package:minimal_manga_reader/ui/screens/settings_screen.dart';
import 'package:provider/provider.dart';

class _FakeDarkMangaSource extends MangaSource {
  String? lastSearchedKeyword;
  String? lastSearchedGenre;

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

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        genreOptions: [
          SourceFilterOption(key: 'artist', label: '畫師'),
          SourceFilterOption(key: 'group', label: '社團'),
          SourceFilterOption(key: 'uncensored', label: '無修正'),
        ],
        showFiltersDuringSearch: true,
      );

  static const Manga sampleWork = Manga(
    id: '999001',
    sourceId: 'nhentai',
    title: '[Dagashiya (Misa Wasabi)] 測試作品',
    url: 'https://nhentai.net/g/999001/',
    coverUrl: '',
    author: '社團：Dagashiya · 畫師：Misa Wasabi',
    tags: ['畫師:Misa Wasabi', '社團:Dagashiya', '中文'],
    contentMode: AppContentMode.darkManga,
  );

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async =>
      page == 1 ? [sampleWork] : const [];

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async =>
      page == 1 ? [sampleWork] : const [];

  @override
  Future<List<Manga>> searchMangaWithFilter(
    String keyword, {
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    lastSearchedKeyword = keyword;
    lastSearchedGenre = filter.genreKey;
    return page == 1
        ? [
            Manga(
              id: '999002',
              sourceId: 'nhentai',
              title: '[$keyword] 相關作品結果',
              url: 'https://nhentai.net/g/999002/',
              coverUrl: '',
              author: '畫師：$keyword',
              contentMode: AppContentMode.darkManga,
            ),
          ]
        : const [];
  }

  @override
  Future<Manga> getMangaDetail(String url) async => sampleWork;

  @override
  Future<List<Chapter>> getChapterList(String url) async => const [
        Chapter(
          id: 'nh_999001',
          title: '全一冊（24 頁）',
          url: 'https://nhentai.net/g/999001/',
          index: 0,
        ),
      ];

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async => const [];
}

void main() {
  group('NhentaiSource offline parsing & top-pinned Artist/Group categories', () {
    test('pins 全部 and 無修正 at the very top of genreOptions (artist/group chips removed)', () {
      final src = NhentaiSource();
      final genres = src.browseOptions.genreOptions;
      expect(genres.length, greaterThanOrEqualTo(4));
      expect(genres[0].key, 'all');
      expect(genres[0].label, '全部');
      expect(genres[1].key, 'uncensored');
      expect(genres[1].label, '無修正');
      expect(genres.any((g) => g.key == 'artist'), isFalse);
      expect(genres.any((g) => g.key == 'group'), isFalse);
      expect(src.browseOptions.showFiltersDuringSearch, isTrue);
      expect(src.contentMode, AppContentMode.darkManga);
    });

    test('builds artist, group & uncensored search queries accurately (CN + EN)', () {
      expect(
        NhentaiSource.buildSearchQuery(
          'misa wasabi',
          const SourceBrowseFilter(genreKey: 'artist'),
        ),
        'artist:"misa wasabi"',
      );
      expect(
        NhentaiSource.buildSearchQuery(
          'dagashiya',
          const SourceBrowseFilter(genreKey: 'group'),
        ),
        'group:dagashiya',
      );
      expect(
        NhentaiSource.buildSearchQuery(
          '',
          const SourceBrowseFilter(genreKey: 'uncensored'),
        ),
        'tag:uncensored language:chinese',
      );
      expect(
        NhentaiSource.buildSearchQuery(
          '学園',
          const SourceBrowseFilter(genreKey: 'uncensored'),
        ),
        'tag:uncensored 学園',
      );
      expect(
        NhentaiSource.buildSearchQuery(
          '無修正',
          const SourceBrowseFilter(genreKey: 'chinese'),
        ),
        'language:chinese tag:uncensored',
      );
      expect(
        NhentaiSource.buildSearchQuery(
          '学園',
          const SourceBrowseFilter(genreKey: 'chinese'),
        ),
        'language:chinese 学園',
      );
    });

    test('parses API v2 gallery list, detail, pages, and [社團 (畫師)] credits', () {
      final credits = NhentaiSource.parseTitleCredits('[Dagashiya (Misa Wasabi)] 測試作品 [中國翻譯]');
      expect(credits.group, 'Dagashiya');
      expect(credits.artist, 'Misa Wasabi');

      final list = NhentaiSource.parseGallerySummaryList(
        {
          'result': [
            {
              'id': 512345,
              'media_id': '2999001',
              'japanese_title': '[Dagashiya (Misa Wasabi)] 測試同人誌 [中國翻譯]',
              'thumbnail': 'galleries/2999001/thumb.jpg.webp',
              'num_pages': 36,
              'upload_date': 1765756800,
            },
          ],
        },
        baseUrl: 'https://nhentai.net',
      );
      expect(list.length, 1);
      expect(list.first.id, '512345');
      expect(list.first.contentMode, AppContentMode.darkManga);
      expect(list.first.author, contains('社團：Dagashiya'));
      expect(list.first.author, contains('畫師：Misa Wasabi'));
      expect(
        list.first.coverUrl,
        'https://t3.nhentai.net/galleries/2999001/thumb.jpg.webp',
      );

      final detailJson = {
        'id': 512345,
        'media_id': '2999001',
        'title': {
          'japanese': '[Dagashiya (Misa Wasabi)] 測試同人誌',
          'english': '[Dagashiya (Misa Wasabi)] Test Doujin',
        },
        'upload_date': 1765756800,
        'cover': {'path': 'galleries/2999001/cover.jpg.webp'},
        'num_pages': 2,
        'tags': [
          {'type': 'artist', 'name': 'misa wasabi'},
          {'type': 'group', 'name': 'dagashiya'},
          {'type': 'language', 'name': 'chinese'},
          {'type': 'tag', 'name': 'full color'},
        ],
        'pages': [
          {'number': 1, 'path': 'galleries/2999001/1.jpg'},
          {'number': 2, 'path': 'galleries/2999001/2.jpg'},
        ],
      };

      final detail = NhentaiSource.parseGalleryDetail(
        detailJson,
        baseUrl: 'https://nhentai.net',
      );
      expect(detail.author, '社團：dagashiya · 畫師：misa wasabi');
      expect(detail.tags, contains('畫師:misa wasabi'));
      expect(detail.tags, contains('社團:dagashiya'));
      expect(detail.description, contains('#512345'));

      final pages = NhentaiSource.parseGalleryPages(
        detailJson,
        headers: const {'Referer': 'https://nhentai.net/'},
      );
      expect(pages.length, 2);
      expect(pages[0].imageUrl, 'https://i3.nhentai.net/galleries/2999001/1.jpg');
      expect(pages[1].imageUrl, 'https://i3.nhentai.net/galleries/2999001/2.jpg');
    });
  });

  group('WnacgSource offline parsing & top-pinned Artist/Group categories', () {
    test('pins 全部 and 無修正 at the very top of genreOptions and expands CN+EN uncensored queries', () {
      final src = WnacgSource();
      final genres = src.browseOptions.genreOptions;
      expect(genres[0].key, '');
      expect(genres[0].label, '全部');
      expect(genres[1].key, 'uncensored');
      expect(genres[1].label, '無修正');
      expect(genres.any((g) => g.key == 'artist'), isFalse);
      expect(genres.any((g) => g.key == 'group'), isFalse);
      expect(src.browseOptions.showFiltersDuringSearch, isTrue);
      expect(src.contentMode, AppContentMode.darkManga);

      expect(
        WnacgSource.buildSearchTerms(
          '',
          filter: const SourceBrowseFilter(genreKey: 'uncensored'),
        ),
        ['無修正', 'uncensored'],
      );
      expect(
        WnacgSource.buildSearchTerms(
          '純愛',
          filter: const SourceBrowseFilter(genreKey: 'uncensored'),
        ),
        ['純愛 無修正', '純愛 uncensored'],
      );
      expect(
        WnacgSource.buildSearchTerms('無修正'),
        ['無修正', 'uncensored'],
      );
    });

    test('normalizes quirky //// cover URLs, parses cards, detail & gallery JS', () {
      expect(
        WnacgSource.normalizeImageUrl(
          '////t4.qy0.ru/data/t/3443/23/cover.jpg',
          baseUrl: 'https://www.wnacg.com',
        ),
        'https://t4.qy0.ru/data/t/3443/23/cover.jpg',
      );

      const listHtml = '''
      <li class="li gallary_item">
        <div class="pic_box"><a href="/photos-index-aid-344323.html"><img src="//t4.qy0.ru/data/t/3443/23/01.jpg"></a></div>
        <div class="info">
          <div class="title"><a href="/photos-index-aid-344323.html" title="[社團A (畫師B)] 測試本 [漢化]">[社團A (畫師B)] 測試本</a></div>
          <div class="info_col">76張圖片， 創建於2026-12-15</div>
        </div>
      </li>
      ''';
      final albums = WnacgSource.parseAlbumListHtml(
        listHtml,
        baseUrl: 'https://www.wnacg.com',
      );
      expect(albums.length, 1);
      expect(albums.first.id, '344323');
      expect(albums.first.contentMode, AppContentMode.darkManga);
      expect(albums.first.author, '社團：社團A · 畫師：畫師B');
      expect(albums.first.lastUpdatedAt, '2026-12-15');
      expect(albums.first.coverUrl, 'https://t4.qy0.ru/data/t/3443/23/01.jpg');

      const detailHtml = '''
      <h2>[社團A (畫師B)] 測試本 [漢化]</h2>
      <div class="asTBcell uwthumb"><img src="////t4.qy0.ru/data/t/3443/23/cover.jpg"></div>
      <div class="asTBcell uwconn">
        <label>分類：同人誌 &amp; 漢化</label>
        <label>頁數：76P</label>
        <a class="tagshow" href="/albums-index-tag-漢化.html">漢化</a>
        <a class="tagshow" href="/albums-index-tag-全彩.html">全彩</a>
      </div>
      ''';
      final detail = WnacgSource.parseAlbumDetailHtml(
        detailHtml,
        url: 'https://www.wnacg.com/photos-index-aid-344323.html',
        baseUrl: 'https://www.wnacg.com',
      );
      expect(detail.coverUrl, 'https://t4.qy0.ru/data/t/3443/23/cover.jpg');
      expect(detail.tags, ['漢化', '全彩']);
      expect(detail.latestChapterTitle, '全一冊（76 頁）');

      const galleryJs = r'''
      var imglist = [
        { url: fast_img_host+"\/\/img5.qy0.ru\/data\/4136\/47\/0001.jpg?verify=abc", caption: "1"},
        { url: fast_img_host+"\/\/img5.qy0.ru\/data\/4136\/47\/0002.jpg?verify=def", caption: "2"},
        { url: "\/themes\/weitu\/images\/bg\/shoucang.jpg", caption: "promo"}
      ];
      ''';
      final pages = WnacgSource.parseGalleryImagesPayload(
        galleryJs,
        headers: const {'Referer': 'https://www.wnacg.com/'},
      );
      expect(pages.length, 2);
      expect(
        pages[0].imageUrl,
        'https://img5.qy0.ru/data/4136/47/0001.jpg?verify=abc',
      );
      expect(
        pages[1].imageUrl,
        'https://img5.qy0.ru/data/4136/47/0002.jpg?verify=def',
      );
    });

    test('parses mobile UA HTML layout (cate-*, id="Cover", dv-tag, document.writeln)', () {
      const mobileListHtml = '''
      <ul class="col_2" id="classify_container">
        <li class="cate-1">
          <a class="ImgA autoHeight" href="/photos-index-aid-413647.html">
            <img src="//t4.qy0.ru/data/t/4136/47/cover.jpg" width="100%"/>
          </a>
          <a class="txtA">[幻想社團 (測試畫師)] 手機版作品 [漢化]</a>
          <span class="info">76張圖片，創建於2026-12-15</span>
        </li>
      </ul>
      ''';
      final mobileAlbums = WnacgSource.parseAlbumListHtml(
        mobileListHtml,
        baseUrl: 'https://www.wnacg.com',
      );
      expect(mobileAlbums.length, 1);
      expect(mobileAlbums.first.id, '413647');
      expect(mobileAlbums.first.author, '社團：幻想社團 · 畫師：測試畫師');
      expect(mobileAlbums.first.lastUpdatedAt, '2026-12-15');

      const mobileDetailHtml = '''
      <div class="pic" id="Cover">
        <img src="////t4.qy0.ru/data/t/4136/47/cover.jpg" title="[幻想社團 (測試畫師)] 手機版作品 [漢化]">
      </div>
      <a class="dv-tag" href="/albums-index-tag-1.html">全彩</a>
      ''';
      final mobileDetail = WnacgSource.parseAlbumDetailHtml(
        mobileDetailHtml,
        url: 'https://www.wnacg.com/photos-index-aid-413647.html',
        baseUrl: 'https://www.wnacg.com',
      );
      expect(mobileDetail.coverUrl, 'https://t4.qy0.ru/data/t/4136/47/cover.jpg');
      expect(mobileDetail.title, '[幻想社團 (測試畫師)] 手機版作品 [漢化]');
      expect(mobileDetail.tags, ['全彩']);

      const mobileGalleryJs =
          r'document.writeln("var imglist = [{ url: fast_img_host+\"//img5.qy0.ru/data/4136/47/0000.jpg?verify=xyz\", caption: \"[0000]\"}];");';
      final mobilePages = WnacgSource.parseGalleryImagesPayload(
        mobileGalleryJs,
        headers: const {'Referer': 'https://www.wnacg.com/'},
      );
      expect(mobilePages.length, 1);
      expect(
        mobilePages.first.imageUrl,
        'https://img5.qy0.ru/data/4136/47/0000.jpg?verify=xyz',
      );
    });

    test('parses wnacg multi-chapter series (#dv-ch-list + pagination JSON)', () {
      const seriesHtml = '''
      <div class="dv-section dv-ch">
        <span class="dv-ch-cnt">共 15 話</span>
        <ul class="Drama autoHeight" id="dv-ch-list" data-aid="413505">
          <li data-chid="409351"><a href="/photos-slide-aid-409351-sid-413505.html" title="第1話《[社團A (畫師B)] 第一篇故事 [中國翻譯]》"><span>第 1 話</span></a></li>
          <li data-chid="411801"><a href="/photos-slide-aid-411801-sid-413505.html" title="第2話《[畫師B] 第二篇故事 [漢化]》"><span>第 2 話</span></a></li>
        </ul>
        <div class="dv-ch-more" id="dv-ch-more" data-sid="413505" data-order="asc" data-total="15" data-limit="12" data-page="1"></div>
      </div>
      ''';

      final chs = WnacgSource.parseSeriesChaptersHtml(
        seriesHtml,
        baseUrl: 'https://www.wnacg.com',
      );
      expect(chs.length, 2);
      expect(chs[0].id, 'wnacg_ch_409351');
      expect(chs[0].title, '第 1 話 第一篇故事');
      expect(chs[0].url, 'https://www.wnacg.com/photos-gallery-aid-409351.html');
      expect(chs[1].id, 'wnacg_ch_411801');

      final meta = WnacgSource.parseSeriesPaginationMeta(seriesHtml);
      expect(meta, isNotNull);
      expect(meta!.sid, '413505');
      expect(meta.total, 15);
      expect(meta.limit, 12);

      final page2 = WnacgSource.parseSeriesChaptersJson(
        {
          'code': 0,
          'total': 15,
          'list': [
            {'id': 409349, 'idx': 13, 'name': '[畫師B] 第十三篇 [漢化]'},
          ],
        },
        baseUrl: 'https://www.wnacg.com',
        startIndex: 12,
      );
      expect(page2.length, 1);
      expect(page2.first.id, 'wnacg_ch_409349');
      expect(page2.first.title, '第 13 話 第十三篇');
      expect(
        page2.first.url,
        'https://www.wnacg.com/photos-gallery-aid-409349.html',
      );
    });
  });

  group('3-mode isolation, hidden mock sources & drag-reorder persistence', () {
    test('hides mock sources by default and persists custom source order per mode', () async {
      final storage = MemoryLocalStorageService();
      final registry = SourceRegistry();
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      // Mock sources are hidden by default
      expect(settings.settings.showMockSources, isFalse);
      expect(
        settings.sourcesForCurrentMode.any((s) => s.isMockSource),
        isFalse,
      );

      // Reorder manga sources and verify persistence across reload
      final reordered = [
        'manhuagui',
        'mangadex',
        'mangacopy',
        'manhuaren',
        'linewebtoon',
        'guazi',
        'klz9',
      ];
      await settings.setSourceOrderForCurrentMode(reordered);
      expect(
        settings.sourcesForCurrentMode.map((s) => s.id).toList(),
        reordered,
      );

      final reloaded = storage.loadSettings();
      expect(reloaded.sourceOrderFor(AppContentMode.manga), reordered);

      // Switch to Dark Manga mode -> shows nhentai, wnacg, jmcomic, reorderable independently
      await settings.setContentMode(AppContentMode.darkManga);
      expect(
        settings.sourcesForCurrentMode.map((s) => s.id).toList(),
        ['nhentai', 'wnacg', 'jmcomic'],
      );
      await settings.setSourceOrderForCurrentMode(['wnacg', 'jmcomic', 'nhentai']);
      expect(
        settings.sourcesForCurrentMode.map((s) => s.id).toList(),
        ['wnacg', 'jmcomic', 'nhentai'],
      );

      // Manga order remains intact
      await settings.setContentMode(AppContentMode.manga);
      expect(
        settings.sourcesForCurrentMode.map((s) => s.id).toList(),
        reordered,
      );
    });

    test('isolates Bookshelf and History cleanly across all 3 content modes', () async {
      final storage = MemoryLocalStorageService();
      final registry = SourceRegistry();
      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      const m = Manga(
        id: 'm1',
        sourceId: 'mangacopy',
        title: '一般漫畫',
        url: 'https://example.com/m1',
        coverUrl: '',
        contentMode: AppContentMode.manga,
      );
      const n = Manga(
        id: 'n1',
        sourceId: 'bilinovel',
        title: '輕小說作品',
        url: 'https://example.com/n1',
        coverUrl: '',
        contentMode: AppContentMode.novel,
      );
      const d = Manga(
        id: 'd1',
        sourceId: 'nhentai',
        title: '暗黑漫作品',
        url: 'https://nhentai.net/g/1/',
        coverUrl: '',
        contentMode: AppContentMode.darkManga,
      );

      await bookshelf.toggleFavorite(m);
      await bookshelf.toggleFavorite(n);
      await bookshelf.toggleFavorite(d);
      await bookshelf.updateReadingProgress(
        manga: d,
        chapter: const Chapter(
          id: 'nh_1',
          title: '全一冊',
          url: 'https://nhentai.net/g/1/',
          index: 0,
        ),
        pageIndex: 3,
        totalPages: 24,
      );

      expect(
        bookshelf.favoritesForMode(contentMode: AppContentMode.manga).map((e) => e.manga.id),
        ['m1'],
      );
      expect(
        bookshelf.favoritesForMode(contentMode: AppContentMode.novel).map((e) => e.manga.id),
        ['n1'],
      );
      expect(
        bookshelf.favoritesForMode(contentMode: AppContentMode.darkManga).map((e) => e.manga.id),
        ['d1'],
      );
      expect(
        bookshelf.readingHistoryForMode(contentMode: AppContentMode.darkManga).length,
        1,
      );
      expect(
        bookshelf.readingHistoryForMode(contentMode: AppContentMode.manga),
        isEmpty,
      );
    });

    testWidgets('Bookshelf switches to Dark Manga mode & Settings puts Updates top and Sources collapsed bottom',
        (tester) async {
      final storage = MemoryLocalStorageService();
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

      // Tap 暗黑漫 pill on Bookshelf -> accept 18+ warning dialog on first entry
      await tester.tap(find.byKey(const ValueKey('bookshelf_mode_darkManga')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('dark_manga_warning_accept')));
      await tester.pumpAndSettle();
      expect(find.text('暗黑漫書架'), findsOneWidget);
      expect(find.text('暗黑歷史'), findsOneWidget);
      expect(find.text('搜暗黑'), findsOneWidget);

      // Open Settings tab
      await tester.tap(find.text('設定'));
      await tester.pumpAndSettle();

      // Cloud sync & User Guide & Reading preferences are placed at top
      expect(find.text('跨裝置雲端同步（Google 帳號）'), findsOneWidget);
      expect(find.text('使用說明與教學'), findsOneWidget);

      // Data Sources section is collapsed at the very bottom (Base URL input hidden until expanded)
      expect(find.text('儲存網域'), findsNothing);
      final settingsScrollable = find
          .descendant(
            of: find.byType(SettingsScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('版本資訊與 GitHub 更新'),
        250,
        scrollable: settingsScrollable,
      );
      expect(find.text('版本資訊與 GitHub 更新'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings_sources_expansion')),
        250,
        scrollable: settingsScrollable,
      );
      expect(find.text('資料來源與網域設定'), findsOneWidget);
      expect(find.text('儲存網域'), findsNothing);

      // Expanding reveals Base URL editor and Mock toggle
      await tester.drag(settingsScrollable, const Offset(0, -160));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings_sources_expansion')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('顯示測試資料來源（Mock）'),
        120,
        scrollable: settingsScrollable,
      );
      expect(find.text('顯示測試資料來源（Mock）'), findsOneWidget);
    });

    testWidgets('Dark manga detail screen turns Artist and Group into 1-tap search buttons',
        (tester) async {
      final storage = MemoryLocalStorageService();
      final registry = SourceRegistry(initialContentMode: AppContentMode.darkManga);
      final fakeDark = _FakeDarkMangaSource();
      registry.register(fakeDark);
      registry.setContentMode(AppContentMode.darkManga);
      registry.setActiveSource('nhentai');

      final settingsProvider = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      await settingsProvider.setContentMode(AppContentMode.darkManga);
      final bookshelfProvider = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final searchProvider = SearchProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final downloadProvider = DownloadProvider(
        downloadService: MemoryDownloadService(),
        sourceRegistry: registry,
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settingsProvider),
            ChangeNotifierProvider.value(value: bookshelfProvider),
            ChangeNotifierProvider.value(value: searchProvider),
            ChangeNotifierProvider.value(value: downloadProvider),
          ],
          child: const MaterialApp(
            home: MangaDetailScreen(manga: _FakeDarkMangaSource.sampleWork),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final artistBtn = find.byKey(const ValueKey('credit_artist_Misa Wasabi'));
      final groupBtn = find.byKey(const ValueKey('credit_group_Dagashiya'));
      expect(artistBtn, findsOneWidget);
      expect(groupBtn, findsOneWidget);

      // Tap Artist button -> pushes scoped SearchScreen and searches artist immediately
      await tester.tap(artistBtn);
      await tester.pumpAndSettle();

      expect(fakeDark.lastSearchedKeyword, 'Misa Wasabi');
      expect(fakeDark.lastSearchedGenre, 'artist');
      expect(find.text('[Misa Wasabi] 相關作品結果'), findsOneWidget);

      // Pop back to detail and tap Group button
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(groupBtn);
      await tester.pumpAndSettle();

      expect(fakeDark.lastSearchedKeyword, 'Dagashiya');
      expect(fakeDark.lastSearchedGenre, 'group');
      expect(find.text('[Dagashiya] 相關作品結果'), findsOneWidget);
    });
  });
}
