import 'dart:ui' show Size;

import '../../models/manga.dart';
import '../../models/reader_settings.dart';

/// Infers [ReadingMode] (條漫 vs 日漫) for a [Manga] using:
/// 1. High-confidence source & explicit format tags (never fuzzy prose words
///    like "少年"/"日本" in descriptions that caused false switches), and
/// 2. Actual decoded page image aspect ratios (`height / width`) via
///    [detectFromPageSizes].
class ReadingModeDetector {
  ReadingModeDetector._();

  /// Sources whose catalog consists almost exclusively of vertical webtoons.
  static const Set<String> _webtoonSources = {
    'linewebtoon',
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

  /// Strict format tags that unambiguously denote a vertical webtoon / strip.
  static final RegExp _webtoonTagKeywords = RegExp(
    r'韓漫|韩漫|條漫|条漫|長條|长条|全彩條漫|全彩条漫|'
    r'\b(?:webtoon|manhwa|long\s*strip|vertical\s*scroll)\b',
    caseSensitive: false,
  );

  /// Strict format tags that unambiguously denote traditional paged manga.
  static final RegExp _mangaTagKeywords = RegExp(
    r'日漫|黑白|單行本|单行本|四格|同人誌|同人志|'
    r'\b(?:manga|doujinshi|tankobon|4-koma)\b',
    caseSensitive: false,
  );

  /// Returns [ReadingMode.webtoon] or [ReadingMode.manga] only when a strong
  /// source or explicit tag signal is present; otherwise returns `null` so the
  /// reader can probe real page dimensions or keep the user's manual default.
  static ReadingMode? detect(Manga manga) {
    final sourceId = manga.sourceId.trim().toLowerCase();

    // 1. Dedicated webtoon or paged-manga sources take top priority.
    if (_webtoonSources.contains(sourceId)) {
      return ReadingMode.webtoon;
    }

    final tagText = manga.tags.join(' ');
    if (_webtoonTagKeywords.hasMatch(tagText)) {
      return ReadingMode.webtoon;
    }

    if (manga.isDarkManga || _pagedMangaSources.contains(sourceId)) {
      return ReadingMode.manga;
    }

    if (_mangaTagKeywords.hasMatch(tagText)) {
      return ReadingMode.manga;
    }

    // 2. Check title only for explicit format markers (e.g. "[條漫]" / "Webtoon");
    //    deliberately skip free-text descriptions to avoid false positives.
    if (_webtoonTagKeywords.hasMatch(manga.title)) {
      return ReadingMode.webtoon;
    }

    return null;
  }

  /// Infers reading mode from actual decoded page dimensions (`width x height`).
  ///
  /// - Vertical webtoon strips typically have `height / width >= 2.2` (or average `>= 1.9`).
  /// - Traditional paged manga pages almost always fall within `0.60 .. 1.65`
  ///   (including landscape double spreads and standard B5 single pages) with
  ///   typical chapter lengths (`<= 65` pages).
  static ReadingMode? detectFromPageSizes(
    List<Size> pageSizes, {
    int? totalPages,
  }) {
    final valid = pageSizes
        .where((s) => s.width > 0 && s.height > 0)
        .toList(growable: false);
    if (valid.isEmpty) return null;

    final ratios = valid.map((s) => s.height / s.width).toList(growable: false);
    final hasTallStrip = ratios.any((r) => r >= 2.2);
    final avgRatio = ratios.reduce((a, b) => a + b) / ratios.length;

    if (hasTallStrip || avgRatio >= 1.9) {
      return ReadingMode.webtoon;
    }

    if (valid.length >= 2) {
      final allClassicPaged = ratios.every((r) => r >= 0.55 && r <= 1.65);
      final looksLikeManyWebtoonSlices = totalPages != null && totalPages > 65;
      if (allClassicPaged && !looksLikeManyWebtoonSlices) {
        return ReadingMode.manga;
      }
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
