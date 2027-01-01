import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/chapters/chapter_classifier.dart';
import '../core/notifications/bookshelf_update_notification_formatter.dart';
import '../core/text/chinese_converter.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/reader_settings.dart';
import '../models/reading_progress.dart';
import '../services/local_storage_service.dart';
import '../sources/manga_source.dart';
import '../sources/mock_manga_source.dart';
import '../sources/source_registry.dart';

class BookshelfProvider extends ChangeNotifier {
  BookshelfProvider({
    required LocalStorageService storage,
    required SourceRegistry sourceRegistry,
  })  : _storage = storage,
        _sourceRegistry = sourceRegistry {
    _reload();
  }

  final LocalStorageService _storage;
  final SourceRegistry _sourceRegistry;

  List<ReadingProgress> _allEntries = [];
  final Map<String, DateTime> _deletedAtByKey = {};
  bool _isCheckingUpdates = false;
  bool _isAutoRefreshing = false;
  int _checkProgressCount = 0;
  int _checkTotalCount = 0;
  int _lastRefreshCheckedCount = 0;
  int _lastRefreshFailedCount = 0;
  DateTime? _lastRefreshAt;
  String? _lastRefreshMessage;
  List<BookshelfUpdateHit> _lastUpdatedHits = const [];

  Map<String, DateTime> get deletedAtByKey => Map.unmodifiable(_deletedAtByKey);

  List<ReadingProgress> get favorites =>
      _allEntries.where((e) => e.isFavorite).toList(growable: false);

  List<ReadingProgress> favoritesForMode({
    bool? isNovelMode,
    AppContentMode? contentMode,
  }) {
    final resolvedMode = contentMode ??
        (isNovelMode == null
            ? null
            : (isNovelMode ? AppContentMode.novel : AppContentMode.manga));
    return _allEntries
        .where(
          (e) =>
              e.isFavorite &&
              (resolvedMode == null || e.manga.contentMode == resolvedMode),
        )
        .toList(growable: false);
  }

  /// Returns favorited items filtered by optional [contentMode] / [isNovelMode],
  /// [sourceFilter], and [onlyUpdated], sorted according to [sortOrder].
  List<ReadingProgress> sortedFavorites({
    required BookshelfSortOrder sortOrder,
    String? sourceFilter,
    bool onlyUpdated = false,
    bool? isNovelMode,
    AppContentMode? contentMode,
  }) {
    final resolvedMode = contentMode ??
        (isNovelMode == null
            ? null
            : (isNovelMode ? AppContentMode.novel : AppContentMode.manga));
    var list = _allEntries.where((e) => e.isFavorite);
    if (resolvedMode != null) {
      list = list.where((e) => e.manga.contentMode == resolvedMode);
    }
    if (sourceFilter != null && sourceFilter.isNotEmpty) {
      list = list.where((e) => e.manga.sourceId == sourceFilter);
    }
    if (onlyUpdated) {
      list = list.where((e) => e.hasActiveNewChapters || e.isRecentlyUpdated);
    }
    final result = list.toList();

    result.sort((a, b) {
      switch (sortOrder) {
        case BookshelfSortOrder.recentlyRead:
          final ra = a.lastReadAt ?? a.updatedAt;
          final rb = b.lastReadAt ?? b.updatedAt;
          return rb.compareTo(ra);
        case BookshelfSortOrder.latestUpdate:
          // Sort strictly by newest normalized release date (YYYY-MM-DD) descending.
          // Items with a known date always appear above items without a date;
          // tie-break same-day items by unread NEW badge, then most recent update timestamp.
          final da = a.effectiveLastUpdatedDate;
          final db = b.effectiveLastUpdatedDate;
          if (da != db) {
            if (da == null) return 1;
            if (db == null) return -1;
            return db.compareTo(da);
          }
          if (a.hasActiveNewChapters != b.hasActiveNewChapters) {
            return a.hasActiveNewChapters ? -1 : 1;
          }
          return b.updatedAt.compareTo(a.updatedAt);
        case BookshelfSortOrder.addedAt:
          final aa = a.addedAt ?? a.updatedAt;
          final ab = b.addedAt ?? b.updatedAt;
          return ab.compareTo(aa);
        case BookshelfSortOrder.titleAsc:
          return a.manga.title
              .toLowerCase()
              .compareTo(b.manga.title.toLowerCase());
      }
    });
    return result;
  }

  List<ReadingProgress> get readingHistory {
    final list = _allEntries.where((e) => e.isInHistory).toList();
    list.sort((a, b) => b.lastReadAt!.compareTo(a.lastReadAt!));
    return List.unmodifiable(list);
  }

