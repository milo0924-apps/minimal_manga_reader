import '../core/chapters/chapter_classifier.dart';
import 'manga.dart';

/// Persisted bookshelf record + independent reading history & progress for a single manga/novel.
class ReadingProgress {
  const ReadingProgress({
    required this.manga,
    required this.isFavorite,
    this.lastChapterId,
    this.lastChapterTitle,
    this.lastChapterUrl,
    this.lastPageIndex = 0,
    this.totalPages = 0,
    this.knownChapterCount = 0,
    this.latestChapterTitle,
    this.latestChapterDate,
    this.hasNewChapters = false,
    this.newChapterIds = const [],
    this.readLatestChapterId,
    this.readLatestUpdatedDate,
    this.addedAt,
    this.lastReadAt,
    required this.updatedAt,
  });

  final Manga manga;
  final bool isFavorite;
  final String? lastChapterId;
  final String? lastChapterTitle;
  final String? lastChapterUrl;
  final int lastPageIndex;
  final int totalPages;
  final int knownChapterCount;
  final String? latestChapterTitle;

  /// Latest known release date (`YYYY-MM-DD`) of this work.
  final String? latestChapterDate;

  /// True when pull-to-refresh detected unseen new chapters.
  final bool hasNewChapters;

  /// Exact chapter IDs newly discovered during update checks so the Detail screen
  /// highlights those specific chapter(s) with a `NEW` badge until read.
  final List<String> newChapterIds;

  /// Latest chapter ID already opened/read by the user so the "新" indicator
  /// turns off once the newest update has been read.
  final String? readLatestChapterId;

  /// Effective normalized update date (`YYYY-MM-DD`) when [readLatestChapterId]
  /// was read, so newer future releases still surface fresh notifications.
  final String? readLatestUpdatedDate;

  /// Timestamp when this work was added to the Bookshelf (used for addedAt sorting).
  final DateTime? addedAt;

  /// Non-null when this work appears in the Reading History tab.
  /// Clearing [lastReadAt] removes the item from History without removing it from Bookshelf.
  final DateTime? lastReadAt;

  final DateTime updatedAt;

  /// Number of days within which a release date displays the orange 「新」 badge.
  static const int recentUpdateDays = 7;

  /// If a work's known latest release date is older than this many days, any
  /// leftover `hasNewChapters` / `newChapterIds` flags are treated as stale
  /// (e.g. caused by historical volume/extra group backfill) and suppressed.
  static const int staleNewBadgeDays = 30;

  bool get isInHistory => lastChapterId != null && lastReadAt != null;

  /// Best available normalized `YYYY-MM-DD` update date.
  String? get effectiveLastUpdatedDate =>
      ChapterClassifier.normalizeDate(latestChapterDate) ??
      manga.normalizedUpdatedDate;

  String? get shortLastUpdatedDate =>
      ChapterClassifier.formatShortDate(effectiveLastUpdatedDate);

  /// True when the work has a known release date older than [staleNewBadgeDays].
  bool isUpdateDateStale({DateTime? now}) {
    final date = effectiveLastUpdatedDate;
    if (date == null) return false;
    return !ChapterClassifier.isWithinDays(
      date,
      days: staleNewBadgeDays,
      now: now,
    );
  }

  bool get hasStaleUpdateDate => isUpdateDateStale();

  /// True only when unseen new chapters exist AND the work's known release date
  /// is not stale (older than [staleNewBadgeDays]).
  bool get hasActiveNewChapters => hasNewChapters && !hasStaleUpdateDate;

  /// Active new chapter IDs, automatically empty when the work's release date is stale.
  List<String> get activeNewChapterIds =>
      hasStaleUpdateDate ? const [] : newChapterIds;

  /// True once the user has opened/read the latest updated chapter and no
  /// newer update date or unread chapters have arrived since.
  bool get hasReadLatest {
    if (hasNewChapters || newChapterIds.isNotEmpty) return false;
    if (readLatestChapterId == null || readLatestChapterId!.isEmpty) {
      return false;
    }
    final currentDate = effectiveLastUpdatedDate;
    final readDate = readLatestUpdatedDate;
    if (currentDate != null &&
        readDate != null &&
        currentDate.compareTo(readDate) > 0) {
      return false;
    }
    return true;
  }

  /// True when updated within the last [recentUpdateDays] days, not stale, and not yet read.
  bool get isRecentlyUpdated {
    if (hasStaleUpdateDate || hasReadLatest) return false;
    return ChapterClassifier.isWithinDays(
      effectiveLastUpdatedDate,
      days: recentUpdateDays,
    );
  }

  /// Returns a cleaned copy with stale `hasNewChapters` / `newChapterIds` cleared
  /// when the known release date is older than [staleNewBadgeDays].
  ReadingProgress sanitizeStaleNewFlags({DateTime? now}) {
    if (!isUpdateDateStale(now: now)) return this;
    if (!hasNewChapters && newChapterIds.isEmpty) return this;
    return copyWith(hasNewChapters: false, newChapterIds: const []);
  }

