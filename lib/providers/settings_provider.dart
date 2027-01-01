import 'package:flutter/material.dart';

import '../models/reader_settings.dart';
import '../services/background_update_service.dart';
import '../services/local_storage_service.dart';
import '../sources/manga_source.dart';
import '../sources/source_registry.dart';

class SettingsProvider extends ChangeNotifier {
  SettingsProvider({
    required LocalStorageService storage,
    required SourceRegistry sourceRegistry,
  })  : _storage = storage,
        _sourceRegistry = sourceRegistry {
    // Always boot safely into Manga Bookshelf (never resume directly into Dark Manga).
    _settings = _storage.loadSettings().copyWith(
          contentMode: AppContentMode.manga,
        );
    for (final source in _sourceRegistry.allSources) {
      _sourceRegistry.updateBaseUrlFor(
        source.id,
        _settings.baseUrlFor(source.id),
      );
    }
    _sourceRegistry.setContentMode(AppContentMode.manga);
    _sourceRegistry.setActiveSource(_settings.activeSourceId);
    _sourceRegistry.setActiveSource(_settings.activeNovelSourceId);
    _sourceRegistry.setActiveSource(_settings.activeAnimeSourceId);
    _sourceRegistry.setActiveSource(_settings.activeDarkMangaSourceId);
    _ensureActiveSourceVisible();
  }

  final LocalStorageService _storage;
  final SourceRegistry _sourceRegistry;
  late ReaderSettings _settings;

  ReaderSettings get settings => _settings;
  SourceRegistry get sourceRegistry => _sourceRegistry;
  AppContentMode get contentMode => _settings.contentMode;
  bool get isNovelMode => _settings.isNovelMode;
  bool get isAnimeMode => _settings.isAnimeMode;
  bool get isDarkMangaMode => _settings.isDarkMangaMode;
  MangaSource get activeSource => _sourceRegistry.activeSource;

  List<MangaSource> get sourcesForCurrentMode => _sourceRegistry.sourcesForMode(
        _settings.contentMode,
        includeMock: _settings.showMockSources,
        customOrder: _settings.sourceOrderFor(_settings.contentMode),
      );

  void _ensureActiveSourceVisible() {
    if (_settings.showMockSources) return;
    for (final mode in AppContentMode.values) {
      final visible = _sourceRegistry.sourcesForMode(
        mode,
        includeMock: false,
        customOrder: _settings.sourceOrderFor(mode),
      );
      if (visible.isEmpty) continue;
      final currentId = switch (mode) {
        AppContentMode.novel => _sourceRegistry.activeNovelSourceId,
        AppContentMode.anime => _sourceRegistry.activeAnimeSourceId,
        AppContentMode.darkManga => _sourceRegistry.activeDarkMangaSourceId,
        AppContentMode.manga => _sourceRegistry.activeMangaSourceId,
      };
      if (!visible.any((s) => s.id == currentId)) {
        _sourceRegistry.setActiveSource(visible.first.id);
      }
    }
  }

  String get defaultBaseUrlForActiveSource =>
      SourceRegistry.defaultBaseUrlFor(activeSource.id);

  ThemeMode get themeMode {
    switch (_settings.themePreference) {
      case AppThemePreference.light:
        return ThemeMode.light;
      case AppThemePreference.dark:
        return ThemeMode.dark;
      case AppThemePreference.system:
        return ThemeMode.system;
    }
  }

  Future<void> _update(ReaderSettings next) async {
    _settings = next;
    await _storage.saveSettings(_settings);
    notifyListeners();
  }

  Future<void> setContentMode(AppContentMode mode) async {
    if (mode == AppContentMode.darkManga && _settings.hideDarkManga) return;
    if (_settings.contentMode == mode) return;
    _sourceRegistry.setContentMode(mode);
    await _update(_settings.copyWith(contentMode: mode));
  }

  Future<void> toggleContentMode() async {
    await setContentMode(
      isNovelMode ? AppContentMode.manga : AppContentMode.novel,
    );
  }

  Future<void> setNovelFontSize(double size) async {
    final clamped = size.clamp(14.0, 28.0);
    if ((_settings.novelFontSize - clamped).abs() < 0.05) return;
    await _update(_settings.copyWith(novelFontSize: clamped));
  }

