import '../core/constants/app_constants.dart';
import 'manga_source.dart';
import 'mangacopy_source.dart';
import 'mangadex_source.dart';
import 'manhuagui_source.dart';
import 'manhuaren_source.dart';
import 'mock_manga_source.dart';

/// Central registry for available [MangaSource] adapters.
/// Supports independent Base URLs per sourceId and automatic routing by sourceId.
class SourceRegistry {
  SourceRegistry({
    Map<String, String>? initialBaseUrls,
    String? initialBaseUrl,
    String initialSourceId = 'mangacopy',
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
    };

    _activeSourceId =
        _sources.containsKey(initialSourceId) ? initialSourceId : 'mangacopy';
  }

  late final Map<String, MangaSource> _sources;
  late String _activeSourceId;

  List<MangaSource> get allSources => _sources.values.toList(growable: false);

  MangaSource get activeSource =>
      _sources[_activeSourceId] ?? _sources.values.first;

  String get activeSourceId => activeSource.id;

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
      default:
        return _sources[sourceId]?.name ?? sourceId;
    }
  }

  static String defaultBaseUrlFor(String sourceId) {
    return AppConstants.defaultSourceBaseUrls[sourceId] ??
        AppConstants.defaultSourceBaseUrl;
  }

  void setActiveSource(String id) {
    if (_sources.containsKey(id)) {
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
