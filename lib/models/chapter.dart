class Chapter {
  const Chapter({
    required this.id,
    required this.title,
    required this.url,
    required this.index,
    this.publishedAt,
  });

  final String id;
  final String title;
  final String url;
  final int index;
  final String? publishedAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'url': url,
        'index': index,
        'publishedAt': publishedAt,
      };

  factory Chapter.fromJson(Map<String, dynamic> json) {
    return Chapter(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? '',
      url: json['url'] as String? ?? '',
      index: (json['index'] as num?)?.toInt() ?? 0,
      publishedAt: json['publishedAt'] as String?,
    );
  }
}