  String get progressSummary {
    if (lastChapterTitle == null) return '尚未閱讀';
    final unit = manga.isNovel ? '節' : '頁';
    if (totalPages > 0) {
      return '$lastChapterTitle · 第 ${lastPageIndex + 1}/$totalPages $unit';
    }
    return '$lastChapterTitle · 第 ${lastPageIndex + 1} $unit';
  }

  ReadingProgress copyWith({
    Manga? manga,
    bool? isFavorite,
    String? lastChapterId,
    String? lastChapterTitle,
    String? lastChapterUrl,
    int? lastPageIndex,
    int? totalPages,
    int? knownChapterCount,
    String? latestChapterTitle,
    String? latestChapterDate,
    bool? hasNewChapters,
    List<String>? newChapterIds,
    String? readLatestChapterId,
    String? readLatestUpdatedDate,
    bool clearReadLatest = false,
    DateTime? addedAt,
    DateTime? lastReadAt,
    bool clearLastReadAt = false,
    DateTime? updatedAt,
  }) {
    return ReadingProgress(
      manga: manga ?? this.manga,
      isFavorite: isFavorite ?? this.isFavorite,
      lastChapterId: lastChapterId ?? this.lastChapterId,
      lastChapterTitle: lastChapterTitle ?? this.lastChapterTitle,
      lastChapterUrl: lastChapterUrl ?? this.lastChapterUrl,
      lastPageIndex: lastPageIndex ?? this.lastPageIndex,
      totalPages: totalPages ?? this.totalPages,
      knownChapterCount: knownChapterCount ?? this.knownChapterCount,
      latestChapterTitle: latestChapterTitle ?? this.latestChapterTitle,
      latestChapterDate: latestChapterDate ?? this.latestChapterDate,
      hasNewChapters: hasNewChapters ?? this.hasNewChapters,
      newChapterIds: newChapterIds ?? this.newChapterIds,
      readLatestChapterId:
          clearReadLatest ? null : (readLatestChapterId ?? this.readLatestChapterId),
      readLatestUpdatedDate: clearReadLatest
          ? null
          : (readLatestUpdatedDate ?? this.readLatestUpdatedDate),
      addedAt: addedAt ?? this.addedAt,
      lastReadAt: clearLastReadAt ? null : (lastReadAt ?? this.lastReadAt),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'manga': manga.toJson(),
        'isFavorite': isFavorite,
        'lastChapterId': lastChapterId,
        'lastChapterTitle': lastChapterTitle,
        'lastChapterUrl': lastChapterUrl,
        'lastPageIndex': lastPageIndex,
        'totalPages': totalPages,
        'knownChapterCount': knownChapterCount,
        'latestChapterTitle': latestChapterTitle,
        'latestChapterDate': latestChapterDate,
        'hasNewChapters': hasNewChapters,
        'newChapterIds': newChapterIds,
        'readLatestChapterId': readLatestChapterId,
        'readLatestUpdatedDate': readLatestUpdatedDate,
        'addedAt': addedAt?.toIso8601String(),
        'lastReadAt': lastReadAt?.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory ReadingProgress.fromJson(Map<String, dynamic> json) {
    final updated = DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
        DateTime.now();
    final lastChapterId = json['lastChapterId'] as String?;
    final isFav = json['isFavorite'] as bool? ?? false;

    DateTime? addedAt;
    if (json['addedAt'] is String) {
      addedAt = DateTime.tryParse(json['addedAt'] as String);
    } else if (isFav) {
      addedAt = updated;
    }

    DateTime? lastReadAt;
    if (json.containsKey('lastReadAt')) {
      final raw = json['lastReadAt'] as String?;
      lastReadAt = raw != null ? DateTime.tryParse(raw) : null;
    } else if (lastChapterId != null) {
      // Backwards compatibility for legacy records without explicit lastReadAt.
      lastReadAt = updated;
    }

    final rawNewIds = json['newChapterIds'];
    final newIds = rawNewIds is List
        ? rawNewIds.map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : const <String>[];

    return ReadingProgress(
      manga: Manga.fromJson(
        Map<String, dynamic>.from(json['manga'] as Map? ?? const {}),
      ),
      isFavorite: isFav,
      lastChapterId: lastChapterId,
      lastChapterTitle: json['lastChapterTitle'] as String?,
      lastChapterUrl: json['lastChapterUrl'] as String?,
      lastPageIndex: (json['lastPageIndex'] as num?)?.toInt() ?? 0,
      totalPages: (json['totalPages'] as num?)?.toInt() ?? 0,
      knownChapterCount: (json['knownChapterCount'] as num?)?.toInt() ?? 0,
      latestChapterTitle: json['latestChapterTitle'] as String?,
      latestChapterDate: json['latestChapterDate'] as String?,
      hasNewChapters: json['hasNewChapters'] as bool? ?? false,
      newChapterIds: newIds,
      readLatestChapterId: json['readLatestChapterId'] as String?,
      readLatestUpdatedDate: json['readLatestUpdatedDate'] as String?,
      addedAt: addedAt,
      lastReadAt: lastReadAt,
      updatedAt: updated,
    );
  }
}
