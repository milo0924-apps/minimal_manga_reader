import 'package:flutter/foundation.dart';

import '../core/constants/app_constants.dart';
import '../models/web_bookmark.dart';
import '../services/local_storage_service.dart';

class WebBookmarkProvider extends ChangeNotifier {
  WebBookmarkProvider({required LocalStorageService storage})
      : _storage = storage {
    _bookmarks = List<WebBookmark>.from(_storage.loadWebBookmarks());
    if (_bookmarks.isEmpty) {
      _bookmarks = [
        WebBookmark(
          id: 'default_baozimh',
          title: '包子漫畫',
          url: AppConstants.defaultWebBrowserUrl,
          createdAt: DateTime.now(),
        ),
        WebBookmark(
          id: 'default_bilinovel',
          title: '嗶哩輕小說',
          url: AppConstants.defaultBilinovelBaseUrl,
          createdAt: DateTime.now(),
        ),
        WebBookmark(
          id: 'default_esjzone',
          title: 'ESJ Zone',
          url: AppConstants.defaultEsjZoneBaseUrl,
          createdAt: DateTime.now(),
        ),
      ];
    }
  }

  final LocalStorageService _storage;
  late List<WebBookmark> _bookmarks;

  List<WebBookmark> get bookmarks => List.unmodifiable(_bookmarks);

  static String _normalizeUrl(String url) {
    final trimmed = url.trim();
    return trimmed.endsWith('/') && trimmed.length > 8
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  bool isBookmarked(String url) {
    final target = _normalizeUrl(url);
    return _bookmarks.any((b) => _normalizeUrl(b.url) == target);
  }

  Future<bool> toggleBookmark({
    required String title,
    required String url,
  }) async {
    final normalized = _normalizeUrl(url);
    if (normalized.isEmpty) return false;

    final existingIdx =
        _bookmarks.indexWhere((b) => _normalizeUrl(b.url) == normalized);
    if (existingIdx != -1) {
      _bookmarks.removeAt(existingIdx);
      await _storage.saveWebBookmarks(_bookmarks);
      notifyListeners();
      return false;
    }

    final cleanTitle = title.trim().isNotEmpty ? title.trim() : normalized;
    _bookmarks.insert(
      0,
      WebBookmark(
        id: 'bm_${DateTime.now().microsecondsSinceEpoch}',
        title: cleanTitle,
        url: normalized,
        createdAt: DateTime.now(),
      ),
    );
    await _storage.saveWebBookmarks(_bookmarks);
    notifyListeners();
    return true;
  }

  Future<void> removeBookmarkById(String id) async {
    _bookmarks.removeWhere((b) => b.id == id);
    await _storage.saveWebBookmarks(_bookmarks);
    notifyListeners();
  }
}
