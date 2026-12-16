import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/chapters/chapter_classifier.dart';
import '../models/chapter.dart';
import '../models/manga.dart';
import '../models/reader_settings.dart';
import '../models/reading_progress.dart';
import '../services/local_storage_service.dart';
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
  String? _lastRefreshMessage;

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
  String? get lastRefreshMessage => _lastRefreshMessage;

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
    if (!isStaleDate &&
        existing.knownChapterCount > 0 &&
        chapters.length > existing.knownChapterCount) {
      final newlyAdded = chapters.sublist(existing.knownChapterCount).where(
        (c) =>
            c.publishedAt == null ||
            ChapterClassifier.isWithinDays(
              c.publishedAt,
              days: ReadingProgress.staleNewBadgeDays,
            ),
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

  /// Pull-to-refresh update checker for favorited items (optionally scoped to [contentMode] / [isNovelMode]).
  Future<int> checkForUpdates({
    bool? isNovelMode,
    AppContentMode? contentMode,
  }) async {
    if (_isCheckingUpdates) return 0;
    _isCheckingUpdates = true;
    _lastRefreshMessage = null;
    notifyListeners();

    int updatedCount = 0;
    try {
      final activeSource = _sourceRegistry.activeSource;
      if (activeSource is MockMangaSource) {
        activeSource.simulateNewReleaseTick();
      }

      final resolvedMode = contentMode ??
          (isNovelMode == null
              ? null
              : (isNovelMode ? AppContentMode.novel : AppContentMode.manga));
      final targets = resolvedMode == null
          ? favorites
          : favoritesForMode(contentMode: resolvedMode);

      for (final entry in targets) {
        final source =
            _sourceRegistry.getById(entry.manga.sourceId) ?? activeSource;
        try {
          final chapters = await source.getChapterList(entry.manga.url);
          if (chapters.isNotEmpty) {
            final primaryLatest =
                ChapterClassifier.pickLatestPrimaryChapter(chapters);
            var chapterDate = ChapterClassifier.extractLatestDate(chapters);
            final countIncreased = entry.knownChapterCount > 0 &&
                chapters.length > entry.knownChapterCount;
            if (chapterDate == null &&
                (entry.effectiveLastUpdatedDate == null || countIncreased)) {
              // Backfill missing update date from detail page for sources that only
              // expose release dates on the detail page.
              try {
                final detail = await source.getMangaDetail(entry.manga.url);
                chapterDate = detail.normalizedUpdatedDate;
              } catch (_) {}
            }

            // Trust the live release date fetched from the source so any
            // previously polluted cached date is corrected on refresh; only
            // fall back to the cached date when the source returned no date.
            final knownDate = chapterDate ?? entry.effectiveLastUpdatedDate;
            final isStaleDate = knownDate != null &&
                !ChapterClassifier.isWithinDays(
                  knownDate,
                  days: ReadingProgress.staleNewBadgeDays,
                );

            final freshAddedChapters = (!isStaleDate && countIncreased)
                ? chapters.sublist(entry.knownChapterCount).where(
                    (ch) =>
                        ch.publishedAt == null ||
                        ChapterClassifier.isWithinDays(
                          ch.publishedAt,
                          days: ReadingProgress.staleNewBadgeDays,
                        ),
                  ).toList()
                : const <Chapter>[];

            final hasNew = freshAddedChapters.isNotEmpty;
            if (hasNew) {
              updatedCount++;
            }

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
            // Only fall back to today's date when a genuinely new chapter
            // arrived from a source that exposes no release date at all;
            // never overwrite an actual website release date with today's date.
            final resolvedDate = knownDate ?? (hasNew ? todayStr : null);
            final dateChanged = resolvedDate != entry.effectiveLastUpdatedDate;

            await _storage.saveProgress(
              entry.copyWith(
                manga: resolvedDate != null
                    ? entry.manga.copyWith(lastUpdatedAt: resolvedDate)
                    : entry.manga,
                knownChapterCount: chapters.length,
                latestChapterTitle: primaryLatest?.title ?? chapters.last.title,
                latestChapterDate: resolvedDate,
                hasNewChapters: isStaleDate
                    ? false
                    : (entry.hasNewChapters || hasNew),
                newChapterIds: nextNewIds,
                clearReadLatest: hasNew,
                updatedAt:
                    (hasNew || dateChanged) ? DateTime.now() : entry.updatedAt,
              ),
            );
          }
        } catch (_) {
          // Ignore single-item network failure so other favorites still refresh.
        }
        // Polite delay between requests to avoid server-side rate limiting.
        if (source is! MockMangaSource) {
          await Future<void>.delayed(const Duration(milliseconds: 450));
        }
      }

      _reload();
      final noun = switch (resolvedMode) {
        AppContentMode.novel => '輕小說',
        AppContentMode.anime => '動畫',
        AppContentMode.darkManga => '暗黑漫',
        _ => '漫畫',
      };
      final unit = resolvedMode == AppContentMode.anime ? '集數' : '章節';
      _lastRefreshMessage = updatedCount > 0
          ? '發現 $updatedCount 部$noun有新$unit'
          : '已是最新，暫無新$unit';
    } finally {
      _isCheckingUpdates = false;
      notifyListeners();
    }

    return updatedCount;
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
