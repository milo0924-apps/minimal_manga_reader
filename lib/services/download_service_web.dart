import 'package:dio/dio.dart';

import '../models/chapter.dart';
import '../models/downloaded_chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import 'download_service.dart';

/// Web-safe stub for [FileDownloadService] since browser sandboxes do not expose
/// local filesystem paths (`dart:io`). Online streaming & browser image caching
/// continue to work natively on iOS Safari / Chrome.
class FileDownloadService implements DownloadService {
  FileDownloadService({Dio? dio});

  @override
  Future<void> init() async {}

  @override
  List<DownloadedChapter> loadAllDownloads() => const [];

  @override
  DownloadedChapter? getDownloadedChapter(
    String sourceId,
    String mangaId,
    String chapterId,
  ) =>
      null;

  @override
  List<String>? getVerifiedLocalPaths(
    String sourceId,
    String mangaId,
    String chapterId,
  ) =>
      null;

  @override
  Future<DownloadedChapter> downloadChapterPages({
    required Manga manga,
    required Chapter chapter,
    required List<MangaPage> pages,
    void Function(int completed, int total)? onProgress,
  }) async {
    throw UnsupportedError('網頁版不支援本機檔案離線下載，請直接線上閱讀');
  }

  @override
  Future<void> deleteChapter(
    String sourceId,
    String mangaId,
    String chapterId,
  ) async {}

  @override
  Future<void> clearAllDownloads() async {}
}
