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
    this.initialSortKey,
    this.initialGenreKey,
    this.showFiltersDuringSearch = false,
  });

  final List<SourceFilterOption> sortOptions;
  final List<SourceFilterOption> genreOptions;
  final String? initialSortKey;
  final String? initialGenreKey;
  final bool showFiltersDuringSearch;

  bool get hasFilters => sortOptions.isNotEmpty || genreOptions.isNotEmpty;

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
