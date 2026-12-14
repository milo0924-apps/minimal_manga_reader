import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../models/chapter.dart';
import '../models/downloaded_chapter.dart';
import '../models/manga.dart';
import '../services/download_service.dart';
import '../sources/source_registry.dart';

class DownloadTask {
  const DownloadTask({
    required this.manga,
    required this.chapter,
  });

  final Manga manga;
  final Chapter chapter;

  String get key => DownloadedChapter.chapterKey(
        manga.sourceId,
        manga.id,
        chapter.id,
      );
}

class DownloadProgressInfo {
  const DownloadProgressInfo({
    required this.completed,
    required this.total,
  });

  final int completed;
  final int total;

  double get fraction => total <= 0 ? 0 : (completed / total).clamp(0.0, 1.0);
}

class DownloadProvider extends ChangeNotifier {
  DownloadProvider({
    required DownloadService downloadService,
    required SourceRegistry sourceRegistry,
  })  : _downloadService = downloadService,
        _sourceRegistry = sourceRegistry {
    _reload();
  }

  final DownloadService _downloadService;
  final SourceRegistry _sourceRegistry;

  List<DownloadedChapter> _downloads = [];
  final Map<String, DownloadedChapter> _downloadsByKey = {};

  final Queue<DownloadTask> _queue = Queue<DownloadTask>();
  final Set<String> _queuedKeys = {};

  DownloadTask? _activeTask;
  DownloadProgressInfo? _activeProgress;
  String? _lastError;
  bool _isProcessing = false;

  List<DownloadedChapter> get downloads => List.unmodifiable(_downloads);
  DownloadTask? get activeTask => _activeTask;
  DownloadProgressInfo? get activeProgress => _activeProgress;
  String? get lastError => _lastError;
  int get queuedCount => _queue.length + (_activeTask != null ? 1 : 0);

  int get totalDownloadedChapters => _downloads.length;

  int get totalStorageBytes =>
      _downloads.fold<int>(0, (sum, item) => sum + item.totalBytes);

  String get formattedTotalSize {
    final bytes = totalStorageBytes;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  void _reload() {
    _downloads = _downloadService.loadAllDownloads();
    _downloadsByKey
      ..clear()
      ..addEntries(_downloads.map((d) => MapEntry(d.key, d)));
  }

  String _keyOf(Manga manga, Chapter chapter) =>
      DownloadedChapter.chapterKey(manga.sourceId, manga.id, chapter.id);

  bool isDownloaded(Manga manga, Chapter chapter) =>
      _downloadsByKey.containsKey(_keyOf(manga, chapter));

  bool isDownloading(Manga manga, Chapter chapter) =>
      _activeTask?.key == _keyOf(manga, chapter);

  bool isQueued(Manga manga, Chapter chapter) =>
      _queuedKeys.contains(_keyOf(manga, chapter));

  DownloadProgressInfo? progressFor(Manga manga, Chapter chapter) {
    if (!isDownloading(manga, chapter)) return null;
    return _activeProgress;
  }

  /// Offline-first lookup used by [ReaderScreen].
  List<String>? getVerifiedLocalPaths(Manga manga, Chapter chapter) {
    return _downloadService.getVerifiedLocalPaths(
      manga.sourceId,
      manga.id,
      chapter.id,
    );
  }

  int downloadedCountForManga(Manga manga) {
    return _downloads
        .where((d) => d.sourceId == manga.sourceId && d.mangaId == manga.id)
        .length;
  }

  /// Adds one or more chapters to the background FIFO download queue.
  int enqueueChapters({
    required Manga manga,
    required List<Chapter> chapters,
  }) {
    var added = 0;
    for (final chapter in chapters) {
      final task = DownloadTask(manga: manga, chapter: chapter);
      if (_downloadsByKey.containsKey(task.key) ||
          _queuedKeys.contains(task.key) ||
          _activeTask?.key == task.key) {
        continue;
      }
      _queue.addLast(task);
      _queuedKeys.add(task.key);
      added++;
    }

    if (added > 0) {
      notifyListeners();
      unawaited(_processQueue());
    }
    return added;
  }

  Future<void> _processQueue() async {
    if (_isProcessing) return;
    _isProcessing = true;

    try {
      while (_queue.isNotEmpty) {
        final task = _queue.removeFirst();
        _queuedKeys.remove(task.key);
        _activeTask = task;
        _activeProgress = const DownloadProgressInfo(completed: 0, total: 0);
        _lastError = null;
        notifyListeners();

        try {
          final source = _sourceRegistry.resolve(task.manga.sourceId);
          final pages = await source.getPageImages(task.chapter.url);
          if (pages.isEmpty) {
            throw StateError('章節「${task.chapter.title}」沒有可下載圖片');
          }

          await _downloadService.downloadChapterPages(
            manga: task.manga,
            chapter: task.chapter,
            pages: pages,
            onProgress: (completed, total) {
              _activeProgress = DownloadProgressInfo(
                completed: completed,
                total: total,
              );
              notifyListeners();
            },
          );
          _reload();
        } catch (e) {
          _lastError = '下載「${task.chapter.title}」失敗：$e';
        } finally {
          _activeTask = null;
          _activeProgress = null;
          notifyListeners();
        }
      }
    } finally {
      _isProcessing = false;
    }
  }

  Future<void> deleteChapter(Manga manga, Chapter chapter) async {
    await _downloadService.deleteChapter(
      manga.sourceId,
      manga.id,
      chapter.id,
    );
    _reload();
    notifyListeners();
  }

  Future<void> clearAllDownloads() async {
    _queue.clear();
    _queuedKeys.clear();
    await _downloadService.clearAllDownloads();
    _reload();
    notifyListeners();
  }
}