  List<ReadingProgress> readingHistoryForMode({
    bool? isNovelMode,
    AppContentMode? contentMode,
  }) {
    final resolvedMode = contentMode ??
        (isNovelMode == null
            ? null
            : (isNovelMode ? AppContentMode.novel : AppContentMode.manga));
    final list = _allEntries
        .where(
          (e) =>
              e.isInHistory &&
              (resolvedMode == null || e.manga.contentMode == resolvedMode),
        )
        .toList();
    list.sort((a, b) => b.lastReadAt!.compareTo(a.lastReadAt!));
    return List.unmodifiable(list);
  }

  List<ReadingProgress> get recentHistory => readingHistory;

  bool get isCheckingUpdates => _isCheckingUpdates;
  bool get isAutoRefreshing => _isAutoRefreshing;
  int get checkProgressCount => _checkProgressCount;
  int get checkTotalCount => _checkTotalCount;
  int get lastRefreshCheckedCount => _lastRefreshCheckedCount;
  int get lastRefreshFailedCount => _lastRefreshFailedCount;
  DateTime? get lastRefreshAt => _lastRefreshAt;
  String? get lastRefreshMessage => _lastRefreshMessage;
  List<BookshelfUpdateHit> get lastUpdatedHits =>
      List.unmodifiable(_lastUpdatedHits);

  String _keyOf(Manga manga) =>
      HiveLocalStorageService.storageKey(manga.sourceId, manga.id);

  ReadingProgress? getProgress(Manga manga) {
    final key = _keyOf(manga);
    for (final item in _allEntries) {
      if (_keyOf(item.manga) == key) return item;
    }
    return null;
  }

  bool isFavorite(Manga manga) => getProgress(manga)?.isFavorite ?? false;

  void _reload() {
    _allEntries = _storage
        .loadAllProgress()
        .map((e) => e.sanitizeStaleNewFlags())
        .toList();
  }

  /// Seed initial mock favorites on first launch so the bookshelf isn't empty during Step 1 testing.
  Future<void> seedDemoBookshelfIfEmpty() async {
    if (_allEntries.isNotEmpty) return;
    final source = _sourceRegistry.activeSource;
    if (source is! MockMangaSource) return;

    final demoManga = await source.searchManga('');
    for (final manga in demoManga.take(3)) {
      final chapters = await source.getChapterList(manga.url);
      final entry = ReadingProgress(
        manga: manga,
        isFavorite: true,
        knownChapterCount: chapters.length,
        latestChapterTitle: chapters.isNotEmpty ? chapters.last.title : null,
        updatedAt: DateTime.now(),
      );
      await _storage.saveProgress(entry);
    }
    _reload();
    notifyListeners();
  }

  Future<void> toggleFavorite(
    Manga manga, {
    List<Chapter>? knownChapters,
  }) async {
    final existing = getProgress(manga);
    final nextFavorite = !(existing?.isFavorite ?? false);

    final now = DateTime.now();
    final primaryLatest = (knownChapters != null && knownChapters.isNotEmpty)
        ? ChapterClassifier.pickLatestPrimaryChapter(knownChapters)
        : null;
    final chapterDate = knownChapters != null
        ? ChapterClassifier.extractLatestDate(knownChapters)
        : null;
    final freshDate = ChapterClassifier.maxDate([
      chapterDate,
      manga.normalizedUpdatedDate,
    ]);
    final resolvedDate = freshDate ?? existing?.effectiveLastUpdatedDate;

    final updated = ReadingProgress(
      manga: resolvedDate != null
          ? manga.copyWith(lastUpdatedAt: resolvedDate)
          : manga,
      isFavorite: nextFavorite,
      lastChapterId: existing?.lastChapterId,
      lastChapterTitle: existing?.lastChapterTitle,
      lastChapterUrl: existing?.lastChapterUrl,
      lastPageIndex: existing?.lastPageIndex ?? 0,
      totalPages: existing?.totalPages ?? 0,
      knownChapterCount: knownChapters?.length ?? existing?.knownChapterCount ?? 0,
      latestChapterTitle: primaryLatest?.title ??
          existing?.latestChapterTitle ??
          manga.latestChapterTitle,
      latestChapterDate: resolvedDate,
      hasNewChapters: false,
      newChapterIds: existing?.newChapterIds ?? const [],
      addedAt: nextFavorite ? (existing?.addedAt ?? now) : null,
      lastReadAt: existing?.lastReadAt,
      updatedAt: now,
    );

    if (!updated.isFavorite && !updated.isInHistory) {
      final key = _keyOf(manga);
      await _storage.deleteProgress(key);
      _deletedAtByKey[key] = now;
    } else {
      _deletedAtByKey.remove(_keyOf(manga));
      await _storage.saveProgress(updated);
    }
    _reload();
    notifyListeners();
  }

