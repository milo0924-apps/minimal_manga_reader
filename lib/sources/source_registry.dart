import '../core/constants/app_constants.dart';
import '../models/reader_settings.dart';
import 'anime1_ai_source.dart';
import 'anione_source.dart';
import 'bilinovel_source.dart';
import 'copynovel_source.dart';
import 'dm530_source.dart';
import 'esjzone_source.dart';
import 'girigiri_source.dart';
import 'guazi_source.dart';
import 'jmcomic_source.dart';
import 'klz9_source.dart';
import 'line_webtoon_source.dart';
import 'lnovel_source.dart';
import 'manga_source.dart';
import 'mangacopy_source.dart';
import 'mangadex_source.dart';
import 'manhuagui_source.dart';
import 'manhuaren_source.dart';
import 'mock_manga_source.dart';
import 'mock_novel_source.dart';
import 'musehk_source.dart';
import 'nhentai_source.dart';
import 'novel8_source.dart';
import 'wnacg_source.dart';

/// Central registry for available [MangaSource] adapters (Manga, Light Novel, and Dark Manga).
/// Supports independent Base URLs per sourceId, custom user ordering, and automatic routing.
class SourceRegistry {
  SourceRegistry({
    Map<String, String>? initialBaseUrls,
    String? initialBaseUrl,
    String initialSourceId = 'manhuaren',
    String initialNovelSourceId = 'bilinovel',
    String initialAnimeSourceId = 'girigiri',
    String initialDarkMangaSourceId = 'nhentai',
    AppContentMode initialContentMode = AppContentMode.manga,
  }) {
    final mergedUrls = Map<String, String>.from(
      AppConstants.defaultSourceBaseUrls,
    );
    if (initialBaseUrls != null) {
      mergedUrls.addAll(initialBaseUrls);
    }
    if (initialBaseUrl != null && initialBaseUrl.trim().isNotEmpty) {
      mergedUrls[initialSourceId] = initialBaseUrl.trim();
    }

    _sources = {
      'manhuaren': ManhuarenSource(
        baseUrl: mergedUrls['manhuaren'] ?? AppConstants.defaultManhuarenBaseUrl,
      ),
      'manhuagui': ManhuaguiSource(
        baseUrl: mergedUrls['manhuagui'] ?? AppConstants.defaultManhuaguiBaseUrl,
      ),
      'mangacopy': MangaCopySource(
        baseUrl: mergedUrls['mangacopy'] ?? AppConstants.defaultMangaCopyBaseUrl,
      ),
      'mangadex': MangaDexSource(
        baseUrl: mergedUrls['mangadex'] ?? AppConstants.defaultMangaDexBaseUrl,
      ),
      'linewebtoon': LineWebtoonSource(
        baseUrl: mergedUrls['linewebtoon'] ?? AppConstants.defaultLineWebtoonBaseUrl,
      ),
      'guazi': GuaziSource(
        baseUrl: mergedUrls['guazi'] ?? AppConstants.defaultGuaziBaseUrl,
      ),
      'klz9': Klz9Source(
        baseUrl: mergedUrls['klz9'] ?? AppConstants.defaultKlz9BaseUrl,
      ),
      'mock': MockMangaSource(
        baseUrl: mergedUrls['mock'] ?? AppConstants.defaultSourceBaseUrl,
      ),
      'bilinovel': BilinovelSource(
        baseUrl: mergedUrls['bilinovel'] ?? AppConstants.defaultBilinovelBaseUrl,
      ),
      'esjzone': EsjZoneSource(
        baseUrl: mergedUrls['esjzone'] ?? AppConstants.defaultEsjZoneBaseUrl,
      ),
      '8novel': Novel8Source(
        baseUrl: mergedUrls['8novel'] ?? AppConstants.defaultNovel8BaseUrl,
      ),
      'lnovel': LnovelSource(
        baseUrl: mergedUrls['lnovel'] ?? AppConstants.defaultLnovelBaseUrl,
      ),
      'copynovel': CopyNovelSource(
        baseUrl: mergedUrls['copynovel'] ?? AppConstants.defaultCopyNovelBaseUrl,
      ),
      'mock_novel': MockNovelSource(
        baseUrl: mergedUrls['mock_novel'] ?? AppConstants.defaultCopyNovelBaseUrl,
      ),
      'nhentai': NhentaiSource(
        baseUrl: mergedUrls['nhentai'] ?? AppConstants.defaultNhentaiBaseUrl,
      ),
      'wnacg': WnacgSource(
        baseUrl: mergedUrls['wnacg'] ?? AppConstants.defaultWnacgBaseUrl,
      ),
      'jmcomic': JmComicSource(
        baseUrl: mergedUrls['jmcomic'] ?? AppConstants.defaultJmComicBaseUrl,
      ),
      'girigiri': GirigiriSource(
        baseUrl: mergedUrls['girigiri'] ?? AppConstants.defaultGirigiriBaseUrl,
      ),
      'dm530': Dm530Source(
        baseUrl: mergedUrls['dm530'] ?? AppConstants.defaultDm530BaseUrl,
      ),
      'musehk': MuseHkSource(
        baseUrl: mergedUrls['musehk'] ?? AppConstants.defaultMuseHkBaseUrl,
      ),
      'anione': AniOneSource(
        baseUrl: mergedUrls['anione'] ?? AppConstants.defaultAniOneBaseUrl,
      ),
      'anime1ai': Anime1AiSource(
        baseUrl: mergedUrls['anime1ai'] ?? AppConstants.defaultAnime1AiBaseUrl,
      ),
    };

    _contentMode = initialContentMode;
    _activeMangaSourceId = _sources.containsKey(initialSourceId) &&
            _sources[initialSourceId]!.contentMode == AppContentMode.manga
        ? initialSourceId
        : 'manhuaren';
    _activeNovelSourceId = _sources.containsKey(initialNovelSourceId) &&
            _sources[initialNovelSourceId]!.contentMode == AppContentMode.novel
        ? initialNovelSourceId
        : 'bilinovel';
    _activeAnimeSourceId = _sources.containsKey(initialAnimeSourceId) &&
            _sources[initialAnimeSourceId]!.contentMode == AppContentMode.anime
        ? initialAnimeSourceId
        : 'girigiri';
    _activeDarkMangaSourceId = _sources.containsKey(initialDarkMangaSourceId) &&
            _sources[initialDarkMangaSourceId]!.contentMode ==
                AppContentMode.darkManga
        ? initialDarkMangaSourceId
        : 'nhentai';
    _activeSourceId = _activeIdForMode(_contentMode);
  }

