class MangaPage {
  const MangaPage({
    required this.index,
    required this.imageUrl,
    this.headers = const {},
    this.localFilePath,
  });

  final int index;
  final String imageUrl;
  final Map<String, String> headers;

  /// When non-null, the Reader loads this page directly from local offline storage.
  final String? localFilePath;

  bool get isLocalFile => localFilePath != null && localFilePath!.isNotEmpty;
}