  Future<void> updateReadingProgress({
    required Manga manga,
    required Chapter chapter,
    required int pageIndex,
    required int totalPages,
    int? totalChapterCount,
    String? latestChapterTitle,
    bool isLatestChapter = false,
  }) async {
    final now = DateTime.now();
    final existing = getProgress(manga);
    final resolvedLatestTitle =
        latestChapterTitle ?? existing?.latestChapterTitle;
    final isReadingLatest = isLatestChapter ||
        (resolvedLatestTitle != null &&
            resolvedLatestTitle == chapter.title) ||
        (existing != null &&
            existing.knownChapterCount > 0 &&
            chapter.index >= existing.knownChapterCount - 1);

    final remainingNewIds = isReadingLatest
        ? const <String>[]
        : (existing?.newChapterIds ?? const <String>[])
            .where((id) => id != chapter.id)
            .toList();
    final resolvedDate = manga.normalizedUpdatedDate != null
        ? ChapterClassifier.maxDate([
            manga.normalizedUpdatedDate,
            chapter.publishedAt,
          ])
        : ChapterClassifier.maxDate([
            existing?.effectiveLastUpdatedDate,
            chapter.publishedAt,
          ]);
    final isStaleDate = resolvedDate != null &&
        !ChapterClassifier.isWithinDays(
          resolvedDate,
          days: ReadingProgress.staleNewBadgeDays,
        );
    final cleanedNewIds = isStaleDate ? const <String>[] : remainingNewIds;

    final updated = ReadingProgress(
      manga: resolvedDate != null
          ? manga.copyWith(lastUpdatedAt: resolvedDate)
          : manga,
      isFavorite: existing?.isFavorite ?? false,
      lastChapterId: chapter.id,
      lastChapterTitle: chapter.title,
      lastChapterUrl: chapter.url,
      lastPageIndex: pageIndex,
      totalPages: totalPages,
      knownChapterCount: totalChapterCount ?? existing?.knownChapterCount ?? 0,
      latestChapterTitle: resolvedLatestTitle ?? chapter.title,
      latestChapterDate: resolvedDate,
      hasNewChapters: !isStaleDate && !isReadingLatest && cleanedNewIds.isNotEmpty
          ? (existing?.hasNewChapters ?? false)
          : false,
      newChapterIds: cleanedNewIds,
      readLatestChapterId:
          isReadingLatest ? chapter.id : existing?.readLatestChapterId,
      readLatestUpdatedDate: isReadingLatest
          ? (resolvedDate ?? existing?.readLatestUpdatedDate)
          : existing?.readLatestUpdatedDate,
      addedAt: existing?.addedAt,
      lastReadAt: now,
      updatedAt: now,
    );

    _deletedAtByKey.remove(_keyOf(manga));
    await _storage.saveProgress(updated);
    _reload();
    notifyListeners();
  }

  /// Removes a single manga from Reading History without removing it from Bookshelf.
  Future<void> removeFromHistory(Manga manga) async {
    final existing = getProgress(manga);
    if (existing == null) return;

    if (existing.isFavorite) {
      await _storage.saveProgress(
        existing.copyWith(clearLastReadAt: true, updatedAt: DateTime.now()),
      );
    } else {
      final key = _keyOf(manga);
      await _storage.deleteProgress(key);
      _deletedAtByKey[key] = DateTime.now();
    }
    _reload();
    notifyListeners();
  }

  /// Clears entries from Reading History (optionally scoped to [contentMode] / [isNovelMode])
  /// while preserving favorited Bookshelf items.
  Future<void> clearReadingHistory({
    bool? isNovelMode,
    AppContentMode? contentMode,
  }) async {
    final resolvedMode = contentMode ??
        (isNovelMode == null
            ? null
            : (isNovelMode ? AppContentMode.novel : AppContentMode.manga));
    final targets = resolvedMode == null
        ? readingHistory
        : readingHistoryForMode(contentMode: resolvedMode);
    final now = DateTime.now();
    for (final entry in targets) {
      if (entry.isFavorite) {
        await _storage.saveProgress(
          entry.copyWith(clearLastReadAt: true, updatedAt: now),
        );
      } else {
        final key = _keyOf(entry.manga);
        await _storage.deleteProgress(key);
        _deletedAtByKey[key] = now;
      }
    }
    _reload();
    notifyListeners();
  }

