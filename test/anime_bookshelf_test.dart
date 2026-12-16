import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/anigamer_source.dart';
import 'package:minimal_manga_reader/sources/dm530_source.dart';
import 'package:minimal_manga_reader/sources/mikan_source.dart';
import 'package:minimal_manga_reader/sources/musehk_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/screens/bookshelf_screen.dart';
import 'package:minimal_manga_reader/ui/screens/reader_screen.dart';
import 'package:provider/provider.dart';

class _FakeHttpAdapter implements HttpClientAdapter {
  _FakeHttpAdapter(this.routes);

  final Map<String, String> routes;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    final body = routes[url] ?? '';
    return ResponseBody.fromString(body, 200);
  }
}

void main() {
  group('Anime Bookshelf Mode & Sources', () {
    test('SourceRegistry registers dm530, musehk, anigamer, and mikan under anime mode', () {
      final registry = SourceRegistry();
      final animeIds = registry.animeSources.map((s) => s.id).toList();
      expect(animeIds, containsAll(['dm530', 'musehk', 'anigamer', 'mikan']));
      expect(registry.shortLabelFor('dm530'), '風車動漫');
      expect(registry.shortLabelFor('musehk'), '木棉花HK');
      expect(registry.shortLabelFor('anigamer'), '動畫瘋');
      expect(registry.shortLabelFor('mikan'), '蜜柑計劃');

      registry.setContentMode(AppContentMode.anime);
      expect(registry.activeSource.contentMode, AppContentMode.anime);
    });

    test('ReaderSettings preserves AppContentMode.anime and activeAnimeSourceId', () {
      const settings = ReaderSettings(
        contentMode: AppContentMode.anime,
        activeAnimeSourceId: 'musehk',
      );
      final restored = ReaderSettings.fromJson(settings.toJson());
      expect(restored.contentMode, AppContentMode.anime);
      expect(restored.isAnimeMode, isTrue);
      expect(restored.activeAnimeSourceId, 'musehk');
      expect(restored.currentModeSourceId, 'musehk');
    });

    test('BookshelfProvider isolates anime favorites from manga, novel, and darkManga', () async {
      final storage = MemoryLocalStorageService();
      final registry = SourceRegistry();
      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      const animeItem = Manga(
        id: '20959',
        sourceId: 'dm530',
        title: '進擊的巨人第三季',
        url: 'https://dm530.org/show/20959.html',
        coverUrl: 'https://dm530.org/imgs/20959.jpg',
        contentMode: AppContentMode.anime,
      );
      const mangaItem = Manga(
        id: 'm1',
        sourceId: 'mangacopy',
        title: '測試漫畫',
        url: 'https://www.mangacopy.com/comic/m1',
        coverUrl: '',
        contentMode: AppContentMode.manga,
      );

      await bookshelf.toggleFavorite(animeItem);
      await bookshelf.toggleFavorite(mangaItem);

      final animeFavs = bookshelf.favoritesForMode(contentMode: AppContentMode.anime);
      expect(animeFavs.length, 1);
      expect(animeFavs.first.manga.title, '進擊的巨人第三季');
      expect(
        bookshelf.favoritesForMode(contentMode: AppContentMode.manga).length,
        1,
      );
      expect(
        bookshelf.favoritesForMode(contentMode: AppContentMode.novel).isEmpty,
        isTrue,
      );
      expect(
        bookshelf.favoritesForMode(contentMode: AppContentMode.darkManga).isEmpty,
        isTrue,
      );
    });

    test('Anime source parsers extract catalog and episodes cleanly', () async {
      final dmDio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter({
          'https://dm530.org/catalog?page=1': '''
<ul><li>
  <a href="/show/20959.html"><img src="/thumbnails/20959.jpg" alt="进击的巨人第三季"/></a>
  <a href="/show/20959.html"><h6>进击的巨人第三季</h6></a>
  <p>简介</p>
</li></ul>''',
          'https://dm530.org/show/20959.html': '''
<div class="ep-panel mb-3"><ul>
  <li class="play-col"><a title='第2集' href='/watch/1002.html'>第2集</a></li>
  <li class="play-col"><a title='第1集' href='/watch/1001.html'>第1集</a></li>
</ul></div>''',
        });
      final dm530 = Dm530Source(dio: dmDio);
      final dmList = await dm530.browseManga();
      expect(dmList.length, 1);
      expect(dmList.first.contentMode, AppContentMode.anime);
      final dmEps = await dm530.getChapterList(dmList.first.url);
      expect(dmEps.map((e) => e.title).toList(), ['第1集', '第2集']);

      final ytData = jsonEncode({
        'contents': {
          'lockupViewModel': {
            'contentId': 'PLtest123',
            'contentImage': {
              'collectionThumbnailViewModel': {
                'primaryThumbnail': {
                  'thumbnailViewModel': {
                    'image': {
                      'sources': [
                        {'url': 'https://i.ytimg.com/vi/abc/hqdefault.jpg'}
                      ]
                    },
                    'overlays': [
                      {
                        'thumbnailOverlayBadgeViewModel': {
                          'thumbnailBadges': [
                            {
                              'thumbnailBadgeViewModel': {'text': '12 部影片'}
                            }
                          ]
                        }
                      }
                    ]
                  }
                }
              }
            },
            'metadata': {
              'lockupMetadataViewModel': {
                'title': {'content': '鋼鍊FA｜Muse木棉花'}
              }
            }
          }
        }
      });
      final museDio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter({
          'https://www.youtube.com/@MuseHK/playlists':
              '<script>var ytInitialData = $ytData;</script>',
          'https://www.youtube.com/playlist?list=PLtest123':
              '<script>var ytInitialData = {"contents":[{"playlistVideoRenderer":{"videoId":"vid01","title":{"runs":[{"text":"第01話"}]}}}]};</script>',
        });
      final muse = MuseHkSource(dio: museDio);
      final museList = await muse.browseManga();
      expect(museList.length, 1);
      expect(museList.first.title, '鋼鍊FA｜Muse木棉花');
      final museEps = await muse.getChapterList(museList.first.url);
      expect(museEps.length, 1);
      expect(museEps.first.url, 'https://www.youtube.com/watch?v=vid01&list=PLtest123');

      final gamerDio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter({
          'https://ani.gamer.com.tw/animeList.php?page=1&sort=1': '''
<a href='animeRef.php?sn=114188' class='theme-list-main'>
  <img data-src='https://p2.bahamut.com.tw/B/ACG/c/62/0000148362.JPG' alt='闇機'>
  <p class='theme-name'>闇機 DARK MACHINE</p>
  <p class='theme-time'>年份：2026/10</p>
  <span class='theme-number'>共10集</span>
</a>''',
          'https://ani.gamer.com.tw/animeRef.php?sn=114188': '''
<section class="season"><ul>
  <li><a href="?sn=51930">1</a></li>
  <li><a href="?sn=51931">2</a></li>
</ul></section>''',
        });
      final gamer = AniGamerSource(dio: gamerDio);
      final gamerList = await gamer.browseManga();
      expect(gamerList.length, 1);
      expect(gamerList.first.title, '闇機 DARK MACHINE');
      final gamerEps = await gamer.getChapterList(gamerList.first.url);
      expect(gamerEps.length, 2);
      expect(gamerEps.first.url, 'https://ani.gamer.com.tw/animeVideo.php?sn=51930');

      final mikanDio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter({
          'https://mikanani.me/': '''
<li>
  <span data-src="/images/Bangumi/202610/test.jpg" data-bangumiid="4056"></span>
  <div class="an-info"><div class="date-text">2026/12/09 更新</div>
  <a href="/Home/Bangumi/4056" class="an-text" title="轉生就是劍 第二季">轉生就是劍 第二季</a></div>
</li>''',
          'https://mikanani.me/Home/Bangumi/4056': '''
<p class="bangumi-title">轉生就是劍 第二季</p>
<a class="magnet-link-wrap" href="/Home/Episode/ep2">[ANi] - 02</a>
<a class="magnet-link-wrap" href="/Home/Episode/ep1">[ANi] - 01</a>''',
        });
      final mikan = MikanSource(dio: mikanDio);
      final mikanList = await mikan.browseManga();
      expect(mikanList.length, 1);
      expect(mikanList.first.id, '4056');
      final mikanEps = await mikan.getChapterList(mikanList.first.url);
      expect(mikanEps.length, 2);
      expect(mikanEps.first.url, 'https://mikanani.me/Home/Episode/ep1');
    });

    testWidgets('BookshelfScreen places 動畫區 between 輕小說 and 暗黑漫 and switches cleanly', (tester) async {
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

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<BookshelfProvider>.value(value: bookshelf),
          ],
          child: const MaterialApp(
            home: BookshelfScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final mangaPos = tester.getTopLeft(find.byKey(const ValueKey('bookshelf_mode_manga')));
      final novelPos = tester.getTopLeft(find.byKey(const ValueKey('bookshelf_mode_novel')));
      final animePos = tester.getTopLeft(find.byKey(const ValueKey('bookshelf_mode_anime')));
      final darkPos = tester.getTopLeft(find.byKey(const ValueKey('bookshelf_mode_darkManga')));

      expect(mangaPos.dx, lessThan(novelPos.dx));
      expect(novelPos.dx, lessThan(animePos.dx));
      expect(animePos.dx, lessThan(darkPos.dx));

      await tester.tap(find.byKey(const ValueKey('bookshelf_mode_anime')));
      await tester.pumpAndSettle();

      expect(settings.contentMode, AppContentMode.anime);
      expect(find.text('動畫書架'), findsOneWidget);
      expect(find.text('動畫書架目前是空的'), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_dm530')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_musehk')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_anigamer')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_mikan')), findsOneWidget);
    });

    test('resolveWebtoonWidth caps wide desktop screens comfortably', () {
      const desktop = Size(1920, 1080);
      final wFull = ReaderScreen.resolveWebtoonWidth(
        desktop,
        const ReaderSettings(webtoonAspectMode: WebtoonAspectMode.fullWidth),
      );
      expect(wFull, lessThanOrEqualTo(920));
      final w9x16 = ReaderScreen.resolveWebtoonWidth(
        desktop,
        const ReaderSettings(webtoonAspectMode: WebtoonAspectMode.ratio9x16),
      );
      expect(w9x16, lessThanOrEqualTo(560));
    });

    test('Reading latest updated chapter dismisses NEW and 新 badges cleanly', () async {
      final storage = MemoryLocalStorageService();
      final registry = SourceRegistry();
      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      final today = DateTime.now().toIso8601String().substring(0, 10);
      final manga = Manga(
        id: 'upd1',
        sourceId: 'mock',
        title: '更新作品',
        url: 'https://example.com/upd1',
        coverUrl: '',
        lastUpdatedAt: today,
      );
      const ch1 = Chapter(id: 'c1', title: '第1話', url: 'https://example.com/1', index: 0);
      const ch2 = Chapter(id: 'c2', title: '第2話', url: 'https://example.com/2', index: 1);

      await bookshelf.toggleFavorite(manga, knownChapters: const [ch1]);
      await bookshelf.syncDetailMetadata(manga: manga, chapters: const [ch1, ch2]);

      var prog = bookshelf.getProgress(manga)!;
      expect(prog.hasNewChapters, isTrue);
      expect(prog.isRecentlyUpdated, isTrue);

      // Reading the latest chapter (ch2) clears both NEW and 新 badges.
      await bookshelf.updateReadingProgress(
        manga: manga,
        chapter: ch2,
        pageIndex: 0,
        totalPages: 10,
        totalChapterCount: 2,
        latestChapterTitle: ch2.title,
        isLatestChapter: true,
      );

      prog = bookshelf.getProgress(manga)!;
      expect(prog.hasNewChapters, isFalse);
      expect(prog.newChapterIds, isEmpty);
      expect(prog.hasReadLatest, isTrue);
      expect(prog.isRecentlyUpdated, isFalse);
    });
  });
}
