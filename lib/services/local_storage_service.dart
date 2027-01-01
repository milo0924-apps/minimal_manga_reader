import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';

import '../core/constants/app_constants.dart';
import '../models/reader_settings.dart';
import '../models/reading_progress.dart';
import '../models/web_bookmark.dart';

/// Abstraction over local persistence so production uses Hive and tests can use in-memory storage.
abstract class LocalStorageService {
  Future<void> init();

  List<ReadingProgress> loadAllProgress();
  ReadingProgress? getProgress(String mangaKey);
  Future<void> saveProgress(ReadingProgress progress);
  Future<void> deleteProgress(String mangaKey);

  ReaderSettings loadSettings();
  Future<void> saveSettings(ReaderSettings settings);

  List<String> loadSearchHistory();
  Future<void> saveSearchHistory(List<String> history);

  List<WebBookmark> loadWebBookmarks();
  Future<void> saveWebBookmarks(List<WebBookmark> bookmarks);

  /// Optional device-local key-value slot (never included in manual JSON export
  /// or cloud settings sync) used for desktop auth session persistence.
  String? readDeviceLocalValue(String key) => null;
  Future<void> writeDeviceLocalValue(String key, String? value) async {}
}

/// Hive-backed local storage (stores JSON strings to avoid build_runner / TypeAdapter boilerplate).
class HiveLocalStorageService implements LocalStorageService {
  late Box<String> _bookshelfBox;
  late Box<String> _settingsBox;
  late Box<String> _searchHistoryBox;
  late Box<String> _webBookmarksBox;
  bool _initialized = false;

  static const String _settingsKey = 'reader_settings';
  static const String _historyKey = 'history_list';
  static const String _bookmarksKey = 'bookmarks_list';

  @override
  Future<void> init({String? overrideDirectoryPath}) async {
    if (_initialized) return;
    final customDir = overrideDirectoryPath?.trim();
    if (customDir != null && customDir.isNotEmpty) {
      Hive.init(customDir);
    } else {
      await Hive.initFlutter();
    }
    _bookshelfBox = await Hive.openBox<String>(AppConstants.bookshelfBoxName);
    _settingsBox = await Hive.openBox<String>(AppConstants.settingsBoxName);
    _searchHistoryBox =
        await Hive.openBox<String>(AppConstants.searchHistoryBoxName);
    _webBookmarksBox =
        await Hive.openBox<String>(AppConstants.webBookmarksBoxName);
    _initialized = true;
  }

  static String storageKey(String sourceId, String mangaId) =>
      '$sourceId::$mangaId';

  @override
  List<ReadingProgress> loadAllProgress() {
    final result = <ReadingProgress>[];
    for (final raw in _bookshelfBox.values) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        result.add(ReadingProgress.fromJson(decoded));
      } catch (_) {
        // Skip corrupted entries gracefully.
      }
    }
    result.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return result;
  }

  @override
  ReadingProgress? getProgress(String mangaKey) {
    final raw = _bookshelfBox.get(mangaKey);
    if (raw == null) return null;
    try {
      return ReadingProgress.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> saveProgress(ReadingProgress progress) async {
    final key = storageKey(progress.manga.sourceId, progress.manga.id);
    await _bookshelfBox.put(key, jsonEncode(progress.toJson()));
  }

  @override
  Future<void> deleteProgress(String mangaKey) async {
    await _bookshelfBox.delete(mangaKey);
  }

  @override
  ReaderSettings loadSettings() {
    final raw = _settingsBox.get(_settingsKey);
    if (raw == null) return const ReaderSettings();
    try {
      return ReaderSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const ReaderSettings();
    }
  }

  @override
  Future<void> saveSettings(ReaderSettings settings) async {
    await _settingsBox.put(_settingsKey, jsonEncode(settings.toJson()));
  }

  @override
  List<String> loadSearchHistory() {
    final raw = _searchHistoryBox.get(_historyKey);
    if (raw == null) return <String>[];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list.map((e) => e.toString()).toList();
    } catch (_) {
      return <String>[];
    }
  }

  @override
  Future<void> saveSearchHistory(List<String> history) async {
    await _searchHistoryBox.put(_historyKey, jsonEncode(history));
  }

  @override
  List<WebBookmark> loadWebBookmarks() {
    final raw = _webBookmarksBox.get(_bookmarksKey);
    if (raw == null) return <WebBookmark>[];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<dynamic, dynamic>>()
          .map((e) => WebBookmark.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return <WebBookmark>[];
    }
  }

  @override
  Future<void> saveWebBookmarks(List<WebBookmark> bookmarks) async {
    await _webBookmarksBox.put(
      _bookmarksKey,
      jsonEncode(bookmarks.map((b) => b.toJson()).toList()),
    );
  }

  @override
  String? readDeviceLocalValue(String key) => _settingsBox.get(key);

  @override
  Future<void> writeDeviceLocalValue(String key, String? value) async {
    if (value == null) {
      await _settingsBox.delete(key);
    } else {
      await _settingsBox.put(key, value);
    }
  }
}

/// In-memory storage used for unit and widget tests.
class MemoryLocalStorageService implements LocalStorageService {
  final Map<String, ReadingProgress> _progress = {};
  final Map<String, String> _deviceLocal = {};
  ReaderSettings _settings = const ReaderSettings();
  List<String> _history = [];
  List<WebBookmark> _bookmarks = [];

  @override
  Future<void> init() async {}

  @override
  List<ReadingProgress> loadAllProgress() {
    final list = _progress.values.toList();
    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  @override
  ReadingProgress? getProgress(String mangaKey) => _progress[mangaKey];

  @override
  Future<void> saveProgress(ReadingProgress progress) async {
    final key = HiveLocalStorageService.storageKey(
      progress.manga.sourceId,
      progress.manga.id,
    );
    _progress[key] = progress;
  }

  @override
  Future<void> deleteProgress(String mangaKey) async {
    _progress.remove(mangaKey);
  }

  @override
  ReaderSettings loadSettings() => _settings;

  @override
  Future<void> saveSettings(ReaderSettings settings) async {
    _settings = settings;
  }

  @override
  List<String> loadSearchHistory() => List<String>.from(_history);

  @override
  Future<void> saveSearchHistory(List<String> history) async {
    _history = List<String>.from(history);
  }

  @override
  List<WebBookmark> loadWebBookmarks() => List<WebBookmark>.from(_bookmarks);

  @override
  Future<void> saveWebBookmarks(List<WebBookmark> bookmarks) async {
    _bookmarks = List<WebBookmark>.from(bookmarks);
  }

  @override
  String? readDeviceLocalValue(String key) => _deviceLocal[key];

  @override
  Future<void> writeDeviceLocalValue(String key, String? value) async {
    if (value == null) {
      _deviceLocal.remove(key);
    } else {
      _deviceLocal[key] = value;
    }
  }
}