  Future<void> setNovelLineHeight(double height) async {
    final clamped = height.clamp(1.4, 2.2);
    if ((_settings.novelLineHeight - clamped).abs() < 0.02) return;
    await _update(_settings.copyWith(novelLineHeight: clamped));
  }

  Future<void> setNovelReaderTheme(NovelReaderTheme theme) async {
    if (_settings.novelReaderTheme == theme) return;
    await _update(_settings.copyWith(novelReaderTheme: theme));
  }

  Future<void> setReadingMode(ReadingMode mode) async {
    if (_settings.readingMode == mode) return;
    await _update(_settings.copyWith(readingMode: mode));
  }

  Future<void> setAutoSwitchReadingMode(bool value) async {
    if (_settings.autoSwitchReadingMode == value) return;
    await _update(_settings.copyWith(autoSwitchReadingMode: value));
  }

  Future<void> setRightToLeft(bool value) async {
    if (_settings.rightToLeft == value) return;
    await _update(_settings.copyWith(rightToLeft: value));
  }

  Future<void> setDoublePageSpread(bool value) async {
    if (_settings.doublePageSpread == value) return;
    await _update(_settings.copyWith(doublePageSpread: value));
  }

  Future<void> setEnableDoubleTapZoom(bool value) async {
    if (_settings.enableDoubleTapZoom == value) return;
    await _update(_settings.copyWith(enableDoubleTapZoom: value));
  }

  Future<void> setDoubleTapZoomScale(double scale) async {
    final clamped = scale.clamp(1.25, 4.0);
    if ((_settings.doubleTapZoomScale - clamped).abs() < 0.01) return;
    await _update(_settings.copyWith(doubleTapZoomScale: clamped));
  }

  Future<void> setPrefetchAheadCount(int count) async {
    final clamped = count.clamp(0, 30);
    if (_settings.prefetchAheadCount == clamped) return;
    await _update(_settings.copyWith(prefetchAheadCount: clamped));
  }

  Future<void> setPrefetchNextChapter(bool value) async {
    if (_settings.prefetchNextChapter == value) return;
    await _update(_settings.copyWith(prefetchNextChapter: value));
  }

  Future<void> setBrightness(double value) async {
    final clamped = value.clamp(0.25, 1.0);
    if ((_settings.brightness - clamped).abs() < 0.005) return;
    await _update(_settings.copyWith(brightness: clamped));
  }

  Future<void> setShowBrightnessBar(bool value) async {
    if (_settings.showBrightnessBar == value) return;
    await _update(_settings.copyWith(showBrightnessBar: value));
  }

  Future<void> setShowPageBar(bool value) async {
    if (_settings.showPageBar == value) return;
    await _update(_settings.copyWith(showPageBar: value));
  }

  Future<void> setWebtoonAspectMode(WebtoonAspectMode mode) async {
    if (_settings.webtoonAspectMode == mode) return;
    await _update(_settings.copyWith(webtoonAspectMode: mode));
  }

  Future<void> setWebtoonWidthFraction(double value) async {
    final clamped = value.clamp(0.25, 1.0);
    await _update(
      _settings.copyWith(
        webtoonAspectMode: WebtoonAspectMode.custom,
        webtoonWidthFraction: clamped,
      ),
    );
  }

  Future<void> setBookshelfViewMode(MangaViewMode mode) async {
    if (_settings.bookshelfViewMode == mode) return;
    await _update(_settings.copyWith(bookshelfViewMode: mode));
  }

  Future<void> setSearchViewMode(MangaViewMode mode) async {
    if (_settings.searchViewMode == mode) return;
    await _update(_settings.copyWith(searchViewMode: mode));
  }

  Future<void> setHistoryViewMode(MangaViewMode mode) async {
    if (_settings.historyViewMode == mode) return;
    await _update(_settings.copyWith(historyViewMode: mode));
  }

  Future<void> setAcceptedDarkMangaWarning(bool value) async {
    if (_settings.acceptedDarkMangaWarning == value) return;
    await _update(_settings.copyWith(acceptedDarkMangaWarning: value));
  }

  Future<void> setHideDarkManga(bool value) async {
    if (_settings.hideDarkManga == value) return;
    if (value && _settings.contentMode == AppContentMode.darkManga) {
      _sourceRegistry.setContentMode(AppContentMode.manga);
      await _update(
        _settings.copyWith(
          hideDarkManga: true,
          contentMode: AppContentMode.manga,
        ),
      );
      return;
    }
    await _update(_settings.copyWith(hideDarkManga: value));
  }