  late final Map<String, MangaSource> _sources;
  late AppContentMode _contentMode;
  late String _activeMangaSourceId;
  late String _activeNovelSourceId;
  late String _activeAnimeSourceId;
  late String _activeDarkMangaSourceId;
  late String _activeSourceId;

  AppContentMode get contentMode => _contentMode;

  List<MangaSource> get allSources => _sources.values.toList(growable: false);

  List<MangaSource> get mangaSources => _sources.values
      .where((s) => s.contentMode == AppContentMode.manga)
      .toList(growable: false);

  List<MangaSource> get novelSources => _sources.values
      .where((s) => s.contentMode == AppContentMode.novel)
      .toList(growable: false);

  List<MangaSource> get animeSources => _sources.values
      .where((s) => s.contentMode == AppContentMode.anime)
      .toList(growable: false);

  List<MangaSource> get darkMangaSources => _sources.values
      .where((s) => s.contentMode == AppContentMode.darkManga)
      .toList(growable: false);

  /// Returns sources belonging to [mode], optionally filtering out mock sources
  /// and applying a user-defined [customOrder] list of source IDs.
  List<MangaSource> sourcesForMode(
    AppContentMode mode, {
    bool includeMock = true,
    List<String> customOrder = const [],
  }) {
    final base = _sources.values.where(
      (s) => s.contentMode == mode && (includeMock || !s.isMockSource),
    );
    if (customOrder.isEmpty) {
      return base.toList(growable: false);
    }

    final byId = {for (final s in base) s.id: s};
    final ordered = <MangaSource>[];
    for (final id in customOrder) {
      final found = byId.remove(id);
      if (found != null) ordered.add(found);
    }
    ordered.addAll(byId.values);
    return List.unmodifiable(ordered);
  }

