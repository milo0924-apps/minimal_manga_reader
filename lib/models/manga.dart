import '../core/chapters/chapter_classifier.dart';
import 'reader_settings.dart';

class Manga {
  const Manga({
    required this.id,
    required this.sourceId,
    required this.title,
    required this.url,
    required this.coverUrl,
    this.author = '未知作者',
    this.description = '',
    this.status = '連載中',
    this.tags = const [],
    this.latestChapterTitle,
    this.lastUpdatedAt,
    this.isNovel = false,
    AppContentMode? contentMode,
  }) : _explicitContentMode = contentMode;

  final String id;
  final String sourceId;
  final String title;
  final String url;
  final String coverUrl;
  final String author;
  final String description;
  final String status;
  final List<String> tags;
  final String? latestChapterTitle;

  /// Normalized last update date (e.g. `2026-12-15`) reported by the source.
  final String? lastUpdatedAt;

  final bool isNovel;
  final AppContentMode? _explicitContentMode;

  AppContentMode get contentMode =>
      _explicitContentMode ??
      (isNovel ? AppContentMode.novel : AppContentMode.manga);

  bool get isManga => contentMode == AppContentMode.manga;
  bool get isAnime => contentMode == AppContentMode.anime;
  bool get isDarkManga => contentMode == AppContentMode.darkManga;

  String? get normalizedUpdatedDate =>
      ChapterClassifier.normalizeDate(lastUpdatedAt);

  String? get shortUpdatedDate =>
      ChapterClassifier.formatShortDate(lastUpdatedAt);

  bool isUpdatedWithinDays([int days = 7]) =>
      ChapterClassifier.isWithinDays(lastUpdatedAt, days: days);

  Manga copyWith({
    String? id,
    String? sourceId,
    String? title,
    String? url,
    String? coverUrl,
    String? author,
    String? description,
    String? status,
    List<String>? tags,
    String? latestChapterTitle,
    String? lastUpdatedAt,
    bool? isNovel,
    AppContentMode? contentMode,
  }) {
    final nextMode = contentMode ??
        (isNovel != null
            ? (isNovel ? AppContentMode.novel : AppContentMode.manga)
            : this.contentMode);
    return Manga(
      id: id ?? this.id,
      sourceId: sourceId ?? this.sourceId,
      title: title ?? this.title,
      url: url ?? this.url,
      coverUrl: coverUrl ?? this.coverUrl,
      author: author ?? this.author,
      description: description ?? this.description,
      status: status ?? this.status,
      tags: tags ?? this.tags,
      latestChapterTitle: latestChapterTitle ?? this.latestChapterTitle,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
      isNovel: nextMode == AppContentMode.novel,
      contentMode: nextMode,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sourceId': sourceId,
        'title': title,
        'url': url,
        'coverUrl': coverUrl,
        'author': author,
        'description': description,
        'status': status,
        'tags': tags,
        'latestChapterTitle': latestChapterTitle,
        'lastUpdatedAt': lastUpdatedAt,
        'isNovel': contentMode == AppContentMode.novel,
        'contentMode': contentMode.name,
      };

  factory Manga.fromJson(Map<String, dynamic> json) {
    final legacyNovel = json['isNovel'] as bool? ?? false;
    final rawMode = json['contentMode'] as String?;
    AppContentMode parsedMode;
    if (rawMode != null) {
      parsedMode = AppContentMode.values.firstWhere(
        (m) => m.name == rawMode,
        orElse: () => legacyNovel ? AppContentMode.novel : AppContentMode.manga,
      );
    } else {
      parsedMode = legacyNovel ? AppContentMode.novel : AppContentMode.manga;
    }

    return Manga(
      id: json['id'] as String? ?? '',
      sourceId: json['sourceId'] as String? ?? 'mock',
      title: json['title'] as String? ?? '',
      url: json['url'] as String? ?? '',
      coverUrl: json['coverUrl'] as String? ?? '',
      author: json['author'] as String? ?? '未知作者',
      description: json['description'] as String? ?? '',
      status: json['status'] as String? ?? '連載中',
      tags: (json['tags'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      latestChapterTitle: json['latestChapterTitle'] as String?,
      lastUpdatedAt: json['lastUpdatedAt'] as String?,
      isNovel: parsedMode == AppContentMode.novel,
      contentMode: parsedMode,
    );
  }
}
