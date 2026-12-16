import '../models/anime_video_source.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/manga_page.dart';
import '../models/novel_content.dart';
import '../models/reader_settings.dart';
import '../models/source_browse.dart';

/// Source Adapter Pattern interface decoupling the UI & local bookshelf
/// from any specific website's HTML/API structure.
abstract class MangaSource {
  /// Unique stable identifier for this source.
  String get id;

  /// Human-readable display name shown in Settings & Search.
  String get name;

  /// Whether this source provides Light Novels (text + optional illustrations)
  /// instead of image-based Manga chapters.
  bool get isNovelSource => false;

  /// Content category this source belongs to (Manga, Light Novel, or Dark Manga).
  AppContentMode get contentMode =>
      isNovelSource ? AppContentMode.novel : AppContentMode.manga;

  /// True for offline test/mock sources (hidden from normal UI by default).
  bool get isMockSource => false;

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

  /// Search works by keyword.
  Future<List<Manga>> searchManga(String keyword, {int page = 1});

  /// Search works by keyword with active sort/category filter context
  /// (e.g. searching specifically by Artist or Group/Circle in Dark Manga mode).
  Future<List<Manga>> searchMangaWithFilter(
    String keyword, {
    SourceBrowseFilter filter = const SourceBrowseFilter(),
    int page = 1,
  }) =>
      searchManga(keyword, page: page);

  /// Fetch full metadata (cover, author, description, tags) for a work URL.
  Future<Manga> getMangaDetail(String url);

  /// Fetch ordered chapter/volume list (oldest -> newest) for a work URL.
  Future<List<Chapter>> getChapterList(String url);

  /// Fetch all ordered page image URLs (with headers) for a manga chapter URL.
  Future<List<MangaPage>> getPageImages(String chapterUrl);

  /// Fetch decoded text sections (and inline illustrations) for a light novel chapter/volume URL.
  Future<NovelChapterContent> getNovelContent(String chapterUrl) async {
    throw UnsupportedError('此資料來源（$name）不支援輕小說文字內容');
  }

  /// Resolve a direct-playable video stream (`.m3u8`, `.mp4`, or clean embed) for an anime episode.
  Future<AnimeVideoSource> getAnimeVideoSource(String episodeUrl) async {
    throw UnsupportedError('此資料來源（$name）不支援直接播放影片');
  }
}