  /// Clears the Bookshelf card's red NEW indicator while preserving [newChapterIds]
  /// so the detail screen still highlights the specific newly updated chapter(s).
  Future<void> clearNewBadge(Manga manga) async {
    final existing = getProgress(manga);
    if (existing == null || !existing.hasNewChapters) return;
    await _storage.saveProgress(existing.copyWith(hasNewChapters: false));
    _reload();
    notifyListeners();
  }

  static String _normalizeChapterTitle(String? raw) {
    if (raw == null) return '';
    final trimmed = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (trimmed.isEmpty) return '';
    return ChineseConverter.toTraditional(trimmed).toLowerCase();
  }

  /// Accurately detects newly added chapters even when a source appends volume
  /// (`卷`) or extra (`番外`) groups after the main serialized (`話`) group, or
  /// when `knownChapterCount` was 0 / unchanged due to removed notice chapters.
  static List<Chapter> detectNewlyAddedChapters({
    required ReadingProgress entry,
    required List<Chapter> chapters,
    required Chapter primaryLatest,
    required bool isStaleDate,
    String? liveChapterDate,
  }) {
    if (isStaleDate || chapters.isEmpty) return const [];

    final prevTitleNorm = _normalizeChapterTitle(entry.latestChapterTitle);
    final latestTitleNorm = _normalizeChapterTitle(primaryLatest.title);
    final titleChanged = prevTitleNorm.isNotEmpty &&
        latestTitleNorm.isNotEmpty &&
        latestTitleNorm != prevTitleNorm;
    final countIncreased = entry.knownChapterCount > 0 &&
        chapters.length > entry.knownChapterCount;
    final prevDate = entry.effectiveLastUpdatedDate;
    final dateAdvanced = liveChapterDate != null &&
        prevDate != null &&
        liveChapterDate.compareTo(prevDate) > 0;

    final primaryCategory = primaryLatest.effectiveCategory;
    final sameCategory = chapters
        .where((c) => c.effectiveCategory == primaryCategory)
        .toList();

    final candidates = <Chapter>[];
    if (prevTitleNorm.isNotEmpty) {
      final prevInSame = sameCategory.lastIndexWhere(
        (c) => _normalizeChapterTitle(c.title) == prevTitleNorm,
      );
      if (prevInSame != -1 && prevInSame + 1 < sameCategory.length) {
        candidates.addAll(sameCategory.sublist(prevInSame + 1));
      } else if (prevInSame == -1) {
        final prevInAll = chapters.lastIndexWhere(
          (c) => _normalizeChapterTitle(c.title) == prevTitleNorm,
        );
        if (prevInAll != -1 && prevInAll + 1 < chapters.length) {
          candidates.addAll(
            chapters
                .sublist(prevInAll + 1)
                .where((c) => c.effectiveCategory == primaryCategory),
          );
        }
      }
    }

    if (candidates.isEmpty && countIncreased) {
      final delta = chapters.length - entry.knownChapterCount;
      if (sameCategory.length < chapters.length && sameCategory.isNotEmpty) {
        // Mixed groups ([話, 卷, 番外]): avoid grabbing an old trailing 番外/卷
        // when the new release is actually in the primary category.
        if (titleChanged || dateAdvanced) {
          final takeCount = delta.clamp(1, sameCategory.length);
          candidates.addAll(
            sameCategory.sublist(sameCategory.length - takeCount),
          );
        } else {
          // Only non-primary groups (e.g. a new volume/extra) grew.
          candidates.addAll(chapters.sublist(entry.knownChapterCount));
        }
      } else {
        candidates.addAll(chapters.sublist(entry.knownChapterCount));
      }
    }

    if (candidates.isEmpty && (titleChanged || dateAdvanced)) {
      candidates.add(primaryLatest);
    }

    final seenIds = <String>{};
    final result = <Chapter>[];
    for (final ch in candidates) {
      if (ch.id == entry.readLatestChapterId || ch.id == entry.lastChapterId) {
        continue;
      }
      if (ch.publishedAt != null &&
          !ChapterClassifier.isWithinDays(
            ch.publishedAt,
            days: ReadingProgress.staleNewBadgeDays,
          )) {
        continue;
      }
      if (seenIds.add(ch.id)) {
        result.add(ch);
      }
    }
    return result;
  }

