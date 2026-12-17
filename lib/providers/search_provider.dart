import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/text/chinese_converter.dart';
import '../models/manga.dart';
import '../models/source_browse.dart';
import '../services/local_storage_service.dart';
import '../sources/source_registry.dart';

class SearchProvider extends ChangeNotifier {
  SearchProvider({
    required LocalStorageService storage,
    required SourceRegistry sourceRegistry,
  })  : _storage = storage,
        _sourceRegistry = sourceRegistry {
    // Always create a growable mutable copy so unmodifiable lists never crash.
    _history = List<String>.from(_storage.loadSearchHistory());
  }

  final LocalStorageService _storage;
  final SourceRegistry _sourceRegistry;

  List<Manga> _results = [];
  final Set<String> _seenKeys = {};
  List<String> _history = [];
  String _lastQuery = '';
  List<String> _activeVariants = const [''];
  final Map<String, SourceBrowseFilter> _filtersBySource = {};

  int _currentPage = 1;
  bool _hasMore = true;
  bool _isLoading = false;
  bool _isLoadingMore = false;
  String? _errorMessage;
  String? _loadMoreError;
  int _requestEpoch = 0;

  static const Duration _searchTimeout = Duration(seconds: 25);

  List<Manga> get results => List.unmodifiable(_results);
  List<String> get history => List.unmodifiable(_history);
  String get lastQuery => _lastQuery;
  int get currentPage => _currentPage;
  bool get hasMore => _hasMore;
  bool get isLoading => _isLoading;
  bool get isLoadingMore => _isLoadingMore;
  String? get errorMessage => _errorMessage;
  String? get loadMoreError => _loadMoreError;

  SourceBrowseOptions get activeBrowseOptions =>
      _sourceRegistry.activeSource.browseOptions;

  SourceBrowseFilter get activeFilter {
    final source = _sourceRegistry.activeSource;
    return _filtersBySource[source.id] ??
        SourceBrowseFilter(
          sortKey: source.browseOptions.defaultSortKey,
          genreKey: source.browseOptions.defaultGenreKey,
        );
  }

  /// Creates an independent [SearchProvider] sharing storage & registry for
  /// pushed drill-down search routes (e.g. tapping an Artist/Group button on Detail)
  /// without clobbering the main Search tab's results or scroll state.
  SearchProvider createScopedCopy() => SearchProvider(
        storage: _storage,
        sourceRegistry: _sourceRegistry,
      );

  static String _itemKey(Manga m) => '${m.sourceId}::${m.id}';

  Future<void> setSortKey(String sortKey) async {
    final source = _sourceRegistry.activeSource;
    final current = activeFilter;
    final validGenres = source.browseOptions.genreOptionsForSort(sortKey);
    final genreStillValid = validGenres.any((g) => g.key == current.genreKey);
    final nextGenreKey = genreStillValid
        ? current.genreKey
        : (validGenres.isNotEmpty ? validGenres.first.key : '');
    _filtersBySource[source.id] = current.copyWith(
      sortKey: sortKey,
      genreKey: nextGenreKey,
    );
    notifyListeners();
    await search(_lastQuery);
  }

  Future<void> setGenreKey(String genreKey) async {
    final id = _sourceRegistry.activeSource.id;
    _filtersBySource[id] = activeFilter.copyWith(genreKey: genreKey);
    notifyListeners();
    await search(_lastQuery);
  }

  /// Sets [genreKey] for the active source and executes [search] in one request.
  Future<void> searchWithGenre({
    required String keyword,
    required String genreKey,
  }) async {
    final id = _sourceRegistry.activeSource.id;
    _filtersBySource[id] = activeFilter.copyWith(genreKey: genreKey);
    await search(keyword);
  }

