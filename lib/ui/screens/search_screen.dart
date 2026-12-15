import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../models/manga.dart';
import '../../models/reader_settings.dart';
import '../../providers/search_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/manga_cover_image.dart';
import 'manga_detail_screen.dart';
import 'web_browser_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    this.isActive = true,
  });

  final bool isActive;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _hasTriggeredInitialSearch = false;
  AppContentMode? _lastObservedMode;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mode = context.read<SettingsProvider>().contentMode;
    if (_lastObservedMode != null && _lastObservedMode != mode) {
      _lastObservedMode = mode;
      _controller.clear();
      if (widget.isActive) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            context.read<SearchProvider>().search('');
          }
        });
      } else {
        _hasTriggeredInitialSearch = false;
      }
      return;
    }
    _lastObservedMode = mode;
    _maybeTriggerInitialSearch();
  }

  @override
  void didUpdateWidget(covariant SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      final mode = context.read<SettingsProvider>().contentMode;
      if (_lastObservedMode != mode) {
        _lastObservedMode = mode;
        _controller.clear();
        _hasTriggeredInitialSearch = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            context.read<SearchProvider>().search('');
          }
        });
      } else {
        _maybeTriggerInitialSearch();
      }
    }
  }

  void _maybeTriggerInitialSearch() {
    if (!widget.isActive || _hasTriggeredInitialSearch) return;
    _hasTriggeredInitialSearch = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final search = context.read<SearchProvider>();
      final activeId = context.read<SettingsProvider>().activeSource.id;
      final needsReload = search.results.isEmpty ||
          search.results.first.sourceId != activeId;
      if (needsReload && !search.isLoading) {
        search.search('');
      }
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 240) {
      context.read<SearchProvider>().loadMore();
    }
  }

  void _submit(String query) {
    _controller.text = query;
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: _controller.text.length),
    );
    context.read<SearchProvider>().search(query);
    FocusScope.of(context).unfocus();
  }

  Future<void> _switchSource(String sourceId) async {
    final settings = context.read<SettingsProvider>();
    if (settings.activeSource.id == sourceId) return;
    await settings.setActiveSource(sourceId);
    if (!mounted) return;
    await context.read<SearchProvider>().search(_controller.text);
  }

  static String _viewModeLabel(MangaViewMode mode) {
    switch (mode) {
      case MangaViewMode.compactGrid:
        return '小圖示';
      case MangaViewMode.mediumGrid:
        return '中圖示';
      case MangaViewMode.detailedList:
        return '詳細資料';
    }
  }

  static IconData _viewModeIcon(MangaViewMode mode) {
    switch (mode) {
      case MangaViewMode.compactGrid:
        return Icons.apps_rounded;
      case MangaViewMode.mediumGrid:
        return Icons.grid_view_rounded;
      case MangaViewMode.detailedList:
        return Icons.view_list_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final search = context.watch<SearchProvider>();
    final settings = context.watch<SettingsProvider>();
    final isNovelMode = settings.isNovelMode;
    final sources = settings.sourcesForCurrentMode;
    final activeId = settings.activeSource.id;
    final viewMode = settings.settings.searchViewMode;
    final browseOptions = search.activeBrowseOptions;
    final activeFilter = search.activeFilter;
    final isBrowsingCatalog = _controller.text.trim().isEmpty;

    if (_lastObservedMode != null && _lastObservedMode != settings.contentMode) {
      _lastObservedMode = settings.contentMode;
      _controller.clear();
      if (widget.isActive) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            context.read<SearchProvider>().search('');
          }
        });
      } else {
        _hasTriggeredInitialSearch = false;
      }
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: TextField(
          controller: _controller,
          textInputAction: TextInputAction.search,
          onSubmitted: _submit,
          decoration: InputDecoration(
            hintText: isNovelMode
                ? '搜尋輕小說（繁簡共用）...'
                : '搜尋漫畫（繁簡共用）...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _controller.text.isNotEmpty
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '清除',
                        icon: const Icon(Icons.clear_rounded, size: 18),
                        onPressed: () {
                          _controller.clear();
                          setState(() {});
                          context.read<SearchProvider>().search('');
                        },
                      ),
                      IconButton(
                        tooltip: '開始搜尋',
                        icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                        onPressed: () => _submit(_controller.text),
                      ),
                    ],
                  )
                : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        actions: [
          PopupMenuButton<MangaViewMode>(
            tooltip: '檢視方式',
            icon: Icon(_viewModeIcon(viewMode)),
            onSelected: settings.setSearchViewMode,
            itemBuilder: (context) => MangaViewMode.values
                .map(
                  (mode) => CheckedPopupMenuItem<MangaViewMode>(
                    value: mode,
                    checked: viewMode == mode,
                    child: Text(_viewModeLabel(mode)),
                  ),
                )
                .toList(),
          ),
          IconButton(
            tooltip: isNovelMode ? '輕小說網頁模式（WebView 閱讀）' : '網頁模式（WebView 閱讀）',
            icon: const Icon(Icons.language_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => WebBrowserScreen(
                    initialUrl: isNovelMode
                        ? AppConstants.defaultNovelWebBrowserUrl
                        : AppConstants.defaultWebBrowserUrl,
                    isNovelMode: isNovelMode,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Source Switcher Bar
          SizedBox(
            height: 42,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              scrollDirection: Axis.horizontal,
              itemCount: sources.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final src = sources[index];
                final selected = src.id == activeId;
                return ChoiceChip(
                  label: Text(src.name),
                  selected: selected,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => _switchSource(src.id),
                );
              },
            ),
          ),

          // 2. Source-Native Sort & Genre Filters (when browsing catalog)
          if (isBrowsingCatalog && browseOptions.hasFilters) ...[
            if (browseOptions.sortOptions.isNotEmpty)
              SizedBox(
                height: 38,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  scrollDirection: Axis.horizontal,
                  itemCount: browseOptions.sortOptions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (context, idx) {
                    final opt = browseOptions.sortOptions[idx];
                    final selected = activeFilter.sortKey == opt.key;
                    return FilterChip(
                      label: Text(
                        opt.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: selected,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => search.setSortKey(opt.key),
                    );
                  },
                ),
              ),
            if (browseOptions.genreOptions.isNotEmpty)
              SizedBox(
                height: 38,
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  scrollDirection: Axis.horizontal,
                  itemCount: browseOptions.genreOptions.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (context, idx) {
                    final opt = browseOptions.genreOptions[idx];
                    final selected = activeFilter.genreKey == opt.key;
                    return ChoiceChip(
                      label: Text(
                        opt.label,
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: selected,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => search.setGenreKey(opt.key),
                    );
                  },
                ),
              ),
          ],

          // 3. Search History Chips
          if (search.history.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: search.history
                            .map(
                              (q) => Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ActionChip(
                                  label: Text(
                                    q,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () => _submit(q),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '清除搜尋紀錄',
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    onPressed: () => search.clearHistory(),
                  ),
                ],
              ),
            ),

          Expanded(
            child: _buildBody(context, search, settings, viewMode),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    SearchProvider search,
    SettingsProvider settings,
    MangaViewMode viewMode,
  ) {
    if (search.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (search.errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, size: 44),
              const SizedBox(height: 10),
              Text(search.errorMessage!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () => search.search(search.lastQuery),
                child: const Text('重試'),
              ),
            ],
          ),
        ),
      );
    }
    if (search.results.isEmpty) {
      return Center(
        child: Text(
          settings.isNovelMode ? '找不到符合的輕小說' : '找不到符合的漫畫',
        ),
      );
    }

    if (viewMode == MangaViewMode.detailedList) {
      return ListView.separated(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
        itemCount: search.results.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          if (index == search.results.length) {
            return _buildPaginationFooter(context, search);
          }
          final manga = search.results[index];
          final headers =
              settings.sourceRegistry.resolve(manga.sourceId).imageHeaders;
          return _SearchResultTile(
            manga: manga,
            headers: headers,
          );
        },
      );
    }

    final screenWidth = MediaQuery.of(context).size.width;
    final isLargeScreen = screenWidth >= 600;
    final isCompact = viewMode == MangaViewMode.compactGrid;
    final crossAxisCount = isCompact
        ? (isLargeScreen ? 6 : 4)
        : (isLargeScreen ? 4 : 3);

    return CustomScrollView(
      controller: _scrollController,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              mainAxisSpacing: isCompact ? 10 : 14,
              crossAxisSpacing: isCompact ? 8 : 12,
              childAspectRatio: isCompact ? 0.58 : 0.56,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final manga = search.results[index];
                final headers = settings.sourceRegistry
                    .resolve(manga.sourceId)
                    .imageHeaders;
                return _SearchGridCard(
                  manga: manga,
                  headers: headers,
                  compact: isCompact,
                );
              },
              childCount: search.results.length,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _buildPaginationFooter(context, search),
        ),
      ],
    );
  }

  Widget _buildPaginationFooter(BuildContext context, SearchProvider search) {
    final colorScheme = Theme.of(context).colorScheme;

    if (search.isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 10),
            Text('載入更多結果中...', style: TextStyle(fontSize: 13)),
          ],
        ),
      );
    }

    if (search.loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton.icon(
              onPressed: search.loadMore,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('載入失敗，點擊重試'),
            ),
            Text(
              search.loadMoreError!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    if (!search.hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            '— 沒有更多結果了 —',
            style: TextStyle(
              fontSize: 12,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Center(
        child: TextButton(
          onPressed: search.loadMore,
          child: const Text('載入更多'),
        ),
      ),
    );
  }
}

class _SearchGridCard extends StatelessWidget {
  const _SearchGridCard({
    required this.manga,
    required this.headers,
    required this.compact,
  });

  final Manga manga;
  final Map<String, String> headers;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MangaDetailScreen(manga: manga),
          ),
        );
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                MangaCoverImage(
                  imageUrl: manga.coverUrl,
                  headers: headers,
                ),
                if (manga.isUpdatedWithinDays(7))
                  Positioned(
                    top: 5,
                    right: 5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade700,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: const Text(
                        '新',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                if (manga.latestChapterTitle != null ||
                    manga.shortUpdatedDate != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 3,
                      ),
                      decoration: const BoxDecoration(
                        borderRadius: BorderRadius.vertical(
                          bottom: Radius.circular(10),
                        ),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Colors.black87],
                        ),
                      ),
                      child: Text(
                        manga.latestChapterTitle ??
                            '更新 ${manga.shortUpdatedDate}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: compact ? 9 : 10,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Text(
            manga.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: compact ? 11.5 : 13,
            ),
          ),
          if (compact && manga.shortUpdatedDate != null) ...[
            const SizedBox(height: 1),
            Text(
              '更新 ${manga.shortUpdatedDate}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ] else if (!compact) ...[
            const SizedBox(height: 2),
            Text(
              manga.shortUpdatedDate != null
                  ? '${manga.author} · ${manga.shortUpdatedDate}'
                  : manga.author,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SearchResultTile extends StatelessWidget {
  const _SearchResultTile({
    required this.manga,
    required this.headers,
  });

  final Manga manga;
  final Map<String, String> headers;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MangaDetailScreen(manga: manga),
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 78,
              height: 108,
              child: MangaCoverImage(
                imageUrl: manga.coverUrl,
                headers: headers,
                borderRadius: 8,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          manga.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (manga.isUpdatedWithinDays(7))
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.orange.shade700,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            '新',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    manga.normalizedUpdatedDate != null
                        ? '${manga.author} · ${manga.status} · 更新 ${manga.normalizedUpdatedDate}'
                        : '${manga.author} · ${manga.status}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (manga.latestChapterTitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '最新：${manga.latestChapterTitle}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.primary,
                      ),
                    ),
                  ],
                  if (manga.tags.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: manga.tags.take(3).map((tag) {
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            tag,
                            style: const TextStyle(fontSize: 11),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