  /// Syncs fresh metadata & update dates loaded on the Detail screen back to Hive
  /// for items already saved on the Bookshelf or in History.
  Future<void> syncDetailMetadata({
    required Manga manga,
    required List<Chapter> chapters,
  }) async {
    final existing = getProgress(manga);
    if (existing == null) return;

    final primaryLatest = ChapterClassifier.pickLatestPrimaryChapter(chapters);
    final chapterDate = ChapterClassifier.extractLatestDate(chapters);
    // Trust fresh authoritative dates from the live detail page / chapter list
    // so any previously polluted cached date (e.g. a refresh-day timestamp) is healed.
    final freshDate = ChapterClassifier.maxDate([
      manga.normalizedUpdatedDate,
      chapterDate,
    ]);
    final resolvedDate = freshDate ?? existing.effectiveLastUpdatedDate;
    final dateChanged = resolvedDate != existing.effectiveLastUpdatedDate;

    final isStaleDate = resolvedDate != null &&
        !ChapterClassifier.isWithinDays(
          resolvedDate,
          days: ReadingProgress.staleNewBadgeDays,
        );

    var nextNewIds = isStaleDate
        ? <String>[]
        : List<String>.from(existing.newChapterIds);
    var hasNew = isStaleDate ? false : existing.hasNewChapters;
    if (!isStaleDate && primaryLatest != null) {
      final newlyAdded = detectNewlyAddedChapters(
        entry: existing,
        chapters: chapters,
        primaryLatest: primaryLatest,
        isStaleDate: isStaleDate,
        liveChapterDate: freshDate,
      );
      var addedAnyFresh = false;
      for (final ch in newlyAdded) {
        if (!nextNewIds.contains(ch.id)) {
          nextNewIds.add(ch.id);
          addedAnyFresh = true;
        }
      }
      if (addedAnyFresh) {
        hasNew = true;
      }
    }

    await _storage.saveProgress(
      existing.copyWith(
        manga: resolvedDate != null
            ? manga.copyWith(lastUpdatedAt: resolvedDate)
            : manga,
        knownChapterCount:
            chapters.isNotEmpty ? chapters.length : existing.knownChapterCount,
        latestChapterTitle: primaryLatest?.title ?? existing.latestChapterTitle,
        latestChapterDate: resolvedDate,
        hasNewChapters: hasNew,
        newChapterIds: nextNewIds,
        clearReadLatest: hasNew,
        updatedAt: (hasNew || dateChanged) ? DateTime.now() : existing.updatedAt,
      ),
    );
    _reload();
    notifyListeners();
  }

  static ({int concurrency, Duration politeDelay}) _sourceRatePolicy(
    MangaSource source,
  ) {
    if (source is MockMangaSource || source.isMockSource) {
      return (concurrency: 4, politeDelay: Duration.zero);
    }
    switch (source.id) {
      case 'mangacopy':
      case 'copynovel':
        // Stay polite to avoid CopyManga's code 210 rate limit.
        return (concurrency: 1, politeDelay: const Duration(milliseconds: 300));
      case 'manhuagui':
      case 'bilinovel':
        return (concurrency: 1, politeDelay: const Duration(milliseconds: 280));
      default:
        return (concurrency: 2, politeDelay: const Duration(milliseconds: 100));
    }
  }

  Future<({bool updated, bool succeeded, BookshelfUpdateHit? hit})>
      _checkSingleFavorite(
    ReadingProgress entry, {
    required MangaSource source,
    required Duration itemTimeout,
    bool allowRetry = true,
  }) async {
    List<Chapter> chapters;
    try {
      chapters = await source
          .getChapterList(entry.manga.url)
          .timeout(itemTimeout);
    } catch (_) {
      if (!allowRetry || source is MockMangaSource || source.isMockSource) {
        return (updated: false, succeeded: false, hit: null);
      }
      // Single fast retry for transient network / proxy hiccups.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      try {
        final retryTimeout = itemTimeout > const Duration(seconds: 2)
            ? itemTimeout - const Duration(seconds: 2)
            : itemTimeout;
        chapters = await source
            .getChapterList(entry.manga.url)
            .timeout(retryTimeout);
      } catch (_) {
        return (updated: false, succeeded: false, hit: null);
      }
    }

    if (chapters.isEmpty) {
      return (updated: false, succeeded: false, hit: null);
    }

    final primaryLatest =
        ChapterClassifier.pickLatestPrimaryChapter(chapters) ?? chapters.last;
    var chapterDate = ChapterClassifier.extractLatestDate(chapters);
    final prevTitleNorm = _normalizeChapterTitle(entry.latestChapterTitle);
    final latestTitleNorm = _normalizeChapterTitle(primaryLatest.title);
    final titleChanged = prevTitleNorm.isNotEmpty &&
        latestTitleNorm.isNotEmpty &&
        latestTitleNorm != prevTitleNorm;
    final countIncreased =
        entry.knownChapterCount > 0 && chapters.length > entry.knownChapterCount;