  Future<void> search(String keyword) async {
    final trimmed = keyword.trim();
    final epoch = ++_requestEpoch;

    _lastQuery = trimmed;
    final allVariants = ChineseConverter.buildSearchVariants(trimmed);
    // Cap at 2 variants (original + converted) to keep searches fast & light.
    _activeVariants = allVariants.take(2).toList(growable: false);
    _currentPage = 1;
    _hasMore = true;
    _isLoading = true;
    _isLoadingMore = false;
    _errorMessage = null;
    _loadMoreError = null;
    _results = [];
    _seenKeys.clear();
    notifyListeners();

    try {
      if (trimmed.isNotEmpty) {
        try {
          _history = List<String>.from(_history)
            ..remove(trimmed)
            ..insert(0, trimmed);
          if (_history.length > 10) {
            _history = _history.sublist(0, 10);
          }
          await _storage.saveSearchHistory(_history);
        } catch (_) {
          // Never allow history persistence failure to break search execution.
        }
      }

      final fetched = await _fetchPage(page: 1).timeout(_searchTimeout);
      if (epoch != _requestEpoch) return;

      final unique = <Manga>[];
      final indexByKey = <String, int>{};
      for (final item in fetched) {
        final key = _itemKey(item);
        if (_seenKeys.add(key)) {
          indexByKey[key] = unique.length;
          unique.add(item);
        } else {
          final existingIdx = indexByKey[key];
          if (existingIdx != null) {
            final existing = unique[existingIdx];
            if ((existing.lastUpdatedAt == null && item.lastUpdatedAt != null) ||
                (existing.latestChapterTitle == null &&
                    item.latestChapterTitle != null)) {
              unique[existingIdx] = existing.copyWith(
                lastUpdatedAt: existing.lastUpdatedAt ?? item.lastUpdatedAt,
                latestChapterTitle:
                    existing.latestChapterTitle ?? item.latestChapterTitle,
              );
            }
          }
        }
      }
      _results = unique;
      _hasMore = unique.isNotEmpty;
    } on TimeoutException {
      if (epoch != _requestEpoch) return;
      _errorMessage = '搜尋逾時，請檢查網路連線或切換其他來源重試';
      _results = [];
      _hasMore = false;
    } catch (e) {
      if (epoch != _requestEpoch) return;
      _errorMessage = '搜尋失敗：$e';
      _results = [];
      _hasMore = false;
    } finally {
      if (epoch == _requestEpoch) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Loads the next page of results when the user scrolls near the bottom.
  Future<void> loadMore() async {
    if (_isLoading || _isLoadingMore || !_hasMore) return;

    final epoch = _requestEpoch;
    final nextPage = _currentPage + 1;

    _isLoadingMore = true;
    _loadMoreError = null;
    notifyListeners();

    try {
      final fetched = await _fetchPage(page: nextPage).timeout(_searchTimeout);
      if (epoch != _requestEpoch) return;

      final added = <Manga>[];
      for (final item in fetched) {
        if (_seenKeys.add(_itemKey(item))) {
          added.add(item);
        }
      }

      if (added.isEmpty) {
        _hasMore = false;
      } else {
        _currentPage = nextPage;
        _results = [..._results, ...added];
      }
    } on TimeoutException {
      if (epoch != _requestEpoch) return;
      _loadMoreError = '載入逾時，請點擊重試';
    } catch (e) {
      if (epoch != _requestEpoch) return;
      _loadMoreError = '載入更多失敗：$e';
    } finally {
      if (epoch == _requestEpoch) {
        _isLoadingMore = false;
        notifyListeners();
      }
    }
  }

  Future<List<Manga>> _fetchPage({required int page}) async {
    final source = _sourceRegistry.activeSource;

    if (_lastQuery.isEmpty) {
      return source.browseManga(filter: activeFilter, page: page);
    }

    // Run original and Trad/Simp variant in parallel for fast response.
    final currentFilter = activeFilter;
    Object? primaryError;
    final resultsPerVariant = await Future.wait<List<Manga>>(
      List<Future<List<Manga>>>.generate(_activeVariants.length, (i) async {
        try {
          return await source.searchMangaWithFilter(
            _activeVariants[i],
            filter: currentFilter,
            page: page,
          );
        } catch (e) {
          if (i == 0) primaryError = e;
          return const <Manga>[];
        }
      }),
    );

    final merged = <Manga>[];
    for (final batch in resultsPerVariant) {
      merged.addAll(batch);
    }

    if (merged.isEmpty && primaryError != null) {
      throw primaryError!;
    }
    return merged;
  }

  Future<void> clearHistory() async {
    _history = [];
    await _storage.saveSearchHistory(_history);
    notifyListeners();
  }
}
