import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/constants/app_constants.dart';
import 'package:minimal_manga_reader/core/platform/web_platform_info.dart';
import 'package:minimal_manga_reader/core/reader/reading_mode_detector.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/manga_page.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/models/reading_progress.dart';
import 'package:minimal_manga_reader/models/source_browse.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/cloud_sync_service.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/guazi_source.dart';
import 'package:minimal_manga_reader/sources/manga_source.dart';
import 'package:minimal_manga_reader/sources/manhuagui_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/screens/reader_screen.dart';
import 'package:minimal_manga_reader/ui/screens/user_guide_screen.dart';
import 'package:minimal_manga_reader/ui/widgets/desktop_content_frame.dart';
import 'package:minimal_manga_reader/ui/widgets/web_onboarding_dialog.dart';
import 'package:provider/provider.dart';

void main() {
  group('ReadingModeDetector (auto-switch 條漫 vs 日漫)', () {
    test('detects webtoon sources and tags as ReadingMode.webtoon', () {
      const lineComic = Manga(
        id: 'lw1',
        sourceId: 'linewebtoon',
        title: '神之塔',
        url: 'https://www.webtoons.com/1',
        coverUrl: '',
      );
      const taggedKorean = Manga(
        id: 'mc1',
        sourceId: 'mangacopy',
        title: '我獨自升級',
        url: 'https://www.mangacopy.com/comic/solo',
        coverUrl: '',
        tags: ['韓漫', '全彩', '奇幻'],
      );
      expect(ReadingModeDetector.detect(lineComic), ReadingMode.webtoon);
      expect(ReadingModeDetector.detect(taggedKorean), ReadingMode.webtoon);
    });

    test(
        'defaults autoSwitchReadingMode to manual (false), avoids prose false positives, and detects via page image aspect ratios',
        () {
      expect(const ReaderSettings().autoSwitchReadingMode, isFalse);
      expect(ReaderSettings.fromJson(const {}).autoSwitchReadingMode, isFalse);

      // Prose words like "少年" / "日本" in description must NOT cause false flips.
      const proseOnly = Manga(
        id: 'k_manhwa',
        sourceId: 'manhuaren',
        title: '無標籤作品',
        url: 'https://www.manhuaren.com/k/',
        coverUrl: '',
        description: '一名少年穿越到異世界並展開全彩冒險',
        tags: ['奇幻', '冒險'],
      );
      expect(ReadingModeDetector.detect(proseOnly), isNull);

      // Tall vertical webtoon strip (800 x 3200 -> ratio 4.0) => webtoon.
      expect(
        ReadingModeDetector.detectFromPageSizes(
          const [Size(800, 3200), Size(800, 2800)],
          totalPages: 18,
        ),
        ReadingMode.webtoon,
      );

      // Standard Japanese manga pages (1060 x 1500 -> ratio 1.41) => manga.
      expect(
        ReadingModeDetector.detectFromPageSizes(
          const [Size(1060, 1500), Size(1060, 1500), Size(2120, 1500)],
          totalPages: 24,
        ),
        ReadingMode.manga,
      );

      // Sliced short-tile webtoon with 90 slices stays indeterminate instead of misclassifying as manga.
      expect(
        ReadingModeDetector.detectFromPageSizes(
          const [Size(800, 1200), Size(800, 1200)],
          totalPages: 90,
        ),
        isNull,
      );
    });

    test('detects Japanese / dark manga sources and tags as ReadingMode.manga', () {
      const klzWork = Manga(
        id: 'k1',
        sourceId: 'klz9',
        title: 'ワンピース',
        url: 'https://jestful.net/k1',
        coverUrl: '',
      );
      const darkWork = Manga(
        id: 'nh1',
        sourceId: 'nhentai',
        title: 'Sample Doujin',
        url: 'https://nhentai.net/g/12345/',
        coverUrl: '',
        contentMode: AppContentMode.darkManga,
      );
      const jpManga = Manga(
        id: 'mc2',
        sourceId: 'mangacopy',
        title: '葬送的芙莉蓮',
        url: 'https://www.mangacopy.com/comic/frieren',
        coverUrl: '',
        tags: ['日漫', '冒險'],
      );

      expect(ReadingModeDetector.detect(klzWork), ReadingMode.manga);
      expect(ReadingModeDetector.detect(darkWork), ReadingMode.manga);
      expect(ReadingModeDetector.detect(jpManga), ReadingMode.manga);
    });

    test('falls back to default when indeterminate or autoSwitch is disabled', () {
      const generic = Manga(
        id: 'g1',
        sourceId: 'mangacopy',
        title: '無標籤作品',
        url: 'https://www.mangacopy.com/comic/g1',
        coverUrl: '',
      );
      const webtoon = Manga(
        id: 'lw2',
        sourceId: 'line_webtoon',
        title: '條漫作品',
        url: 'https://www.webtoons.com/2',
        coverUrl: '',
      );

      expect(
        ReadingModeDetector.resolve(
          manga: generic,
          fallback: ReadingMode.manga,
          autoSwitch: true,
        ),
        ReadingMode.manga,
      );
      expect(
        ReadingModeDetector.resolve(
          manga: webtoon,
          fallback: ReadingMode.manga,
          autoSwitch: false,
        ),
        ReadingMode.manga,
      );
    });
  });

  group('WebPlatformInfo User-Agent classification & Web Onboarding Dialog', () {
    test('classifies iOS Safari, iOS Chrome, iPadOS, Android, and Desktop accurately', () {
      expect(
        WebPlatformInfo.classifyUserAgent(
          'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1',
        ),
        WebClientPlatform.iosSafari,
      );
      expect(
        WebPlatformInfo.classifyUserAgent(
          'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/128.0.0.0 Mobile/15E148 Safari/604.1',
        ),
        WebClientPlatform.iosOtherBrowser,
      );
      expect(
        WebPlatformInfo.classifyUserAgent(
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15',
          maxTouchPoints: 5,
        ),
        WebClientPlatform.iosSafari,
      );
      expect(
        WebPlatformInfo.classifyUserAgent(
          'Mozilla/5.0 (Linux; Android 14; SM-F9560) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36',
        ),
        WebClientPlatform.android,
      );
      expect(
        WebPlatformInfo.classifyUserAgent(
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
        ),
        WebClientPlatform.desktop,
      );
    });

    testWidgets('Apple iOS onboarding opens UserGuideScreen and marks seen',
        (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry();
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: settings,
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showWebOnboardingDialog(
                    ctx,
                    overridePlatform: WebClientPlatform.iosSafari,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Apple 裝置使用建議'), findsOneWidget);
      expect(find.text('查看加入主畫面教學'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('web_onboarding_guide_btn')));
      await tester.pumpAndSettle();

      expect(find.byType(UserGuideScreen), findsOneWidget);
      expect(settings.settings.hasSeenWebOnboarding, isTrue);
    });

    testWidgets('Android onboarding shows 1-click APK download button',
        (tester) async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry();
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: settings,
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showWebOnboardingDialog(
                    ctx,
                    overridePlatform: WebClientPlatform.android,
                    resolveApkUrl: () async =>
                        'https://github.com/milo0924-apps/minimal_manga_reader/releases/latest',
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Android 建議安裝 APK'), findsOneWidget);
      expect(find.text('一鍵下載安裝 APK'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('web_onboarding_dismiss_btn')));
      await tester.pumpAndSettle();
      expect(settings.settings.hasSeenWebOnboarding, isTrue);
    });
  });

  group('Custom Web Browser Homepage & Ultrawide Desktop Layout', () {
    test('SettingsProvider saves, persists, and resets custom webHomeUrls per mode', () async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry();
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      expect(
        settings.settings.webHomeUrlFor(AppContentMode.manga),
        AppConstants.defaultWebBrowserUrl,
      );

      await settings.setWebHomeUrlFor(AppContentMode.manga, 'www.manhuagui.com');
      expect(
        settings.settings.webHomeUrlFor(AppContentMode.manga),
        'https://www.manhuagui.com',
      );
      // Other modes stay independent
      expect(
        settings.settings.webHomeUrlFor(AppContentMode.novel),
        AppConstants.defaultNovelWebBrowserUrl,
      );

      // JSON round-trip
      final restored = ReaderSettings.fromJson(settings.settings.toJson());
      expect(
        restored.webHomeUrlFor(AppContentMode.manga),
        'https://www.manhuagui.com',
      );

      await settings.resetWebHomeUrlFor(AppContentMode.manga);
      expect(
        settings.settings.webHomeUrlFor(AppContentMode.manga),
        AppConstants.defaultWebBrowserUrl,
      );
    });

    test('ReaderScreen.resolveWebtoonWidth caps ultrawide desktop while preserving Z Fold 6', () {
      const ultrawide = Size(3440, 1440);
      const zFold6 = Size(717, 834);

      expect(
        ReaderScreen.resolveWebtoonWidth(
          ultrawide,
          const ReaderSettings(webtoonAspectMode: WebtoonAspectMode.fullWidth),
        ),
        920.0,
      );
      expect(
        ReaderScreen.resolveWebtoonWidth(
          zFold6,
          const ReaderSettings(webtoonAspectMode: WebtoonAspectMode.fullWidth),
        ),
        717.0,
      );
    });

    testWidgets('DesktopContentFrame constrains content width on 3440px ultrawide viewport',
        (tester) async {
      tester.view.physicalSize = const Size(3440, 1440);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: DesktopContentFrame(
              maxWidth: 1140,
              child: SizedBox.expand(key: ValueKey('inner_box')),
            ),
          ),
        ),
      );

      final size = tester.getSize(find.byKey(const ValueKey('inner_box')));
      expect(size.width, 1140.0);
    });

    test('App always boots safely into Manga Bookshelf even if last session was Dark Manga', () async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      await storage.saveSettings(
        const ReaderSettings(
          contentMode: AppContentMode.darkManga,
          acceptedDarkMangaWarning: true,
        ),
      );

      final registry = SourceRegistry();
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      // Cold start always defaults to Manga mode (privacy guard).
      expect(settings.contentMode, AppContentMode.manga);
      expect(registry.contentMode, AppContentMode.manga);

      // Cloud sync / backup restore also never yanks the screen into Dark Manga.
      await settings.restoreSettings(
        const ReaderSettings(
          contentMode: AppContentMode.darkManga,
          acceptedDarkMangaWarning: true,
          doublePageSpread: true,
        ),
      );
      expect(settings.contentMode, AppContentMode.manga);
      expect(settings.settings.doublePageSpread, isTrue);
    });
  });

  group('Bookshelf cover date vs Detail page date symmetry', () {
    test(
        'syncDetailMetadata & checkForUpdates heal polluted refresh-day date back to real release date',
        () async {
      final storage = MemoryLocalStorageService();
      await storage.init();

      final realReleaseDate = DateTime.now().subtract(const Duration(days: 7));
      final realDateStr =
          '${realReleaseDate.year.toString().padLeft(4, '0')}-'
          '${realReleaseDate.month.toString().padLeft(2, '0')}-'
          '${realReleaseDate.day.toString().padLeft(2, '0')}';
      final today = DateTime.now();
      final todayStr = '${today.year.toString().padLeft(4, '0')}-'
          '${today.month.toString().padLeft(2, '0')}-'
          '${today.day.toString().padLeft(2, '0')}';

      final fakeSource = _FakeDatedSource(
        sourceId: 'manhuaren',
        realDate: realDateStr,
        chapters: [
          const Chapter(
            id: 'ch1',
            title: '第57.1话',
            url: 'https://www.manhuaren.com/m1/',
            index: 0,
          ),
          Chapter(
            id: 'ch2',
            title: '第57.2话 试看',
            url: 'https://www.manhuaren.com/m2/',
            index: 1,
            publishedAt: realDateStr,
          ),
        ],
      );

      final registry = _FakeSourceRegistry(fakeSource);
      const manga = Manga(
        id: 'manhua-yinyangshi',
        sourceId: 'manhuaren',
        title: '最强阴阳师的异世界转生记',
        url: 'https://www.manhuaren.com/manhua-yinyangshi/',
        coverUrl: '',
        lastUpdatedAt: '2099-12-31', // polluted earlier
      );

      // 1. Seed a bookshelf entry polluted with today's refresh date while real chapter date is 7 days ago.
      await storage.saveProgress(
        ReadingProgress(
          manga: manga.copyWith(lastUpdatedAt: todayStr),
          isFavorite: true,
          knownChapterCount: 1,
          latestChapterTitle: '第57.1话',
          latestChapterDate: todayStr,
          updatedAt: DateTime(2026, 12, 16, 10, 0),
        ),
      );

      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      // Pull-to-refresh discovers ch2 (published realDateStr) -> MUST store realDateStr, NOT todayStr!
      final found = await bookshelf.checkForUpdates(contentMode: AppContentMode.manga);
      expect(found, 1);
      final afterRefresh = bookshelf.getProgress(manga)!;
      expect(afterRefresh.effectiveLastUpdatedDate, realDateStr);
      expect(afterRefresh.manga.normalizedUpdatedDate, realDateStr);

      // 2. Even if an entry was already polluted with a future/wrong date, opening Detail heals it.
      await storage.saveProgress(
        afterRefresh.copyWith(
          manga: manga.copyWith(lastUpdatedAt: todayStr),
          latestChapterDate: todayStr,
        ),
      );
      final reloaded = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      await reloaded.syncDetailMetadata(
        manga: manga.copyWith(lastUpdatedAt: realDateStr),
        chapters: fakeSource.chapters,
      );
      final afterDetail = reloaded.getProgress(manga)!;
      expect(afterDetail.effectiveLastUpdatedDate, realDateStr);
      expect(afterDetail.manga.normalizedUpdatedDate, realDateStr);
    });

    test(
        'CloudSyncService lets a newly healed local date overwrite an older polluted cloud date',
        () {
      const manga = Manga(
        id: 'manhua-yinyangshi',
        sourceId: 'manhuaren',
        title: '最强阴阳师的异世界转生记',
        url: 'https://www.manhuaren.com/manhua-yinyangshi/',
        coverUrl: '',
      );
      final localHealed = CloudSyncSnapshot(
        entries: [
          ReadingProgress(
            manga: manga.copyWith(lastUpdatedAt: '2026-12-09'),
            isFavorite: true,
            knownChapterCount: 54,
            latestChapterDate: '2026-12-09',
            updatedAt: DateTime(2026, 12, 16, 19, 0),
          ),
        ],
        deletedAtByKey: const {},
        updatedAt: DateTime(2026, 12, 16, 19, 0),
      );
      final remotePolluted = CloudSyncSnapshot(
        entries: [
          ReadingProgress(
            manga: manga.copyWith(lastUpdatedAt: '2026-12-16'),
            isFavorite: true,
            knownChapterCount: 54,
            latestChapterDate: '2026-12-16',
            updatedAt: DateTime(2026, 12, 16, 18, 0),
          ),
        ],
        deletedAtByKey: const {},
        updatedAt: DateTime(2026, 12, 16, 18, 0),
      );

      final merged = CloudSyncService.mergeSnapshots(
        local: localHealed,
        remote: remotePolluted,
      );
      expect(merged.entries.single.effectiveLastUpdatedDate, '2026-12-09');
    });

    test('Manhuagui and Guazi chapter parsers attach detail release date to newest chapter', () {
      const mhgHtml = '''
        <span class="red">更新于：2026-12-09</span>
        <h4><span>单话</span></h4>
        <div class="chapter-list">
          <ul>
            <li><a href="/comic/123/200.html" title="第2话"></a></li>
            <li><a href="/comic/123/100.html" title="第1话"></a></li>
          </ul>
        </div>
      ''';
      final mhgChapters = ManhuaguiSource.parseChaptersFromHtml(
        html: mhgHtml,
        baseUrl: 'https://www.manhuagui.com',
      );
      expect(mhgChapters.length, 2);
      expect(mhgChapters.last.title, '第2话');
      expect(mhgChapters.last.publishedAt, '2026-12-09');

      const guaziHtml = '''
        <script type="application/ld+json">{"dateModified":"2026-12-08"}</script>
        <div data-mobile-chapter-list>
          <a href="/chapter.php?id=20"><span>第2话</span></a>
          <a href="/chapter.php?id=10"><span>第1话</span></a>
        </div>
      ''';
      final guaziChapters = GuaziSource.parseChapterListHtml(
        guaziHtml,
        baseUrl: 'https://www.guazimh.com',
      );
      expect(guaziChapters.length, 2);
      expect(guaziChapters.last.publishedAt, '2026-12-08');
    });
  });
}

class _FakeSourceRegistry extends SourceRegistry {
  _FakeSourceRegistry(this._fake);

  final MangaSource _fake;

  @override
  MangaSource? getById(String id) => id == _fake.id ? _fake : super.getById(id);

  @override
  MangaSource resolve(String id) => id == _fake.id ? _fake : super.resolve(id);
}

class _FakeDatedSource extends MangaSource {
  _FakeDatedSource({
    required this.sourceId,
    required this.realDate,
    required this.chapters,
  });

  final String sourceId;
  final String realDate;
  final List<Chapter> chapters;

  @override
  String get id => sourceId;

  @override
  String get name => 'Fake Dated Source';

  @override
  String get baseUrl => 'https://example.com';

  @override
  set baseUrl(String value) {}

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
        id: 'manhua-yinyangshi',
        sourceId: sourceId,
        title: '最强阴阳师的异世界转生记',
        url: url,
        coverUrl: '',
        lastUpdatedAt: realDate,
      );

  @override
  Future<List<Chapter>> getChapterList(String url) async => chapters;

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) async => const [];
}