  Future<void> setHasSeenWebOnboarding(bool value) async {
    if (_settings.hasSeenWebOnboarding == value) return;
    await _update(_settings.copyWith(hasSeenWebOnboarding: value));
  }

  Future<void> setWebHomeUrlFor(AppContentMode mode, String rawUrl) async {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return;
    final normalized =
        (trimmed.startsWith('http://') || trimmed.startsWith('https://'))
            ? trimmed
            : 'https://$trimmed';
    final next = Map<String, String>.from(_settings.webHomeUrls);
    next[mode.name] = normalized;
    await _update(_settings.copyWith(webHomeUrls: next));
  }

  Future<void> resetWebHomeUrlFor(AppContentMode mode) async {
    if (!_settings.webHomeUrls.containsKey(mode.name)) return;
    final next = Map<String, String>.from(_settings.webHomeUrls);
    next.remove(mode.name);
    await _update(_settings.copyWith(webHomeUrls: next));
  }

  Future<void> setDarkMangaShowThumbnails(bool value) async {
    if (_settings.darkMangaShowThumbnails == value) return;
    await _update(_settings.copyWith(darkMangaShowThumbnails: value));
  }

  Future<void> setDarkThumbnailSize(DarkThumbnailSize size) async {
    if (_settings.darkThumbnailSize == size) return;
    await _update(_settings.copyWith(darkThumbnailSize: size));
  }

  Future<void> setBookshelfSortOrder(BookshelfSortOrder order) async {
    if (_settings.bookshelfSortOrder == order) return;
    await _update(_settings.copyWith(bookshelfSortOrder: order));
  }

  Future<void> setChapterGridColumns(int columns) async {
    final clamped = columns.clamp(1, 5);
    if (_settings.chapterGridColumns == clamped) return;
    await _update(_settings.copyWith(chapterGridColumns: clamped));
  }

  Future<void> setThemePreference(AppThemePreference preference) async {
    if (_settings.themePreference == preference) return;
    await _update(_settings.copyWith(themePreference: preference));
  }

  Future<void> setNovelReadingMode(NovelReadingMode mode) async {
    if (_settings.novelReadingMode == mode) return;
    await _update(_settings.copyWith(novelReadingMode: mode));
  }

  Future<void> setNovelShowVolumeTotalPages(bool value) async {
    if (_settings.novelShowVolumeTotalPages == value) return;
    await _update(_settings.copyWith(novelShowVolumeTotalPages: value));
  }

  Future<void> setPreferTraditionalChinese(bool value) async {
    if (_settings.preferTraditionalChinese == value) return;
    await _update(_settings.copyWith(preferTraditionalChinese: value));
  }

  Future<void> toggleTraditionalChinese() =>
      setPreferTraditionalChinese(!_settings.preferTraditionalChinese);

  Future<void> setGitHubConfig({
    required String repo,
    required String token,
  }) async {
    await _update(
      _settings.copyWith(
        githubRepo: repo.trim(),
        githubToken: token.trim(),
      ),
    );
  }

  Future<void> setAutoCheckUpdateOnStartup(bool value) async {
    if (_settings.autoCheckUpdateOnStartup == value) return;
    await _update(_settings.copyWith(autoCheckUpdateOnStartup: value));
  }

  Future<void> setAutoRefreshBookshelfOnStartup(bool value) async {
    if (_settings.autoRefreshBookshelfOnStartup == value) return;
    await _update(_settings.copyWith(autoRefreshBookshelfOnStartup: value));
  }

  Future<void> setBackgroundUpdateCheckEnabled(bool value) async {
    if (_settings.backgroundUpdateCheckEnabled == value) return;
    await _update(_settings.copyWith(backgroundUpdateCheckEnabled: value));
    await BackgroundUpdateService.syncSchedule(_settings, forceUpdate: true);
  }

  Future<void> setBackgroundUpdateIntervalHours(int hours) async {
    final clamped = hours.clamp(1, 24);
    if (_settings.backgroundUpdateIntervalHours == clamped) return;
    await _update(_settings.copyWith(backgroundUpdateIntervalHours: clamped));
    await BackgroundUpdateService.syncSchedule(_settings, forceUpdate: true);
  }

