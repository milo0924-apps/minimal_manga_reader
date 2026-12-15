import '../models/chapter.dart';
import '../models/downloaded_chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';

export 'download_service_web.dart'
    if (dart.library.io) 'download_service_io.dart';

/// Abstraction for offline chapter storage so production writes to app documents
/// + Hive on Android/iOS while Web and unit/widget tests use safe in-memory storage.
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
