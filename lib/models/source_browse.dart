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
  });

  final List<SourceFilterOption> sortOptions;
  final List<SourceFilterOption> genreOptions;

  bool get hasFilters => sortOptions.isNotEmpty || genreOptions.isNotEmpty;

  String get defaultSortKey =>
      sortOptions.isNotEmpty ? sortOptions.first.key : '';

  String get defaultGenreKey =>
      genreOptions.isNotEmpty ? genreOptions.first.key : '';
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
