import '../core/constants/app_constants.dart';
import '../models/reader_settings.dart';
import 'bilinovel_source.dart';
import 'copynovel_source.dart';
import 'esjzone_source.dart';
import 'manga_source.dart';
import 'mangacopy_source.dart';
import 'mangadex_source.dart';
import 'manhuagui_source.dart';
import 'manhuaren_source.dart';
import 'mock_manga_source.dart';
import 'mock_novel_source.dart';

/// Central registry for available [MangaSource] adapters (both Manga and Light Novel).
/// Supports independent Base URLs per sourceId and automatic routing by sourceId.
class SourceRegistry {
  SourceRegistry({
    Map<String, String>? initialBaseUrls,
    String? initialBaseUrl,
    String initialSourceId = 'mangacopy',
    String initialNovelSourceId = 'bilinovel',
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
      'mangacopy': MangaCopySource(
        baseUrl: mergedUrls['mangacopy'] ?? AppConstants.defaultMangaCopyBaseUrl,
      ),
      'mangadex': MangaDexSource(
        baseUrl: mergedUrls['mangadex'] ?? AppConstants.defaultMangaDexBaseUrl,
      ),
      'manhuagui': ManhuaguiSource(
        baseUrl: mergedUrls['manhuagui'] ?? AppConstants.defaultManhuaguiBaseUrl,
      ),
      'manhuaren': ManhuarenSource(
        baseUrl: mergedUrls['manhuaren'] ?? AppConstants.defaultManhuarenBaseUrl,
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
      'copynovel': CopyNovelSource(
        baseUrl: mergedUrls['copynovel'] ?? AppConstants.defaultCopyNovelBaseUrl,
      ),
      'mock_novel': MockNovelSource(
        baseUrl: mergedUrls['mock_novel'] ?? AppConstants.defaultCopyNovelBaseUrl,
      ),
    };

    _contentMode = initialContentMode;
    _activeMangaSourceId =
        _sources.containsKey(initialSourceId) && !(_sources[initialSourceId]!.isNovelSource)
            ? initialSourceId
            : 'mangacopy';
    _activeNovelSourceId =
        _sources.containsKey(initialNovelSourceId) && _sources[initialNovelSourceId]!.isNovelSource
            ? initialNovelSourceId
            : 'bilinovel';
    _activeSourceId = _contentMode == AppContentMode.novel
        ? _activeNovelSourceId
        : _activeMangaSourceId;
  }

  late final Map<String, MangaSource> _sources;
  late AppContentMode _contentMode;
  late String _activeMangaSourceId;
  late String _activeNovelSourceId;
  late String _activeSourceId;

  AppContentMode get contentMode => _contentMode;

  List<MangaSource> get allSources => _sources.values.toList(growable: false);

  List<MangaSource> get mangaSources =>
      _sources.values.where((s) => !s.isNovelSource).toList(growable: false);

  List<MangaSource> get novelSources =>
      _sources.values.where((s) => s.isNovelSource).toList(growable: false);

  List<MangaSource> sourcesForMode(AppContentMode mode) =>
      mode == AppContentMode.novel ? novelSources : mangaSources;

  MangaSource get activeSource =>
      _sources[_activeSourceId] ?? _sources.values.first;

  String get activeSourceId => activeSource.id;
  String get activeMangaSourceId => _activeMangaSourceId;
  String get activeNovelSourceId => _activeNovelSourceId;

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
      case 'mock':
        return '測試';
      case 'bilinovel':
        return '嗶哩輕小說';
      case 'esjzone':
        return 'ESJ Zone';
      case 'copynovel':
        return '拷貝輕小說';
      case 'mock_novel':
        return '測試輕小說';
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
    _activeSourceId = mode == AppContentMode.novel
        ? _activeNovelSourceId
        : _activeMangaSourceId;
  }

  void setActiveSource(String id) {
    final target = _sources[id];
    if (target == null) return;
    if (target.isNovelSource) {
      _activeNovelSourceId = id;
      if (_contentMode == AppContentMode.novel) {
        _activeSourceId = id;
      }
    } else {
      _activeMangaSourceId = id;
      if (_contentMode == AppContentMode.manga) {
        _activeSourceId = id;
      }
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