    Manga refreshedManga = entry.manga;
    if (chapterDate == null &&
        (entry.effectiveLastUpdatedDate == null ||
            entry.knownChapterCount == 0 ||
            countIncreased ||
            titleChanged)) {
      // Backfill missing release date from detail page for sources that only
      // expose release dates on the detail page (e.g. Manhuagui / Guazi).
      try {
        final detailTimeout = itemTimeout < const Duration(seconds: 8)
            ? itemTimeout
            : const Duration(seconds: 8);
        final detail = await source
            .getMangaDetail(entry.manga.url)
            .timeout(detailTimeout);
        chapterDate = detail.normalizedUpdatedDate;
        if (detail.status.isNotEmpty && detail.status != entry.manga.status) {
          refreshedManga = refreshedManga.copyWith(status: detail.status);
        }
      } catch (_) {}
    }

    // Trust the live release date fetched from the source so any previously
    // polluted cached date is corrected on refresh; only fall back to the
    // cached date when the source returned no date.
    final knownDate = chapterDate ?? entry.effectiveLastUpdatedDate;
    final isStaleDate = knownDate != null &&
        !ChapterClassifier.isWithinDays(
          knownDate,
          days: ReadingProgress.staleNewBadgeDays,
        );

    final freshAddedChapters = detectNewlyAddedChapters(
      entry: entry,
      chapters: chapters,
      primaryLatest: primaryLatest,
      isStaleDate: isStaleDate,
      liveChapterDate: chapterDate,
    );

    final hasNew = freshAddedChapters.isNotEmpty;
    final nextNewIds = isStaleDate
        ? <String>[]
        : List<String>.from(entry.newChapterIds);
    if (hasNew) {
      for (final ch in freshAddedChapters) {
        if (!nextNewIds.contains(ch.id)) {
          nextNewIds.add(ch.id);
        }
      }
    }

    final todayStr = ChapterClassifier.normalizeDate(
      DateTime.now().toIso8601String(),
    );
    // Only fall back to today's date when a genuinely new chapter arrived from
    // a source that exposes no release date at all; never overwrite an actual
    // website release date with today's date.
    final resolvedDate = knownDate ?? (hasNew ? todayStr : null);
    final dateChanged = resolvedDate != entry.effectiveLastUpdatedDate;

    // Re-read the latest persisted state right before saving so we never clobber
    // reading progress if the user opened a chapter while refresh was running.
    final latestEntry = getProgress(entry.manga) ?? entry;
    if (!latestEntry.isFavorite) {
      return (updated: false, succeeded: true, hit: null);
    }

