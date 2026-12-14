import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/source_browse.dart';

/// Source Adapter Pattern interface decoupling the UI & local bookshelf
/// from any specific website's HTML/API structure.
abstract class MangaSource {
  /// Unique stable identifier for this source (e.g. 'mangacopy', 'mangadex', 'manhuagui', 'manhuaren', 'mock').
  String get id;

  /// Human-readable display name shown in Settings & Search.
  String get name;

  /// Configurable Base URL so domain changes can be updated from Settings.
  String get baseUrl;
  set baseUrl(String value);

  /// HTTP headers required when loading cover or chapter images (e.g. User-Agent, Referer).
  Map<String, String> get imageHeaders;

  /// Native sort and genre/category filter options supported by this source.
  SourceBrowseOptions get browseOptions;

  /// Browse catalog using this source's native sort and genre filters.
  Future<List<Manga>> browseManga({
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  });

  /// Search manga by keyword.
  Future<List<Manga>> searchManga(String keyword, {int page = 1});

  /// Fetch full metadata (cover, author, description, tags) for a manga URL.
  Future<Manga> getMangaDetail(String url);

  /// Fetch ordered chapter list (oldest -> newest) for a manga URL.
  Future<List<Chapter>> getChapterList(String url);

  /// Fetch all ordered page image URLs (with headers) for a chapter URL.
  Future<List<MangaPage>> getPageImages(String chapterUrl);
}