  MangaSource get activeSource =>
      _sources[_activeSourceId] ?? _sources.values.first;

  String get activeSourceId => activeSource.id;
  String get activeMangaSourceId => _activeMangaSourceId;
  String get activeNovelSourceId => _activeNovelSourceId;
  String get activeAnimeSourceId => _activeAnimeSourceId;
  String get activeDarkMangaSourceId => _activeDarkMangaSourceId;

  String _activeIdForMode(AppContentMode mode) {
    switch (mode) {
      case AppContentMode.manga:
        return _activeMangaSourceId;
      case AppContentMode.novel:
        return _activeNovelSourceId;
      case AppContentMode.anime:
        return _activeAnimeSourceId;
      case AppContentMode.darkManga:
        return _activeDarkMangaSourceId;
    }
  }

  void register(MangaSource source) {
    _sources[source.id] = source;
  }

  MangaSource? getById(String id) => _sources[id];

  /// Returns the registered source for [sourceId], falling back to [activeSource].
  MangaSource resolve(String sourceId) => _sources[sourceId] ?? activeSource;

  /// Short display badge label for UI chips / bookshelf tags.
  String shortLabelFor(String sourceId) {
    switch (sourceId) {
      case 'mangacopy':
        return '拷貝';
      case 'mangadex':
        return 'MangaDex';
      case 'manhuagui':
        return '漫畫櫃';
      case 'manhuaren':
        return '漫畫人';
      case 'linewebtoon':
        return 'WEBTOON';
      case 'guazi':
        return '瓜子漫畫';
      case 'klz9':
        return 'KLZ9生肉';
      case 'mock':
        return '測試';
      case 'bilinovel':
        return '嗶哩輕小說';
      case 'esjzone':
        return 'ESJ Zone';
      case '8novel':
        return '無限輕小說';
      case 'lnovel':
        return '輕小說百科';
      case 'copynovel':
        return '拷貝輕小說';
      case 'mock_novel':
        return '測試輕小說';
      case 'nhentai':
        return 'nhentai';
      case 'wnacg':
        return '紳士漫畫';
      case 'jmcomic':
        return '禁漫天堂';
      case 'girigiri':
        return 'GiriGiri';
      case 'dm530':
        return '風車動漫';
      case 'musehk':
        return '木棉花HK';
      case 'anione':
        return 'Ani-One';
      case 'anime1ai':
        return 'Anime1.ai';
      default:
        return _sources[sourceId]?.name ?? sourceId;
    }
  }

  static String defaultBaseUrlFor(String sourceId) {
    return AppConstants.defaultSourceBaseUrls[sourceId] ??
        AppConstants.defaultSourceBaseUrl;
  }

  void setContentMode(AppContentMode mode) {
    _contentMode = mode;
    _activeSourceId = _activeIdForMode(mode);
  }

  void setActiveSource(String id) {
    final target = _sources[id];
    if (target == null) return;
    switch (target.contentMode) {
      case AppContentMode.manga:
        _activeMangaSourceId = id;
        break;
      case AppContentMode.novel:
        _activeNovelSourceId = id;
        break;
      case AppContentMode.anime:
        _activeAnimeSourceId = id;
        break;
      case AppContentMode.darkManga:
        _activeDarkMangaSourceId = id;
        break;
    }
    if (_contentMode == target.contentMode) {
      _activeSourceId = id;
    }
  }

  void updateBaseUrlFor(String sourceId, String newBaseUrl) {
    final trimmed = newBaseUrl.trim();
    final target = _sources[sourceId];
    if (target != null && trimmed.isNotEmpty) {
      target.baseUrl = trimmed;
    }
  }

  void updateActiveBaseUrl(String newBaseUrl) {
    updateBaseUrlFor(_activeSourceId, newBaseUrl);
  }
}