    await _storage.saveProgress(
      latestEntry.copyWith(
        manga: resolvedDate != null
            ? refreshedManga.copyWith(lastUpdatedAt: resolvedDate)
            : refreshedManga,
        knownChapterCount: chapters.length,
        latestChapterTitle: primaryLatest.title,
        latestChapterDate: resolvedDate,
        hasNewChapters: isStaleDate
            ? false
            : (latestEntry.hasNewChapters || hasNew),
        newChapterIds: nextNewIds,
        clearReadLatest: hasNew,
        updatedAt:
            (hasNew || dateChanged) ? DateTime.now() : latestEntry.updatedAt,
      ),
    );
    final hit = hasNew
        ? BookshelfUpdateHit(
            mangaId: latestEntry.manga.id,
            mangaTitle: latestEntry.manga.title,
            sourceId: latestEntry.manga.sourceId,
            contentMode: latestEntry.manga.contentMode,
            latestChapterTitle: primaryLatest.title,
            newChapterCount: freshAddedChapters.length,
          )
        : null;
    return (updated: hasNew, succeeded: true, hit: hit);
  }

  /// Pull-to-refresh & startup auto-refresh update checker for favorited items
  /// (optionally scoped to [contentMode] / [isNovelMode] or a set of [modes]).
  ///
  /// Groups items by source so independent websites refresh in parallel while
  /// keeping polite per-source rate limits, per-item timeouts, and live
  /// incremental UI progress updates.
  Future<int> checkForUpdates({
    bool? isNovelMode,
    AppContentMode? contentMode,
    List<AppContentMode>? modes,
    bool silent = false,
    bool skipCompleted = false,
    int? maxItems,
    Duration? maxWallTime,
    Duration? minInterval,
    Duration itemTimeout = const Duration(seconds: 12),
  }) async {
    if (_isCheckingUpdates) return 0;
    if (minInterval != null &&
        _lastRefreshAt != null &&
        DateTime.now().difference(_lastRefreshAt!) < minInterval) {
      return 0;
    }

    final resolvedMode = contentMode ??
        (isNovelMode == null
            ? null
            : (isNovelMode ? AppContentMode.novel : AppContentMode.manga));
    final modeFilter = modes != null && modes.isNotEmpty
        ? modes.toSet()
        : (resolvedMode != null ? {resolvedMode} : null);
    var targets = modeFilter == null
        ? List<ReadingProgress>.from(favorites)
        : favorites
            .where((e) => modeFilter.contains(e.manga.contentMode))
            .toList();

    if (skipCompleted && targets.isNotEmpty) {
      final ongoing =
          targets.where((e) => !e.manga.status.contains('完')).toList();
      // If the user has ongoing works, focus background checks exclusively on
      // them so large bookshelves (90+ works) finish well inside Android's
      // WorkManager execution window.
      if (ongoing.isNotEmpty) {
        targets = ongoing;
      }
    }

    // Prioritize ongoing & most recently read works first.
    targets.sort((a, b) {
      final aDone = a.manga.status.contains('完');
      final bDone = b.manga.status.contains('完');
      if (aDone != bDone) return aDone ? 1 : -1;
      final ra = a.lastReadAt ?? a.updatedAt;
      final rb = b.lastReadAt ?? b.updatedAt;
      return rb.compareTo(ra);
    });

    if (maxItems != null && maxItems > 0 && targets.length > maxItems) {
      targets = targets.take(maxItems).toList();
    }

    if (targets.isEmpty) {
      _lastRefreshCheckedCount = 0;
      _lastRefreshFailedCount = 0;
      _lastRefreshMessage = null;
      _lastUpdatedHits = const [];
      return 0;
    }

    _isCheckingUpdates = true;
    _isAutoRefreshing = silent;
    _checkProgressCount = 0;
    _checkTotalCount = targets.length;
    _lastRefreshCheckedCount = 0;
    _lastRefreshFailedCount = 0;
    _lastRefreshMessage = null;
    _lastUpdatedHits = const [];
    notifyListeners();

    int updatedCount = 0;
    int succeededCount = 0;
    int failedCount = 0;
    final foundHits = <BookshelfUpdateHit>[];
    final stopwatch = Stopwatch()..start();
    final allowRetry = itemTimeout > const Duration(seconds: 8);
    var lastProgressNotify = DateTime.fromMillisecondsSinceEpoch(0);

    bool isOverBudget() =>
        maxWallTime != null && stopwatch.elapsed >= maxWallTime;

    try {
      final activeSource = _sourceRegistry.activeSource;
      if (activeSource is MockMangaSource) {
        activeSource.simulateNewReleaseTick();
      }

      // Group targets by sourceId so different websites run concurrently.
      final grouped = <String, List<ReadingProgress>>{};
      for (final entry in targets) {
        grouped.putIfAbsent(entry.manga.sourceId, () => []).add(entry);
      }

      // Prioritize ongoing works first within each source so active series
      // show fresh badges in the first few seconds.
      for (final list in grouped.values) {
        list.sort((a, b) {
          final aDone = a.manga.status.contains('完');
          final bDone = b.manga.status.contains('完');
          if (aDone != bDone) return aDone ? 1 : -1;
          final ra = a.lastReadAt ?? a.updatedAt;
          final rb = b.lastReadAt ?? b.updatedAt;
          return rb.compareTo(ra);
        });
      }

      void publishProgress({bool force = false}) {
        final now = DateTime.now();
        if (!force &&
            now.difference(lastProgressNotify).inMilliseconds < 150) {
          return;
        }
        lastProgressNotify = now;
        _reload();
        notifyListeners();
      }

      Future<void> runSourceQueue(
        String sourceId,
        List<ReadingProgress> items,
      ) async {
        final source = _sourceRegistry.getById(sourceId) ?? activeSource;
        final policy = _sourceRatePolicy(source);
        var nextIdx = 0;

        Future<void> worker() async {
          while (true) {
            if (nextIdx >= items.length || isOverBudget()) break;
            final current = items[nextIdx++];
            final result = await _checkSingleFavorite(
              current,
              source: source,
              itemTimeout: itemTimeout,
              allowRetry: allowRetry,
            );
            _checkProgressCount++;
            if (result.succeeded) {
              succeededCount++;
            } else {
              failedCount++;
            }
            if (result.updated) {
              updatedCount++;
              if (result.hit != null) {
                foundHits.add(result.hit!);
              }
            }
            publishProgress(force: result.updated);

            if (nextIdx < items.length &&
                !isOverBudget() &&
                policy.politeDelay > Duration.zero) {
              await Future<void>.delayed(policy.politeDelay);
            }
          }
        }

        final workerCount = policy.concurrency.clamp(1, items.length);
        await Future.wait(
          List.generate(workerCount, (_) => worker()),
        );
      }

      // Run up to 5 independent source queues concurrently.
      final sourceEntries = grouped.entries.toList();
      var nextSourceIdx = 0;
      const maxParallelSources = 5;
      final parallelCount = sourceEntries.length.clamp(1, maxParallelSources);
      await Future.wait(
        List.generate(parallelCount, (_) async {
          while (true) {
            if (nextSourceIdx >= sourceEntries.length) break;
            final pair = sourceEntries[nextSourceIdx++];
            await runSourceQueue(pair.key, pair.value);
          }
        }),
      );

      _reload();
      _lastRefreshCheckedCount = _checkProgressCount;
      _lastRefreshFailedCount = failedCount;
      _lastUpdatedHits = List<BookshelfUpdateHit>.unmodifiable(foundHits);
      if (succeededCount > 0) {
        _lastRefreshAt = DateTime.now();
      }

      final singleMode = modeFilter != null && modeFilter.length == 1
          ? modeFilter.first
          : null;
      final noun = switch (singleMode) {
        AppContentMode.novel => '輕小說',
        AppContentMode.anime => '動畫',
        AppContentMode.darkManga => '暗黑漫',
        AppContentMode.manga => '漫畫',
        null => '作品',
      };
      final unit = singleMode == AppContentMode.anime ? '集數' : '章節';
      if (succeededCount == 0 && failedCount > 0) {
        _lastRefreshMessage = '無法連線至來源（$failedCount 部失敗），請檢查網路後重試';
      } else if (updatedCount > 0 && failedCount > 0) {
        _lastRefreshMessage =
            '發現 $updatedCount 部$noun有新$unit（$failedCount 部連線失敗）';
      } else if (updatedCount > 0) {
        _lastRefreshMessage = '發現 $updatedCount 部$noun有新$unit';
      } else if (failedCount > 0) {
        _lastRefreshMessage = '已是最新，暫無新$unit（$failedCount 部連線失敗）';
      } else {
        _lastRefreshMessage = '已是最新，暫無新$unit';
      }
    } finally {
      _isCheckingUpdates = false;
      _isAutoRefreshing = false;
      notifyListeners();
    }

    return updatedCount;
  }

  /// Checks updates across multiple content modes (e.g. Manga + Light Novel +
  /// Anime) in a single parallel pass and returns every newly updated work.
  Future<List<BookshelfUpdateHit>> checkForUpdatesAcrossModes({
    required List<AppContentMode> modes,
    bool silent = true,
    bool skipCompleted = false,
    int? maxItems,
    Duration? maxWallTime,
    Duration? minInterval,
    Duration itemTimeout = const Duration(seconds: 12),
  }) async {
    await checkForUpdates(
      modes: modes,
      silent: silent,
      skipCompleted: skipCompleted,
      maxItems: maxItems,
      maxWallTime: maxWallTime,
      minInterval: minInterval,
      itemTimeout: itemTimeout,
    );
    return lastUpdatedHits;
  }

  /// Applies a merged cloud-sync snapshot into local Hive storage, removing
  /// entries that were deleted on another device.
  Future<void> applySyncedEntries({
    required List<ReadingProgress> entries,
    required Map<String, DateTime> deletedAtByKey,
  }) async {
    final nextKeys = <String>{};
    for (final entry in entries) {
      final key = _keyOf(entry.manga);
      nextKeys.add(key);
      await _storage.saveProgress(entry);
    }
    for (final existing in List<ReadingProgress>.from(_allEntries)) {
      final key = _keyOf(existing.manga);
      if (!nextKeys.contains(key)) {
        await _storage.deleteProgress(key);
      }
    }
    _deletedAtByKey
      ..clear()
      ..addAll(deletedAtByKey);
    _reload();
    notifyListeners();
  }

  /// Exports all bookshelf & history entries as JSON for backup/migration.
  String exportBackupJson({required ReaderSettings settings}) {
    final payload = {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': settings.toBackupJson(),
      'entries': _allEntries.map((e) => e.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Imports entries from a backup JSON string and returns the parsed [ReaderSettings] if present.
  Future<({int importedEntries, ReaderSettings? settings})> importBackupJson(
    String rawJson,
  ) async {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final rawEntries = decoded['entries'] as List<dynamic>? ?? const [];
    var count = 0;
    for (final item in rawEntries) {
      if (item is! Map) continue;
      final entry = ReadingProgress.fromJson(Map<String, dynamic>.from(item));
      if (entry.manga.id.isNotEmpty) {
        await _storage.saveProgress(entry);
        count++;
      }
    }
    _reload();
    notifyListeners();

    ReaderSettings? restoredSettings;
    if (decoded['settings'] is Map) {
      restoredSettings = ReaderSettings.fromJson(
        Map<String, dynamic>.from(decoded['settings'] as Map),
      );
    }
    return (importedEntries: count, settings: restoredSettings);
  }
}
