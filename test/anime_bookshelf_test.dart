import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/video/anime_player_html_builder.dart';
import 'package:minimal_manga_reader/models/anime_video_source.dart';
import 'package:minimal_manga_reader/models/chapter.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/models/source_browse.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/search_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/anime1_ai_source.dart';
import 'package:minimal_manga_reader/sources/anione_source.dart';
import 'package:minimal_manga_reader/sources/dm530_source.dart';
import 'package:minimal_manga_reader/sources/girigiri_source.dart';
import 'package:minimal_manga_reader/sources/musehk_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';
import 'package:minimal_manga_reader/ui/screens/anime_player_screen.dart';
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
  group('Anime Bookshelf Mode, Direct Stream Extraction & Inline Player', () {
    test(
        'SourceRegistry keeps only direct-playable anime sources (girigiri, dm530, musehk) and removes anigamer/mikan',
        () {
      final registry = SourceRegistry();
      final mangaIds = registry.mangaSources.map((s) => s.id).toList();
      expect(mangaIds.take(3).toList(), ['manhuaren', 'manhuagui', 'mangacopy']);
      expect(registry.activeMangaSourceId, 'manhuaren');

      final animeIds = registry.animeSources.map((s) => s.id).toList();
      expect(animeIds, ['girigiri', 'dm530', 'musehk', 'anione', 'anime1ai']);
      expect(registry.getById('anigamer'), isNull);
      expect(registry.getById('mikan'), isNull);
      expect(registry.shortLabelFor('girigiri'), 'GiriGiri');
      expect(registry.shortLabelFor('dm530'), '風車動漫');
      expect(registry.shortLabelFor('musehk'), '木棉花HK');
      expect(registry.shortLabelFor('anione'), 'Ani-One');
      expect(registry.shortLabelFor('anime1ai'), 'Anime1.ai');

      registry.setContentMode(AppContentMode.anime);
      expect(registry.activeSource.contentMode, AppContentMode.anime);
      expect(registry.activeSource.id, 'girigiri');
    });

    test(
        'ReaderSettings preserves AppContentMode.anime and migrates removed anime source IDs to girigiri',
        () {
      const settings = ReaderSettings(
        contentMode: AppContentMode.anime,
        activeAnimeSourceId: 'musehk',
      );
      final restored = ReaderSettings.fromJson(settings.toJson());
      expect(restored.contentMode, AppContentMode.anime);
      expect(restored.isAnimeMode, isTrue);
      expect(restored.activeAnimeSourceId, 'musehk');
      expect(restored.currentModeSourceId, 'musehk');

      final migratedAniGamer = ReaderSettings.fromJson({
        'activeAnimeSourceId': 'anigamer',
      });
      expect(migratedAniGamer.activeAnimeSourceId, 'girigiri');

      final migratedMikan = ReaderSettings.fromJson({
        'activeAnimeSourceId': 'mikan',
      });
      expect(migratedMikan.activeAnimeSourceId, 'girigiri');
    });

    test(
        'GirigiriSource parses catalog, prefers cht Traditional Chinese line, and returns direct .m3u8 streams',
        () async {
      final giriDio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter({
          'https://m3u8.girigirilove.com/api.php/Vod/get_list?offset=0&limit=24':
              jsonEncode({
            'code': 1,
            'info': {
              'total': 1,
              'rows': [
                {
                  'vod_id': 26879,
                  'vod_name': '葬送的芙莉莲 第二季',
                  'vod_pic': 'upload/vod/20260928/frieren.webp',
                  'vod_remarks': '已完结',
                  'vod_class': '奇幻,冒险',
                  'vod_year': '2026',
                  'vod_area': '日本',
                  'vod_time': 1797402271,
                  'vod_isend': 1,
                }
              ],
            },
          }),
          'https://m3u8.girigirilove.com/api.php/Vod/get_detail?vod_id=26879':
              jsonEncode({
            'code': 1,
            'info': {
              'vod_id': 26879,
              'vod_name': '葬送的芙莉莲 第二季',
              'vod_pic': 'https://jpg.girigirilove.net/upload/vod/frieren.webp',
              'vod_remarks': '已完结',
              'vod_time': 1797402271,
              'vod_play_from': r'chs$$$cht',
              'vod_play_url':
                  r'01$https://akua.girigirilove.com/chs/01.m3u8#02$https://akua.girigirilove.com/chs/02.m3u8$$$01$https://akua.girigirilove.com/cht/01.m3u8#02$https://akua.girigirilove.com/cht/02.m3u8',
            },
          }),
          'https://m3u8.girigirilove.com/api.php/App2/weekList': jsonEncode({
            'code': 1,
            'info': [
              {
                'id': 1,
                'week': 1,
                'video': [
                  {
                    'vod_id': 27235,
                    'vod_name': '七龙珠超：比鲁斯',
                    'vod_time': '更新至10集 / 23點30分',
                    'vod_pic':
                        'https://jpg.girigirilove.com/upload/vod/20261012-1/db.webp',
                  }
                ],
              },
              {
                'id': 3,
                'week': 3,
                'video': [
                  {
                    'vod_id': 27211,
                    'vod_name': 'Re：从零开始 &amp; 异世界',
                    'vod_time': '完结',
                    'vod_pic': 'upload/vod/rezero.webp',
                  }
                ],
              },
            ],
          }),
        });

      final giri = GirigiriSource(dio: giriDio);
      // Verify '本季新番' ('season') appears right after '評分最高' ('score').
      expect(
        giri.browseOptions.sortOptions.map((s) => s.key).toList(),
        ['', 'hits', 'score', 'season'],
      );
      expect(giri.browseOptions.sortOptions.last.label, '本季新番');

      // Normal sorts hide weekday chips; 'season' reveals 全部新番 + 週一..週日新番.
      final defaultGenreKeys =
          giri.browseOptions.genreOptionsForSort('').map((g) => g.key).toList();
      expect(defaultGenreKeys.any((k) => k.startsWith('weekday:')), isFalse);

      final seasonGenreKeys = giri.browseOptions
          .genreOptionsForSort('season')
          .map((g) => g.key)
          .toList();
      expect(
        seasonGenreKeys,
        [
          '',
          'weekday:1',
          'weekday:2',
          'weekday:3',
          'weekday:4',
          'weekday:5',
          'weekday:6',
          'weekday:7',
        ],
      );

      // Selecting '本季新番' with empty genreKey loads all seasonal anime ordered by weekday.
      final allSeasonList = await giri.browseManga(
        filter: const SourceBrowseFilter(sortKey: 'season'),
      );
      expect(allSeasonList.map((m) => m.id).toList(), ['27235', '27211']);

      final monList = await giri.browseManga(
        filter: const SourceBrowseFilter(
          sortKey: 'season',
          genreKey: 'weekday:1',
        ),
      );
      expect(monList.length, 1);
      expect(monList.first.id, '27235');
      expect(monList.first.title, '七龙珠超：比鲁斯');
      expect(monList.first.latestChapterTitle, '更新至10集 / 23點30分');

      final wedList = await giri.browseManga(
        filter: const SourceBrowseFilter(
          sortKey: 'season',
          genreKey: 'weekday:3',
        ),
      );
      expect(wedList.length, 1);
      expect(wedList.first.title, 'Re：从零开始 & 异世界');
      expect(wedList.first.coverUrl, 'https://jpg.girigirilove.com/upload/vod/rezero.webp');

      // SearchProvider automatically resets incompatible genreKey when toggling 'season'.
      final searchRegistry = SourceRegistry()
        ..register(giri)
        ..setContentMode(AppContentMode.anime)
        ..setActiveSource('girigiri');
      final searchProvider = SearchProvider(
        storage: MemoryLocalStorageService(),
        sourceRegistry: searchRegistry,
      );
      await searchProvider.setSortKey('season');
      await searchProvider.setGenreKey('weekday:3');
      expect(searchProvider.activeFilter.sortKey, 'season');
      expect(searchProvider.activeFilter.genreKey, 'weekday:3');
      await searchProvider.setSortKey('');
      expect(searchProvider.activeFilter.sortKey, '');
      expect(searchProvider.activeFilter.genreKey, '');

      final list = await giri.browseManga();
      expect(list.length, 1);
      expect(list.first.id, '26879');
      expect(list.first.sourceId, 'girigiri');
      expect(list.first.contentMode, AppContentMode.anime);
      expect(
        list.first.coverUrl,
        'https://jpg.girigirilove.com/upload/vod/20260928/frieren.webp',
      );
      expect(list.first.lastUpdatedAt, isNotNull);

      final detail = await giri.getMangaDetail(list.first.url);
      expect(
        detail.coverUrl,
        'https://jpg.girigirilove.com/upload/vod/frieren.webp',
      );

      final eps = await giri.getChapterList(list.first.url);
      expect(eps.length, 2);
      expect(eps[0].title, '第 01 集');
      // Automatically picks Traditional Chinese (`cht`) line over `chs`.
      expect(eps[0].url, 'https://akua.girigirilove.com/cht/01.m3u8');
      expect(eps[1].url, 'https://akua.girigirilove.com/cht/02.m3u8');
      expect(eps[1].publishedAt, isNotNull);

      final video = await giri.getAnimeVideoSource(eps[0].url);
      expect(video.type, AnimeVideoType.hls);
      expect(video.streamUrl, 'https://akua.girigirilove.com/cht/01.m3u8');
      expect(video.noReferrer, isTrue);
    });

    test(
        'Anime1AiSource parses catalog, calendar, detail, episodes, and direct MP4/HLS playback streams',
        () async {
      const seriesId = 'b7c978c8-906d-5a17-9ad2-671b1db02b51';
      const ep1Id = 'e3a73d84-dd99-5f7f-8d36-7b5c1be5a583';
      const ep2Id = '591e189d-26e7-5de2-9d48-c5a5aa464156';

      final anime1Dio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter({
          'https://api.39dmpxx2.top/api/v1/series?page=1&limit=24': jsonEncode({
            'total': 1,
            'items': [
              {
                'series_id': seriesId,
                'title': '海贼王',
                'region': 'jp',
                'status': 'ongoing',
                'releaseYear': 1999,
                'updatedOn': '2026-12-16',
                'posterUrl': 'https://cdn.example.com/op.jpg',
                'synopsis': '熱血冒險動畫',
                'genres': [
                  {'slug': 'action', 'label': '动作'},
                  {'slug': 'adventure', 'label': '冒险'},
                ],
              }
            ],
          }),
          'https://api.39dmpxx2.top/api/v1/update-calendar?page=1&limit=48':
              jsonEncode({
            'days': [
              {
                'date': '2026-12-16',
                'isToday': true,
                'label': '今天 12月16日',
                'items': [
                  {
                    'series_id': seriesId,
                    'title': '海贼王',
                    'region': 'jp',
                    'status': 'ongoing',
                    'posterUrl': 'https://cdn.example.com/op.jpg',
                    'episodeTitle': '第1122集',
                    'releasedAt': '2026-12-16T08:00:00+00:00',
                  }
                ],
              }
            ],
          }),
          'https://api.39dmpxx2.top/api/v1/series?q=%E6%B5%B7%E8%B4%BC%E7%8E%8B&page=1&limit=24':
              jsonEncode({
            'total': 1,
            'items': [
              {
                'series_id': seriesId,
                'title': '海贼王',
                'region': 'jp',
                'status': 'ongoing',
                'updatedOn': '2026-12-16',
                'posterUrl': 'https://cdn.example.com/op.jpg',
              }
            ],
          }),
          'https://api.39dmpxx2.top/api/v1/series/$seriesId': jsonEncode({
            'series_id': seriesId,
            'title': '海贼王',
            'region': 'jp',
            'status': 'ongoing',
            'releaseYear': 1999,
            'updatedOn': '2026-12-16',
            'posterUrl': 'https://cdn.example.com/op.jpg',
            'synopsis': '熱血冒險動畫',
            'genres': [
              {'slug': 'action', 'label': '动作'},
            ],
            'episodes': [
              {'title': '第1集', 'number': 1, 'episode_id': ep1Id},
              {'title': '第2集', 'number': 2, 'episode_id': ep2Id},
            ],
          }),
          'https://api.39dmpxx2.top/api/v1/series/$seriesId/episodes/$ep1Id/playback':
              jsonEncode({
            'series_id': seriesId,
            'episode_id': ep1Id,
            'url': 'https://cdn.example.com/video/ep1.mp4',
            'contentType': 'video/mp4',
          }),
          'https://api.39dmpxx2.top/api/v1/series/$seriesId/episodes/$ep2Id/playback':
              jsonEncode({
            'series_id': seriesId,
            'episode_id': ep2Id,
            'url': 'https://cdn.example.com/video/ep2.m3u8',
            'contentType': 'application/vnd.apple.mpegurl',
          }),
        });

      final source = Anime1AiSource(dio: anime1Dio);

      final catalog = await source.browseManga();
      expect(catalog.length, 1);
      expect(catalog.first.id, seriesId);
      expect(catalog.first.sourceId, 'anime1ai');
      expect(catalog.first.contentMode, AppContentMode.anime);
      expect(catalog.first.author, '日本 · 1999');
      expect(catalog.first.lastUpdatedAt, '2026-12-16');

      final todayList = await source.browseManga(
        filter: const SourceBrowseFilter(genreKey: 'today'),
      );
      expect(todayList.length, 1);
      expect(todayList.first.latestChapterTitle, '第1122集');

      final searchList = await source.searchManga('海賊王');
      expect(searchList.length, 1);
      expect(searchList.first.title, '海贼王');

      final detail = await source.getMangaDetail(catalog.first.url);
      expect(detail.title, '海贼王');
      expect(detail.latestChapterTitle, '第2集');

      final episodes = await source.getChapterList(catalog.first.url);
      expect(episodes.length, 2);
      expect(episodes[0].url, 'https://anime1.ai/video/$seriesId/$ep1Id');
      expect(episodes[1].publishedAt, '2026-12-16');

      final mp4Video = await source.getAnimeVideoSource(episodes[0].url);
      expect(mp4Video.type, AnimeVideoType.mp4);
      expect(mp4Video.streamUrl, 'https://cdn.example.com/video/ep1.mp4');
      expect(mp4Video.noReferrer, isTrue);

      final hlsVideo = await source.getAnimeVideoSource(episodes[1].url);
      expect(hlsVideo.type, AnimeVideoType.hls);
      expect(hlsVideo.streamUrl, 'https://cdn.example.com/video/ep2.m3u8');
    });

    test('BookshelfProvider isolates anime favorites from manga, novel, and darkManga',
        () async {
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

      final animeFavs =
          bookshelf.favoritesForMode(contentMode: AppContentMode.anime);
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

    test(
        'Dm530Source & MuseHkSource parse episodes and extract direct playable video streams',
        () async {
      final dmDio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter({
          'https://dm530.org/catalog?page=1': '''
<ul><li>
  <a href="/show/20959.html"><img src="/thumbnails/20959.jpg" alt="进击的巨人第三季"/></a>
  <a href="/show/20959.html"><h6>进击的巨人第三季</h6></a>
  <p>简介</p>
</li></ul>''',
          'https://dm530.org/show/20959.html': '''
<div class="ep-panel mb-3"><ul></ul></div>
<div class="ep-panel mb-3"><ul>
  <li class="play-col"><a title='第2集' href='/watch/1002.html'>第2集</a></li>
  <li class="play-col"><a title='第1集' href='/watch/1001.html'>第1集</a></li>
</ul></div>''',
          'https://dm530.org/watch/1001.html': '''
<iframe class="embed-responsive-item" src="/static/ck/index.html?url=https%3A//vip.ffzy-plays.com/20260927/58791/index.m3u8&amp;t=m3u8" allowfullscreen></iframe>''',
          'https://dm530.org/watch/1002.html': '''
<iframe class="embed-responsive-item" src="/static/ck/index.html?url=https%3A%2F%2Fcdn.example.com%2Fep2.mp4&t=mp4"></iframe>''',
        });
      final dm530 = Dm530Source(dio: dmDio);
      final dmList = await dm530.browseManga();
      expect(dmList.length, 1);
      expect(dmList.first.contentMode, AppContentMode.anime);
      final dmEps = await dm530.getChapterList(dmList.first.url);
      expect(dmEps.map((e) => e.title).toList(), ['第1集', '第2集']);

      final ep1Video = await dm530.getAnimeVideoSource(dmEps[0].url);
      expect(ep1Video.type, AnimeVideoType.hls);
      expect(
        ep1Video.streamUrl,
        'https://vip.ffzy-plays.com/20260927/58791/index.m3u8',
      );
      expect(ep1Video.noReferrer, isTrue);

      final ep2Video = await dm530.getAnimeVideoSource(dmEps[1].url);
      expect(ep2Video.type, AnimeVideoType.mp4);
      expect(ep2Video.streamUrl, 'https://cdn.example.com/ep2.mp4');

      // HTML5/HLS inline player document contains no-referrer meta, stream URL, and idle auto-hide.
      final playerHtml = AnimePlayerHtmlBuilder.buildHtml(
        ep1Video,
        initialPlaybackRate: 1.25,
      );
      expect(playerHtml, contains('<meta name="referrer" content="never">'));
      expect(playerHtml, contains('vip.ffzy-plays.com/20260927/58791/index.m3u8'));
      expect(playerHtml, contains('hls.min.js'));
      expect(playerHtml, contains('idle-hide'));
      expect(playerHtml, contains('video.controls = false'));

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
              '<script>var ytInitialData = {"contents":[{"playlistVideoRenderer":{"videoId":"v2tITQIxapI","title":{"runs":[{"text":"第01話"}]}}}]};</script>',
        });
      final muse = MuseHkSource(dio: museDio);
      final museList = await muse.browseManga();
      expect(museList.length, 1);
      expect(museList.first.title, '鋼鍊FA｜Muse木棉花');
      final museEps = await muse.getChapterList(museList.first.url);
      expect(museEps.length, 1);
      expect(
        museEps.first.url,
        'https://www.youtube.com/watch?v=v2tITQIxapI&list=PLtest123',
      );

      final museVideo = await muse.getAnimeVideoSource(museEps.first.url);
      expect(museVideo.type, AnimeVideoType.youtubeEmbed);
      expect(museVideo.videoId, 'v2tITQIxapI');
      expect(
        museVideo.streamUrl,
        startsWith('https://www.youtube.com/embed/v2tITQIxapI?'),
      );

      final aniOneDio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter({
          'https://www.youtube.com/@AniOneAnime/playlists':
              '<script>var ytInitialData = $ytData;</script>',
          'https://www.youtube.com/playlist?list=PLtest123':
              '<script>var ytInitialData = {"contents":[{"playlistVideoRenderer":{"videoId":"ZkJ51nI7NdU","title":{"runs":[{"text":"第01話"}]}}}]};</script>',
        });
      final aniOne = AniOneSource(dio: aniOneDio);
      final aniOneList = await aniOne.browseManga();
      expect(aniOneList.length, 1);
      expect(aniOneList.first.sourceId, 'anione');
      expect(aniOneList.first.author, 'Ani-One 中文官方動畫');
      final aniOneEps = await aniOne.getChapterList(aniOneList.first.url);
      expect(aniOneEps.length, 1);
      final aniOneVideo = await aniOne.getAnimeVideoSource(aniOneEps.first.url);
      expect(aniOneVideo.type, AnimeVideoType.youtubeEmbed);
      expect(aniOneVideo.videoId, 'ZkJ51nI7NdU');
      expect(
        aniOneVideo.streamUrl,
        startsWith('https://www.youtube.com/embed/ZkJ51nI7NdU?'),
      );
    });

    testWidgets(
        'AnimePlayerScreen resolves direct stream, plays inline, and switches episodes cleanly',
        (tester) async {
      final dmDio = Dio()
        ..httpClientAdapter = _FakeHttpAdapter({
          'https://dm530.org/watch/1001.html':
              '<iframe src="/static/ck/index.html?url=https%3A//cdn.test/ep1.m3u8&t=m3u8"></iframe>',
          'https://dm530.org/watch/1002.html':
              '<iframe src="/static/ck/index.html?url=https%3A//cdn.test/ep2.m3u8&t=m3u8"></iframe>',
        });
      final registry = SourceRegistry()..register(Dm530Source(dio: dmDio));
      final storage = MemoryLocalStorageService();
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final bookshelf = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      const anime = Manga(
        id: '20959',
        sourceId: 'dm530',
        title: '進擊的巨人第三季',
        url: 'https://dm530.org/show/20959.html',
        coverUrl: '',
        contentMode: AppContentMode.anime,
      );
      const episodes = [
        Chapter(
          id: '1001',
          title: '第1集',
          url: 'https://dm530.org/watch/1001.html',
          index: 0,
        ),
        Chapter(
          id: '1002',
          title: '第2集',
          url: 'https://dm530.org/watch/1002.html',
          index: 1,
        ),
      ];

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<BookshelfProvider>.value(value: bookshelf),
          ],
          child: const MaterialApp(
            home: AnimePlayerScreen(
              manga: anime,
              chapters: episodes,
              initialChapterIndex: 0,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('anime_video_view_placeholder')), findsOneWidget);
      expect(find.text('第 1 / 2 集'), findsOneWidget);
      expect(bookshelf.getProgress(anime)?.lastChapterId, '1001');

      // Tap Next Episode button -> switches stream & updates watch history immediately.
      await tester.tap(find.byKey(const ValueKey('anime_player_next_btn')));
      await tester.pumpAndSettle();

      expect(find.text('第 2 / 2 集'), findsOneWidget);
      expect(bookshelf.getProgress(anime)?.lastChapterId, '1002');

      // On-screen 橫/直屏 toggle & fullscreen default-landscape controls exist and switch labels cleanly.
      expect(
        find.byKey(const ValueKey('anime_player_overlay_orientation_btn')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('anime_player_fullscreen_btn')));
      await tester.pumpAndSettle();

      // Entering fullscreen defaults to Landscape -> button offers switching to Portrait ('切換直屏').
      expect(find.text('切換直屏'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('anime_player_fullscreen_orientation_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('切換橫屏'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('anime_player_exit_fullscreen_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('第 2 / 2 集'), findsOneWidget);
    });

    testWidgets(
        'BookshelfScreen places 動畫區 between 輕小說 and 暗黑漫 and shows only playable anime sources',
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

      final mangaPos =
          tester.getTopLeft(find.byKey(const ValueKey('bookshelf_mode_manga')));
      final novelPos =
          tester.getTopLeft(find.byKey(const ValueKey('bookshelf_mode_novel')));
      final animePos =
          tester.getTopLeft(find.byKey(const ValueKey('bookshelf_mode_anime')));
      final darkPos = tester
          .getTopLeft(find.byKey(const ValueKey('bookshelf_mode_darkManga')));

      expect(mangaPos.dx, lessThan(novelPos.dx));
      expect(novelPos.dx, lessThan(animePos.dx));
      expect(animePos.dx, lessThan(darkPos.dx));

      await tester.tap(find.byKey(const ValueKey('bookshelf_mode_anime')));
      await tester.pumpAndSettle();

      expect(settings.contentMode, AppContentMode.anime);
      expect(find.text('動畫書架'), findsOneWidget);
      expect(find.text('動畫書架目前是空的'), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_girigiri')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_dm530')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_musehk')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_anione')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_anime1ai')), findsOneWidget);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_anigamer')), findsNothing);
      expect(find.byKey(const ValueKey('bookshelf_source_chip_mikan')), findsNothing);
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

    test('Reading latest updated chapter dismisses NEW and 新 badges cleanly',
        () async {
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
      const ch1 = Chapter(
        id: 'c1',
        title: '第1話',
        url: 'https://example.com/1',
        index: 0,
      );
      const ch2 = Chapter(
        id: 'c2',
        title: '第2話',
        url: 'https://example.com/2',
        index: 1,
      );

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
