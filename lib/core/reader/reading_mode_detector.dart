import '../../models/manga.dart';
import '../../models/reader_settings.dart';

/// Infers the best [ReadingMode] (條漫 vs 日漫) for a given [Manga]
/// based on its source, tags, title, and metadata.
class ReadingModeDetector {
  ReadingModeDetector._();

  /// Sources whose catalog consists almost exclusively of vertical webtoons.
  static const Set<String> _webtoonSources = {
    'line_webtoon',
    'guazi',
  };

  /// Sources whose catalog consists predominantly of paged Japanese / doujin manga.
  static const Set<String> _pagedMangaSources = {
    'klz9',
    'nhentai',
    'wnacg',
    'jmcomic',
  };

  static final RegExp _webtoonKeywords = RegExp(
    r'韓漫|韩漫|條漫|条漫|長條|长条|全彩|彩漫|彩色|國漫|国漫|韓國|韩国|'
    r'\b(?:webtoon|manhwa|manhua|long\s*strip|full\s*color|vertical)\b',
    caseSensitive: false,
  );

  static final RegExp _mangaKeywords = RegExp(
    r'日漫|日本|少年|青年|少女|單行本|单行本|同人|黑白|四格|'
    r'\b(?:manga|doujinshi|tankobon|4-koma)\b',
    caseSensitive: false,
  );

  /// Returns [ReadingMode.webtoon] or [ReadingMode.manga] when a strong genre/source
  /// signal is present, or `null` if indeterminate (caller falls back to user default).
  static ReadingMode? detect(Manga manga) {
    final sourceId = manga.sourceId.trim().toLowerCase();

    // 1. Dark manga or dedicated paged-manga sources default to paged manga mode
    //    unless explicitly tagged as webtoon / long strip.
    final tagText = manga.tags.join(' ');
    if (_webtoonKeywords.hasMatch(tagText)) {
      return ReadingMode.webtoon;
    }

    if (_webtoonSources.contains(sourceId)) {
      return ReadingMode.webtoon;
    }
    if (manga.isDarkManga || _pagedMangaSources.contains(sourceId)) {
      return ReadingMode.manga;
    }

    // 2. Check tags for explicit Japanese manga indicators.
    if (_mangaKeywords.hasMatch(tagText)) {
      return ReadingMode.manga;
    }

    // 3. Check title & description as secondary signals.
    final combined = '${manga.title} ${manga.description}';
    if (_webtoonKeywords.hasMatch(combined)) {
      return ReadingMode.webtoon;
    }
    if (_mangaKeywords.hasMatch(combined)) {
      return ReadingMode.manga;
    }

    return null;
  }

  /// Resolves the effective reading mode, respecting [autoSwitch] and [fallback].
  static ReadingMode resolve({
    required Manga manga,
    required ReadingMode fallback,
    required bool autoSwitch,
  }) {
    if (!autoSwitch) return fallback;
    return detect(manga) ?? fallback;
  }
}
