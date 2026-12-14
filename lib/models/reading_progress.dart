import 'manga.dart';

/// Persisted bookshelf record + independent reading history & progress for a single manga.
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
    this.hasNewChapters = false,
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
  final bool hasNewChapters;

  /// Timestamp when this manga was added to the Bookshelf (used for addedAt sorting).
  final DateTime? addedAt;

  /// Non-null when this manga appears in the Reading History tab.
  /// Clearing [lastReadAt] removes the manga from History without removing it from Bookshelf.
  final DateTime? lastReadAt;

  final DateTime updatedAt;

  bool get isInHistory => lastChapterId != null && lastReadAt != null;

  String get progressSummary {
    if (lastChapterTitle == null) return '尚未閱讀';
    if (totalPages > 0) {
      return '$lastChapterTitle · 第 ${lastPageIndex + 1}/$totalPages 頁';
    }
    return '$lastChapterTitle · 第 ${lastPageIndex + 1} 頁';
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
    bool? hasNewChapters,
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
      hasNewChapters: hasNewChapters ?? this.hasNewChapters,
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
        'hasNewChapters': hasNewChapters,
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
      hasNewChapters: json['hasNewChapters'] as bool? ?? false,
      addedAt: addedAt,
      lastReadAt: lastReadAt,
      updatedAt: updated,
    );
  }
}
