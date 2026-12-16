import 'dart:convert';

import 'package:dio/dio.dart';

import '../core/constants/app_constants.dart';
import '../core/network/web_proxy.dart';
import '../core/text/chinese_converter.dart';
import '../models/anime_video_source.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/reader_settings.dart';
import '../models/source_browse.dart';
import 'manga_source.dart';

/// Anime source adapter for Muse木棉花-HK YouTube Playlists (`https://www.youtube.com/@MuseHK/playlists`).
class MuseHkSource extends MangaSource {
  MuseHkSource({
    String baseUrl = AppConstants.defaultMuseHkBaseUrl,
    Dio? dio,
    String sourceId = 'musehk',
    String displayName = 'Muse木棉花-HK (YouTube)',
    String channelHandle = '@MuseHK',
    String authorLabel = 'Muse木棉花-HK',
  })  : _baseUrl = _normalizeBaseUrl(baseUrl),
        _sourceId = sourceId,
        _displayName = displayName,
        _channelHandle = channelHandle,
        _authorLabel = authorLabel,
        _dio = dio ??
            WebProxy.createDio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 25),
                responseType: ResponseType.plain,
                headers: const {
                  'User-Agent':
                      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                          '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
                  'Accept-Language': 'zh-HK,zh-TW;q=0.9,en;q=0.8',
                },
              ),
            );

  String _baseUrl;
  final String _sourceId;
  final String _displayName;
  final String _channelHandle;
  final String _authorLabel;
  final Dio _dio;

  @override
  String get id => _sourceId;

  @override
  String get name => _displayName;

  @override
  AppContentMode get contentMode => AppContentMode.anime;

  @override
  String get baseUrl => _baseUrl;

  @override
  set baseUrl(String value) => _baseUrl = _normalizeBaseUrl(value);

  @override
  Map<String, String> get imageHeaders => const {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36',
      };

  @override
  SourceBrowseOptions get browseOptions => const SourceBrowseOptions(
        sortOptions: [
          SourceFilterOption(key: 'playlists', label: '播放清單'),
        ],
        genreOptions: [],
        initialSortKey: 'playlists',
      );

  Future<String> _getHtml(String url) async {
    final resp = await _dio.get<String>(
      url,
      options: Options(
        headers: {
          ...imageHeaders,
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'zh-HK,zh-TW;q=0.9,en;q=0.8',
        },
        responseType: ResponseType.plain,
      ),
    );
    return resp.data ?? '';
  }

  @override
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) async {
    if (page > 1) return const [];
    final html = await _getHtml('$_baseUrl/$_channelHandle/playlists');
    return _extractPlaylists(html);
  }

  @override
  Future<List<Manga>> searchManga(String keyword, {int page = 1}) async {
    if (page > 1) return const [];
    final q = keyword.trim();
    if (q.isEmpty) return browseManga(page: page);

    final variants =
        ChineseConverter.buildSearchVariants(q).map((v) => v.toLowerCase()).toList();
    final allPlaylists = await browseManga(page: 1);
    return allPlaylists.where((item) {
      final lowerTitle = item.title.toLowerCase();
      return variants.any((v) => lowerTitle.contains(v));
    }).toList();
  }

  @override
  Future<Manga> getMangaDetail(String url) async {
    final resolved = _normalizePlaylistUrl(url);
    final html = await _getHtml(resolved);
    final plId = _extractPlaylistId(resolved);

    final title = _cleanMeta(
      RegExp(r'property="og:title"\s+content="([^"]+)"').firstMatch(html)?.group(1) ??
          RegExp(r'<title>(.*?)(?:\s*-\s*YouTube)?</title>', dotAll: true)
              .firstMatch(html)
              ?.group(1) ??
          '$_authorLabel 播放清單',
    );
    final cover = _cleanMeta(
      RegExp(r'property="og:image"\s+content="([^"]+)"').firstMatch(html)?.group(1) ??
          '',
    );
    final desc = _cleanMeta(
      RegExp(r'property="og:description"\s+content="([^"]+)"')
              .firstMatch(html)
              ?.group(1) ??
          '',
    );

    return Manga(
      id: plId,
      sourceId: id,
      title: title,
      url: resolved,
      coverUrl: cover,
      author: _authorLabel,
      description: desc,
      status: 'YouTube 播放清單',
      contentMode: AppContentMode.anime,
    );
  }

  @override
  Future<List<Chapter>> getChapterList(String url) async {
    final resolved = _normalizePlaylistUrl(url);
    final plId = _extractPlaylistId(resolved);
    final html = await _getHtml(resolved);

    final chapters = <Chapter>[];
    final seenIds = <String>{};
    final data = _extractYtInitialData(html);
    if (data != null) {
      _walkForVideos(data, plId, seenIds, chapters);
    }

    // Fallback: extract watchEndpoints or og:image videoId if YouTube rendered compact watch endpoints
    if (chapters.isEmpty) {
      final watchMatches = RegExp(
        r'"watchEndpoint":\s*\{"videoId":\s*"([a-zA-Z0-9_-]{6,})"',
      ).allMatches(html);
      var idx = 0;
      for (final m in watchMatches) {
        final vid = m.group(1) ?? '';
        if (vid.isEmpty || !seenIds.add(vid)) continue;
        chapters.add(
          Chapter(
            id: vid,
            title: '第 ${idx + 1} 集',
            url: '$_baseUrl/watch?v=$vid&list=$plId',
            index: idx,
          ),
        );
        idx++;
      }
    }

    if (chapters.isEmpty) {
      chapters.add(
        Chapter(
          id: plId,
          title: '開啟播放清單',
          url: resolved,
          index: 0,
        ),
      );
    }

    return chapters;
  }

  @override
  Future<AnimeVideoSource> getAnimeVideoSource(String episodeUrl) async {
    final resolved = buildEmbedVideoSource(episodeUrl);
    if (resolved == null) {
      throw StateError('無法解析 YouTube 影片編號：$episodeUrl');
    }
    return resolved;
  }

  /// Converts a YouTube watch/playlist episode URL into a clean zero-clutter
  /// embed player URL so episodes play directly in-app without loading the full YouTube webpage.
  static AnimeVideoSource? buildEmbedVideoSource(String episodeUrl) {
    final trimmed = episodeUrl.trim();
    if (trimmed.isEmpty) return null;

    final vid = extractVideoId(trimmed);
    if (vid != null && vid.isNotEmpty) {
      return AnimeVideoSource(
        streamUrl:
            'https://www.youtube.com/embed/$vid?autoplay=1&playsinline=1&rel=0&modestbranding=1',
        type: AnimeVideoType.youtubeEmbed,
        pageUrl: trimmed,
        videoId: vid,
        noReferrer: false,
        headers: const {'Referer': 'https://www.youtube.com/'},
      );
    }

    final plMatch = RegExp(r'[?&]list=([a-zA-Z0-9_-]+)').firstMatch(trimmed);
    if (plMatch != null) {
      final listId = plMatch.group(1)!;
      return AnimeVideoSource(
        streamUrl:
            'https://www.youtube.com/embed/videoseries?list=$listId&autoplay=1&playsinline=1&rel=0&modestbranding=1',
        type: AnimeVideoType.youtubeEmbed,
        pageUrl: trimmed,
        noReferrer: false,
        headers: const {'Referer': 'https://www.youtube.com/'},
      );
    }

    return null;
  }

  static String? extractVideoId(String url) {
    final patterns = [
      RegExp(r'[?&]v=([a-zA-Z0-9_-]{6,})'),
      RegExp(r'youtu\.be/([a-zA-Z0-9_-]{6,})'),
      RegExp(r'/embed/([a-zA-Z0-9_-]{6,})'),
      RegExp(r'/shorts/([a-zA-Z0-9_-]{6,})'),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(url);
      if (m != null) return m.group(1);
    }
    return null;
  }

  @override
  Future<List<MangaPage>> getPageImages(String chapterUrl) {
    throw UnsupportedError('動畫區來源請直接於播放器／YouTube 觀看');
  }

  List<Manga> _extractPlaylists(String html) {
    final data = _extractYtInitialData(html);
    if (data == null) return const [];

    final out = <Manga>[];
    final seen = <String>{};

    void walk(dynamic node) {
      if (node is Map<String, dynamic>) {
        final lockup = node['lockupViewModel'];
        if (lockup is Map<String, dynamic>) {
          final plId = lockup['contentId']?.toString() ?? '';
          if (plId.isNotEmpty && seen.add(plId)) {
            final meta = lockup['metadata'] as Map<String, dynamic>?;
            final lockupMeta =
                meta?['lockupMetadataViewModel'] as Map<String, dynamic>?;
            final title =
                (lockupMeta?['title'] as Map<String, dynamic>?)?['content']
                        ?.toString() ??
                    '';
            final thumb = _findFirstThumbnail(lockup);
            final badge = _findFirstBadgeText(lockup);
            if (title.isNotEmpty) {
              out.add(
                Manga(
                  id: plId,
                  sourceId: id,
                  title: title,
                  url: '$_baseUrl/playlist?list=$plId',
                  coverUrl: thumb,
                  author: _authorLabel,
                  latestChapterTitle: badge.isEmpty ? null : badge,
                  status: '播放清單',
                  contentMode: AppContentMode.anime,
                ),
              );
            }
          }
        }
        final gridPl = node['gridPlaylistRenderer'];
        if (gridPl is Map<String, dynamic>) {
          final plId = gridPl['playlistId']?.toString() ?? '';
          if (plId.isNotEmpty && seen.add(plId)) {
            final title = _extractYtText(gridPl['title']);
            final thumb = _findFirstThumbnail(gridPl);
            final count = _extractYtText(gridPl['videoCountText']);
            if (title.isNotEmpty) {
              out.add(
                Manga(
                  id: plId,
                  sourceId: id,
                  title: title,
                  url: '$_baseUrl/playlist?list=$plId',
                  coverUrl: thumb,
                  author: _authorLabel,
                  latestChapterTitle: count.isEmpty ? null : count,
                  status: '播放清單',
                  contentMode: AppContentMode.anime,
                ),
              );
            }
          }
        }
        for (final val in node.values) {
          walk(val);
        }
      } else if (node is List) {
        for (final item in node) {
          walk(item);
        }
      }
    }

    walk(data);
    return out;
  }

  void _walkForVideos(
    dynamic node,
    String plId,
    Set<String> seenIds,
    List<Chapter> out,
  ) {
    if (node is Map<String, dynamic>) {
      for (final key in const ['playlistVideoRenderer', 'playlistPanelVideoRenderer']) {
        final vr = node[key];
        if (vr is Map<String, dynamic>) {
          final vid = vr['videoId']?.toString() ?? '';
          if (vid.isNotEmpty && seenIds.add(vid)) {
            final title = _extractYtText(vr['title']);
            out.add(
              Chapter(
                id: vid,
                title: title.isEmpty ? '第 ${out.length + 1} 集' : title,
                url: '$_baseUrl/watch?v=$vid&list=$plId',
                index: out.length,
              ),
            );
          }
        }
      }
      for (final val in node.values) {
        _walkForVideos(val, plId, seenIds, out);
      }
    } else if (node is List) {
      for (final item in node) {
        _walkForVideos(item, plId, seenIds, out);
      }
    }
  }

  static dynamic _extractYtInitialData(String html) {
    final m = RegExp(
      r'var\s+ytInitialData\s*=\s*(\{[\s\S]*?\});\s*</script>',
    ).firstMatch(html);
    if (m == null) return null;
    try {
      return jsonDecode(m.group(1)!);
    } catch (_) {
      return null;
    }
  }

  static String _findFirstThumbnail(dynamic node) {
    String? found;
    void scan(dynamic n) {
      if (found != null) return;
      if (n is Map<String, dynamic>) {
        final sources = n['sources'] ?? n['thumbnails'];
        if (sources is List && sources.isNotEmpty) {
          final last = sources.last;
          if (last is Map && last['url'] != null) {
            final u = last['url'].toString();
            if (u.startsWith('http')) {
              found = u;
              return;
            }
          }
        }
        for (final v in n.values) {
          scan(v);
        }
      } else if (n is List) {
        for (final item in n) {
          scan(item);
        }
      }
    }

    scan(node);
    return found ?? '';
  }

  static String _findFirstBadgeText(dynamic node) {
    String? found;
    void scan(dynamic n) {
      if (found != null) return;
      if (n is Map<String, dynamic>) {
        final badge = n['thumbnailBadgeViewModel'];
        if (badge is Map && badge['text'] != null) {
          found = badge['text'].toString();
          return;
        }
        for (final v in n.values) {
          scan(v);
        }
      } else if (n is List) {
        for (final item in n) {
          scan(item);
        }
      }
    }

    scan(node);
    return found ?? '';
  }

  static String _extractYtText(dynamic obj) {
    if (obj is String) return obj.trim();
    if (obj is Map<String, dynamic>) {
      if (obj['simpleText'] != null) return obj['simpleText'].toString().trim();
      if (obj['content'] != null) return obj['content'].toString().trim();
      final runs = obj['runs'];
      if (runs is List) {
        return runs
            .whereType<Map>()
            .map((r) => r['text']?.toString() ?? '')
            .join()
            .trim();
      }
    }
    return '';
  }

  String _normalizePlaylistUrl(String url) {
    final trimmed = url.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('/')) return '$_baseUrl$trimmed';
    return '$_baseUrl/playlist?list=$trimmed';
  }

  static String _extractPlaylistId(String url) =>
      RegExp(r'[?&]list=([^&]+)').firstMatch(url)?.group(1) ??
      url.hashCode.toString();

  static String _cleanMeta(String raw) => raw
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .trim();

  static String _normalizeBaseUrl(String raw) {
    final t = raw.trim();
    if (t.isEmpty) return AppConstants.defaultMuseHkBaseUrl;
    return t.endsWith('/') ? t.substring(0, t.length - 1) : t;
  }
}