  Future<void> setBackgroundUpdateWifiOnly(bool value) async {
    if (_settings.backgroundUpdateWifiOnly == value) return;
    await _update(_settings.copyWith(backgroundUpdateWifiOnly: value));
    await BackgroundUpdateService.syncSchedule(_settings, forceUpdate: true);
  }

  Future<void> toggleBackgroundUpdateMode(AppContentMode mode) async {
    final next = List<AppContentMode>.from(_settings.backgroundUpdateModes);
    if (next.contains(mode)) {
      if (next.length <= 1) return; // Always keep at least one monitored mode.
      next.remove(mode);
    } else {
      next.add(mode);
    }
    await _update(_settings.copyWith(backgroundUpdateModes: next));
  }

  Future<void> setIgnoredUpdateVersion(String version) async {
    if (_settings.ignoredUpdateVersion == version) return;
    await _update(_settings.copyWith(ignoredUpdateVersion: version));
  }

  Future<void> updateSourceBaseUrl(String newUrl) async {
    final trimmed = newUrl.trim();
    if (trimmed.isEmpty) return;
    final id = activeSource.id;
    _sourceRegistry.updateBaseUrlFor(id, trimmed);
    await _update(_settings.withBaseUrlFor(id, trimmed));
  }

  Future<void> resetActiveSourceBaseUrl() async {
    await updateSourceBaseUrl(defaultBaseUrlForActiveSource);
  }

  Future<void> setActiveSource(String sourceId) async {
    final target = _sourceRegistry.getById(sourceId);
    if (target == null) return;
    _sourceRegistry.setActiveSource(sourceId);
    switch (target.contentMode) {
      case AppContentMode.manga:
        await _update(
          _settings.copyWith(
            activeSourceId: _sourceRegistry.activeMangaSourceId,
          ),
        );
        break;
      case AppContentMode.novel:
        await _update(
          _settings.copyWith(
            activeNovelSourceId: _sourceRegistry.activeNovelSourceId,
          ),
        );
        break;
      case AppContentMode.anime:
        await _update(
          _settings.copyWith(
            activeAnimeSourceId: _sourceRegistry.activeAnimeSourceId,
          ),
        );
        break;
      case AppContentMode.darkManga:
        await _update(
          _settings.copyWith(
            activeDarkMangaSourceId: _sourceRegistry.activeDarkMangaSourceId,
          ),
        );
        break;
    }
  }

  Future<void> setSourceOrderForCurrentMode(List<String> orderedIds) async {
    final nextMap = Map<String, List<String>>.from(_settings.sourceOrderByMode);
    nextMap[_settings.contentMode.name] = List<String>.from(orderedIds);
    await _update(_settings.copyWith(sourceOrderByMode: nextMap));
  }

  Future<void> setShowMockSources(bool value) async {
    if (_settings.showMockSources == value) return;
    _settings = _settings.copyWith(showMockSources: value);
    _ensureActiveSourceVisible();
    await _update(
      _settings.copyWith(
        activeSourceId: _sourceRegistry.activeMangaSourceId,
        activeNovelSourceId: _sourceRegistry.activeNovelSourceId,
        activeAnimeSourceId: _sourceRegistry.activeAnimeSourceId,
        activeDarkMangaSourceId: _sourceRegistry.activeDarkMangaSourceId,
      ),
    );
  }

  Future<void> restoreSettings(ReaderSettings restored) async {
    // Keep the current active contentMode (avoid cloud sync / restore suddenly
    // switching the visible screen into Dark Manga on startup).
    final safeRestored = restored.copyWith(contentMode: _settings.contentMode);
    for (final source in _sourceRegistry.allSources) {
      _sourceRegistry.updateBaseUrlFor(
        source.id,
        safeRestored.baseUrlFor(source.id),
      );
    }
    _sourceRegistry.setContentMode(safeRestored.contentMode);
    _sourceRegistry.setActiveSource(safeRestored.activeSourceId);
    _sourceRegistry.setActiveSource(safeRestored.activeNovelSourceId);
    _sourceRegistry.setActiveSource(safeRestored.activeAnimeSourceId);
    _sourceRegistry.setActiveSource(safeRestored.activeDarkMangaSourceId);
    _settings = safeRestored;
    _ensureActiveSourceVisible();
    await _update(_settings);
  }
}
