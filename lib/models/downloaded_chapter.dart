class DownloadedChapter {
  const DownloadedChapter({
    required this.sourceId,
    required this.mangaId,
    required this.mangaTitle,
    required this.chapterId,
    required this.chapterTitle,
    required this.localPaths,
    required this.totalBytes,
    required this.downloadedAt,
  });

  final String sourceId;
  final String mangaId;
  final String mangaTitle;
  final String chapterId;
  final String chapterTitle;
  final List<String> localPaths;
  final int totalBytes;
  final DateTime downloadedAt;

  String get key => chapterKey(sourceId, mangaId, chapterId);

  static String chapterKey(String sourceId, String mangaId, String chapterId) =>
      '$sourceId::$mangaId::$chapterId';

  Map<String, dynamic> toJson() => {
        'sourceId': sourceId,
        'mangaId': mangaId,
        'mangaTitle': mangaTitle,
        'chapterId': chapterId,
        'chapterTitle': chapterTitle,
        'localPaths': localPaths,
        'totalBytes': totalBytes,
        'downloadedAt': downloadedAt.toIso8601String(),
      };

  factory DownloadedChapter.fromJson(Map<String, dynamic> json) {
    return DownloadedChapter(
      sourceId: json['sourceId'] as String? ?? '',
      mangaId: json['mangaId'] as String? ?? '',
      mangaTitle: json['mangaTitle'] as String? ?? '',
      chapterId: json['chapterId'] as String? ?? '',
      chapterTitle: json['chapterTitle'] as String? ?? '',
      localPaths: (json['localPaths'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      totalBytes: (json['totalBytes'] as num?)?.toInt() ?? 0,
      downloadedAt: DateTime.tryParse(json['downloadedAt'] as String? ?? '') ??
          DateTime.now(),
    );
  }
}
