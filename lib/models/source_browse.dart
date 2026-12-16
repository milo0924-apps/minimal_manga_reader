class SourceFilterOption {
  const SourceFilterOption({
    required this.key,
    required this.label,
  });

  final String key;
  final String label;
}

class SourceBrowseOptions {
  const SourceBrowseOptions({
    this.sortOptions = const [],
    this.genreOptions = const [],
    this.genreOptionsBySortKey = const {},
    this.initialSortKey,
    this.initialGenreKey,
    this.showFiltersDuringSearch = false,
  });

  final List<SourceFilterOption> sortOptions;
  final List<SourceFilterOption> genreOptions;

  /// Optional sort-specific genre chips (e.g. GiriGiri shows Monday..Sunday
  /// weekday tabs only when the `season` ("本季新番") sort option is selected).
  final Map<String, List<SourceFilterOption>> genreOptionsBySortKey;

  final String? initialSortKey;
  final String? initialGenreKey;
  final bool showFiltersDuringSearch;

  bool get hasFilters =>
      sortOptions.isNotEmpty ||
      genreOptions.isNotEmpty ||
      genreOptionsBySortKey.isNotEmpty;

  List<SourceFilterOption> genreOptionsForSort(String sortKey) =>
      genreOptionsBySortKey[sortKey] ?? genreOptions;

  String get defaultSortKey =>
      initialSortKey ?? (sortOptions.isNotEmpty ? sortOptions.first.key : '');

  String get defaultGenreKey =>
      initialGenreKey ?? (genreOptions.isNotEmpty ? genreOptions.first.key : '');
}

class SourceBrowseFilter {
  const SourceBrowseFilter({
    this.sortKey = '',
    this.genreKey = '',
  });

  final String sortKey;
  final String genreKey;

  SourceBrowseFilter copyWith({
    String? sortKey,
    String? genreKey,
  }) {
    return SourceBrowseFilter(
      sortKey: sortKey ?? this.sortKey,
      genreKey: genreKey ?? this.genreKey,
    );
  }
}
