import '../core/chapters/chapter_classifier.dart';

enum ChapterCategory {
  /// 連載主線（話 / 回 / 章）
  serial,

  /// 單行本 / 卷
  volume,

  /// 番外 / 外傳 / 特別篇 / 特典
  extra,
}

class Chapter {
  const Chapter({
    required this.id,
    required this.title,
    required this.url,
    required this.index,
    this.publishedAt,
    this.group,
    this.category,
  });

  final String id;
  final String title;
  final String url;
  final int index;
  final String? publishedAt;

  /// Optional raw source group label (e.g. `默認`, `单行本`, `番外`, `全彩版`).
  final String? group;

  /// Optional explicit category; when null, automatically inferred via [ChapterClassifier].
  final ChapterCategory? category;

  ChapterCategory get effectiveCategory =>
      category ?? ChapterClassifier.classify(title: title, group: group);

  String? get normalizedPublishedDate =>
      ChapterClassifier.normalizeDate(publishedAt);

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'url': url,
        'index': index,
        'publishedAt': publishedAt,
        'group': group,
        'category': category?.name,
      };

  factory Chapter.fromJson(Map<String, dynamic> json) {
    final rawCat = json['category'] as String?;
    ChapterCategory? parsedCat;
    if (rawCat != null) {
      for (final c in ChapterCategory.values) {
        if (c.name == rawCat) {
          parsedCat = c;
          break;
        }
      }
    }
    return Chapter(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      url: json['url'] as String? ?? '',
      index: (json['index'] as num?)?.toInt() ?? 0,
      publishedAt: json['publishedAt'] as String?,
      group: json['group'] as String?,
      category: parsedCat,
    );
  }
}
