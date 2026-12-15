import 'package:flutter/material.dart';

import '../models/reader_settings.dart';
import '../services/local_storage_service.dart';
import '../sources/manga_source.dart';
import '../sources/source_registry.dart';

class SettingsProvider extends ChangeNotifier {
  SettingsProvider({
    required LocalStorageService storage,
    required SourceRegistry sourceRegistry,
  })  : _storage = storage,
        _sourceRegistry = sourceRegistry {
    _settings = _storage.loadSettings();
    for (final source in _sourceRegistry.allSources) {
      _sourceRegistry.updateBaseUrlFor(
        source.id,
        _settings.baseUrlFor(source.id),
      );
    }
    _sourceRegistry.setContentMode(_settings.contentMode);
    _sourceRegistry.setActiveSource(_settings.activeSourceId);
    _sourceRegistry.setActiveSource(_settings.activeNovelSourceId);
  }

  final LocalStorageService _storage;
  final SourceRegistry _sourceRegistry;
  late ReaderSettings _settings;

  ReaderSettings get settings => _settings;
  SourceRegistry get sourceRegistry => _sourceRegistry;
  AppContentMode get contentMode => _settings.contentMode;
  bool get isNovelMode => _settings.isNovelMode;
  MangaSource get activeSource => _sourceRegistry.activeSource;

  List<MangaSource> get sourcesForCurrentMode =>
      _sourceRegistry.sourcesForMode(_settings.contentMode);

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

  Future<void> setRightToLeft(bool value) async {
    if (_settings.rightToLeft == value) return;
    await _update(_settings.copyWith(rightToLeft: value));
  }

  Future<void> setDoublePageSpread(bool value) async {
    if (_settings.doublePageSpread == value) return;
    await _update(_settings.copyWith(doublePageSpread: value));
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
    final clamped = value.clamp(0.45, 1.0);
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
    if (target.isNovelSource) {
      await _update(
        _settings.copyWith(
          activeNovelSourceId: _sourceRegistry.activeNovelSourceId,
        ),
      );
    } else {
      await _update(
        _settings.copyWith(
          activeSourceId: _sourceRegistry.activeMangaSourceId,
        ),
      );
    }
  }

  Future<void> restoreSettings(ReaderSettings restored) async {
    for (final source in _sourceRegistry.allSources) {
      _sourceRegistry.updateBaseUrlFor(
        source.id,
        restored.baseUrlFor(source.id),
      );
    }
    _sourceRegistry.setContentMode(restored.contentMode);
    _sourceRegistry.setActiveSource(restored.activeSourceId);
    _sourceRegistry.setActiveSource(restored.activeNovelSourceId);
    await _update(restored);
  }
}
