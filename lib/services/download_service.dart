import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../core/constants/app_constants.dart';
import '../models/chapter.dart';
import '../models/downloaded_chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';

/// Abstraction for offline chapter storage so production writes to app documents
/// + Hive while unit/widget tests can use an in-memory implementation.
abstract class DownloadService {
  Future<void> init();

  List<DownloadedChapter> loadAllDownloads();
  DownloadedChapter? getDownloadedChapter(
    String sourceId,
    String mangaId,
    String chapterId,
  );

  /// Returns verified local image paths if all cached files exist on disk.
  List<String>? getVerifiedLocalPaths(
    String sourceId,
    String mangaId,
    String chapterId,
  );

  Future<DownloadedChapter> downloadChapterPages({
    required Manga manga,
    required Chapter chapter,
    required List<MangaPage> pages,
    void Function(int completed, int total)? onProgress,
  });

  Future<void> deleteChapter(
    String sourceId,
    String mangaId,
    String chapterId,
  );

  Future<void> clearAllDownloads();
}

/// File-backed offline download service storing images in
/// `<AppDocumentsDir>/offline_chapters/<safeKey>/page_0001.<ext>`
/// and metadata in Hive (`downloads_box`).
class FileDownloadService implements DownloadService {
  FileDownloadService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 30),
                responseType: ResponseType.bytes,
                followRedirects: true,
              ),
            );

  final Dio _dio;
  late Box<String> _box;
  late Directory _rootDir;
  bool _initialized = false;

  @override
  Future<void> init() async {
    if (_initialized) return;
    _box = await Hive.openBox<String>(AppConstants.downloadsBoxName);
    final appDocs = await getApplicationDocumentsDirectory();
    _rootDir = Directory('${appDocs.path}${Platform.pathSeparator}offline_chapters');
    if (!await _rootDir.exists()) {
      await _rootDir.create(recursive: true);
    }
    _initialized = true;
  }

  @override
  List<DownloadedChapter> loadAllDownloads() {
    final list = <DownloadedChapter>[];
    for (final raw in _box.values) {
      try {
        list.add(
          DownloadedChapter.fromJson(jsonDecode(raw) as Map<String, dynamic>),
        );
      } catch (_) {
        // Ignore corrupted metadata records.
      }
    }
    list.sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));
    return list;
  }

  @override
  DownloadedChapter? getDownloadedChapter(
    String sourceId,
    String mangaId,
    String chapterId,
  ) {
    final key = DownloadedChapter.chapterKey(sourceId, mangaId, chapterId);
    final raw = _box.get(key);
    if (raw == null) return null;
    try {
      return DownloadedChapter.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  List<String>? getVerifiedLocalPaths(
    String sourceId,
    String mangaId,
    String chapterId,
  ) {
    final record = getDownloadedChapter(sourceId, mangaId, chapterId);
    if (record == null || record.localPaths.isEmpty) return null;

    for (final path in record.localPaths) {
      if (!File(path).existsSync()) return null;
    }
    return record.localPaths;
  }

  @override
  Future<DownloadedChapter> downloadChapterPages({
    required Manga manga,
    required Chapter chapter,
    required List<MangaPage> pages,
    void Function(int completed, int total)? onProgress,
  }) async {
    if (pages.isEmpty) {
      throw StateError('本章節沒有可下載的圖片');
    }

    final safeDirName = _sanitizeSegment(
      '${manga.sourceId}_${manga.id}_${chapter.id}',
    );
    final chapterDir = Directory(
      '${_rootDir.path}${Platform.pathSeparator}$safeDirName',
    );
    if (await chapterDir.exists()) {
      await chapterDir.delete(recursive: true);
    }
    await chapterDir.create(recursive: true);

    final savedPaths = <String>[];
    var totalBytes = 0;

    try {
      for (var i = 0; i < pages.length; i++) {
        final page = pages[i];
        final response = await _dio.get<List<int>>(
          page.imageUrl,
          options: Options(
            headers: page.headers.isEmpty ? null : page.headers,
            responseType: ResponseType.bytes,
          ),
        );
        final bytes = response.data;
        if (response.statusCode != 200 || bytes == null || bytes.isEmpty) {
          throw StateError('第 ${i + 1} 頁下載失敗（HTTP ${response.statusCode}）');
        }

        final ext = _inferExtension(
          page.imageUrl,
          response.headers.value('content-type'),
        );
        final fileName = 'page_${(i + 1).toString().padLeft(4, '0')}.$ext';
        final file = File(
          '${chapterDir.path}${Platform.pathSeparator}$fileName',
        );
        await file.writeAsBytes(bytes, flush: true);

        savedPaths.add(file.path);
        totalBytes += bytes.length;
        onProgress?.call(i + 1, pages.length);
      }
    } catch (_) {
      // Clean up partial downloads on failure.
      if (await chapterDir.exists()) {
        await chapterDir.delete(recursive: true);
      }
      rethrow;
    }

    final record = DownloadedChapter(
      sourceId: manga.sourceId,
      mangaId: manga.id,
      mangaTitle: manga.title,
      chapterId: chapter.id,
      chapterTitle: chapter.title,
      localPaths: savedPaths,
      totalBytes: totalBytes,
      downloadedAt: DateTime.now(),
    );

    await _box.put(record.key, jsonEncode(record.toJson()));
    return record;
  }

  @override
  Future<void> deleteChapter(
    String sourceId,
    String mangaId,
    String chapterId,
  ) async {
    final key = DownloadedChapter.chapterKey(sourceId, mangaId, chapterId);
    final record = getDownloadedChapter(sourceId, mangaId, chapterId);
    if (record != null && record.localPaths.isNotEmpty) {
      final parentDir = File(record.localPaths.first).parent;
      if (await parentDir.exists()) {
        await parentDir.delete(recursive: true);
      }
    }
    await _box.delete(key);
  }

  @override
  Future<void> clearAllDownloads() async {
    if (await _rootDir.exists()) {
      await _rootDir.delete(recursive: true);
      await _rootDir.create(recursive: true);
    }
    await _box.clear();
  }

  static String _sanitizeSegment(String input) {
    return input.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  }

  static String _inferExtension(String url, String? contentType) {
    final ct = (contentType ?? '').toLowerCase();
    if (ct.contains('webp')) return 'webp';
    if (ct.contains('png')) return 'png';
    if (ct.contains('gif')) return 'gif';
    if (ct.contains('jpeg') || ct.contains('jpg')) return 'jpg';

    final lower = url.toLowerCase();
    if (lower.contains('.webp')) return 'webp';
    if (lower.contains('.png')) return 'png';
    if (lower.contains('.gif')) return 'gif';
    return 'jpg';
  }
}

/// In-memory download service for fast deterministic unit & widget tests.
class MemoryDownloadService implements DownloadService {
  final Map<String, DownloadedChapter> _records = {};

  @override
  Future<void> init() async {}

  @override
  List<DownloadedChapter> loadAllDownloads() =>
      _records.values.toList()
        ..sort((a, b) => b.downloadedAt.compareTo(a.downloadedAt));

  @override
  DownloadedChapter? getDownloadedChapter(
    String sourceId,
    String mangaId,
    String chapterId,
  ) =>
      _records[DownloadedChapter.chapterKey(sourceId, mangaId, chapterId)];

  @override
  List<String>? getVerifiedLocalPaths(
    String sourceId,
    String mangaId,
    String chapterId,
  ) {
    final rec = getDownloadedChapter(sourceId, mangaId, chapterId);
    return (rec != null && rec.localPaths.isNotEmpty) ? rec.localPaths : null;
  }

  @override
  Future<DownloadedChapter> downloadChapterPages({
    required Manga manga,
    required Chapter chapter,
    required List<MangaPage> pages,
    void Function(int completed, int total)? onProgress,
  }) async {
    final paths = <String>[];
    for (var i = 0; i < pages.length; i++) {
      paths.add('/memory/${manga.id}/${chapter.id}/page_${i + 1}.jpg');
      onProgress?.call(i + 1, pages.length);
    }
    final record = DownloadedChapter(
      sourceId: manga.sourceId,
      mangaId: manga.id,
      mangaTitle: manga.title,
      chapterId: chapter.id,
      chapterTitle: chapter.title,
      localPaths: paths,
      totalBytes: pages.length * 102400,
      downloadedAt: DateTime.now(),
    );
    _records[record.key] = record;
    return record;
  }

  @override
  Future<void> deleteChapter(
    String sourceId,
    String mangaId,
    String chapterId,
  ) async {
    _records.remove(DownloadedChapter.chapterKey(sourceId, mangaId, chapterId));
  }

  @override
  Future<void> clearAllDownloads() async {
    _records.clear();
  }
}
