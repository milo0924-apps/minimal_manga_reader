/// A single logical section (sub-chapter text block or inline illustration)
/// inside a light novel chapter/volume.
class NovelSection {
  const NovelSection({
    required this.title,
    this.text = '',
    this.imageUrl,
  });

  final String title;
  final String text;
  final String? imageUrl;

  bool get isImage => imageUrl != null && imageUrl!.trim().isNotEmpty;
}

/// Decoded reading payload for a light novel volume or chapter.
class NovelChapterContent {
  const NovelChapterContent({
    required this.title,
    required this.sections,
    this.imageHeaders = const {},
  });

  final String title;
  final List<NovelSection> sections;
  final Map<String, String> imageHeaders;

  bool get isEmpty => sections.isEmpty;
}
