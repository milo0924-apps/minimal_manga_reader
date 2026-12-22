import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/text/chinese_converter.dart';
import '../../models/manga.dart';
import '../../models/reader_settings.dart';
import '../../providers/search_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/desktop_content_frame.dart';
import '../widgets/manga_cover_image.dart';
import '../widgets/pill_chip.dart';
import '../widgets/scroll_to_top_fab.dart';
import 'manga_detail_screen.dart';
import 'web_browser_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    this.isActive = true,
    this.initialQuery,
    this.initialGenreKey,
  });

  final bool isActive;
  final String? initialQuery;
  final String? initialGenreKey;

  /// Pushes a standalone Search route pre-populated with [query] and optional
  /// [genreKey] (e.g. `'artist'` / `'group'`), using a scoped [SearchProvider]
  /// so the main Search tab remains untouched on Back navigation.
  static Future<void> openScopedSearch(
    BuildContext context, {
    required String query,
    String? genreKey,
    String? sourceId,
    AppContentMode? contentMode,
  }) async {
    final settings = context.read<SettingsProvider>();
    if (contentMode != null && settings.contentMode != contentMode) {
      await settings.setContentMode(contentMode);
    }
    if (sourceId != null && settings.activeSource.id != sourceId) {
      await settings.setActiveSource(sourceId);
    }
    if (!context.mounted) return;

    final scopedProvider = context.read<SearchProvider>().createScopedCopy();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChangeNotifierProvider<SearchProvider>.value(
          value: scopedProvider,
          child: SearchScreen(
            isActive: true,
            initialQuery: query,
            initialGenreKey: genreKey,
          ),
        ),
      ),
    );
    scopedProvider.dispose();
  }

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  final ScrollController _sourceBarController = ScrollController();
  final ScrollController _genreBarController = ScrollController();
  bool _hasTriggeredInitialSearch = false;
  bool _filtersCollapsed = false;
  double _lastScrollOffset = 0;
  AppContentMode? _lastObservedMode;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    if (widget.initialQuery != null && widget.initialQuery!.trim().isNotEmpty) {
      _controller.text = widget.initialQuery!.trim();
    }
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
      final initialQ = widget.initialQuery?.trim();
      final initialGenre = widget.initialGenreKey;
      if ((initialQ != null && initialQ.isNotEmpty) ||
          (initialGenre != null && initialGenre.isNotEmpty)) {
        if (initialGenre != null && initialGenre.isNotEmpty) {
          search.searchWithGenre(
            keyword: initialQ ?? '',
            genreKey: initialGenre,
          );
        } else {
          search.search(initialQ ?? '');
        }
        return;
      }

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
    _sourceBarController.dispose();
    _genreBarController.dispose();
    _searchFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _scrollHorizontalBar(ScrollController ctrl, double delta) {
    if (!ctrl.hasClients) return;
    final pos = ctrl.position;
    final target = (ctrl.offset + delta).clamp(0.0, pos.maxScrollExtent);
    ctrl.animateTo(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;
    final current = pos.pixels;
    final delta = current - _lastScrollOffset;

    if (current <= 24 && _filtersCollapsed) {
      setState(() => _filtersCollapsed = false);
    } else if (delta > 14 && current > 64 && !_filtersCollapsed) {
      setState(() => _filtersCollapsed = true);
    } else if (delta < -18 && _filtersCollapsed) {
      setState(() => _filtersCollapsed = false);
    }
    _lastScrollOffset = current;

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
    final search = context.read<SearchProvider>();
    final prevGenre = search.activeFilter.genreKey;
    await settings.setActiveSource(sourceId);
    if (!mounted) return;
    final newOptions = settings.activeSource.browseOptions.genreOptions;
    if (prevGenre.isNotEmpty && newOptions.any((g) => g.key == prevGenre)) {
      await search.searchWithGenre(
        keyword: _controller.text,
        genreKey: prevGenre,
      );
    } else {
      await search.search(_controller.text);
    }
  }

  Future<void> _reorderSources(int oldIndex, int newIndex) async {
    final settings = context.read<SettingsProvider>();
    final current = settings.sourcesForCurrentMode.map((s) => s.id).toList();
    if (oldIndex < 0 || oldIndex >= current.length) return;
    var target = newIndex;
    if (target > oldIndex) target -= 1;
    if (target < 0 || target >= current.length || target == oldIndex) return;
    final moved = current.removeAt(oldIndex);
    current.insert(target, moved);
    await settings.setSourceOrderForCurrentMode(current);
  }

  Future<void> _showSourceOrderSheet(BuildContext context) async {
    final settings = context.read<SettingsProvider>();
    var orderedSources = List.of(settings.sourcesForCurrentMode);

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '調整來源順序',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () async {
                        await settings.setSourceOrderForCurrentMode(const []);
                        if (!ctx.mounted) return;
                        setSheetState(() {
                          orderedSources =
                              List.of(settings.sourcesForCurrentMode);
                        });
                      },
                      child: const Text('重設預設'),
                    ),
                  ],
                ),
                Text(
                  '上下拖曳調整排序（也可直接在搜尋列長按來源標籤左右拖曳）',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ReorderableListView.builder(
                    shrinkWrap: true,
                    itemCount: orderedSources.length,
                    onReorder: (oldIndex, newIndex) async {
                      var target = newIndex;
                      if (target > oldIndex) target -= 1;
                      setSheetState(() {
                        final item = orderedSources.removeAt(oldIndex);
                        orderedSources.insert(target, item);
                      });
                      await settings.setSourceOrderForCurrentMode(
                        orderedSources.map((s) => s.id).toList(),
                      );
                    },
                    itemBuilder: (ctx, idx) {
                      final src = orderedSources[idx];
                      return ListTile(
                        key: ValueKey('sheet_src_${src.id}'),
                        dense: true,
                        leading: const Icon(Icons.drag_handle_rounded),
                        title: Text(src.name),
                        trailing: src.id == settings.activeSource.id
                            ? Icon(
                                Icons.check_circle_rounded,
                                size: 18,
                                color: Theme.of(ctx).colorScheme.primary,
                              )
                            : null,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _viewModeLabel(MangaViewMode mode) {
    switch (mode) {
      case MangaViewMode.compactGrid:
        return '小圖示';
      case MangaViewMode.mediumGrid:
        return '中圖示';
      case MangaViewMode.largeGrid:
        return '大圖示';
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
      case MangaViewMode.largeGrid:
        return Icons.crop_portrait_rounded;
      case MangaViewMode.detailedList:
        return Icons.view_list_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final search = context.watch<SearchProvider>();
    final settings = context.watch<SettingsProvider>();
    final contentMode = settings.contentMode;
    final isNovelMode = settings.isNovelMode;
    final isDarkMangaMode = settings.isDarkMangaMode;
    final sources = settings.sourcesForCurrentMode;
    final activeId = settings.activeSource.id;
    final viewMode = settings.settings.searchViewMode;
    final browseOptions = search.activeBrowseOptions;
    final activeFilter = search.activeFilter;
    final activeGenreOptions =
        browseOptions.genreOptionsForSort(activeFilter.sortKey);
    final isBrowsingCatalog = _controller.text.trim().isEmpty;
    final showFilters =
        (isBrowsingCatalog || browseOptions.showFiltersDuringSearch) &&
            browseOptions.hasFilters;

    final searchHint = switch (activeFilter.genreKey) {
      'artist' => '輸入畫師名稱搜尋...',
      'group' => '輸入社團名稱搜尋...',
      'uncensored' => '在「無修正 / uncensored」中搜尋...',
      _ => switch (contentMode) {
          AppContentMode.novel => '搜尋輕小說（繁簡共用）...',
          AppContentMode.anime => '搜尋動畫名稱（繁簡共用）...',
          AppContentMode.darkManga => '搜尋暗黑漫 / 畫師 / 社團 / 番號...',
          AppContentMode.manga => '搜尋漫畫（繁簡共用）...',
        },
    };
    final webUrl = settings.settings.webHomeUrlFor(contentMode);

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

    final isDesktop = MediaQuery.of(context).size.width >= 900;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: isDesktop ? 560 : double.infinity,
            ),
            child: TextField(
              controller: _controller,
              focusNode: _searchFocusNode,
              textInputAction: TextInputAction.search,
              onSubmitted: _submit,
              decoration: InputDecoration(
                hintText: searchHint,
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
                            icon: const Icon(
                              Icons.arrow_forward_rounded,
                              size: 20,
                            ),
                            onPressed: () => _submit(_controller.text),
                          ),
                        ],
                      )
                    : null,
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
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
            tooltip: switch (contentMode) {
              AppContentMode.novel => '輕小說網頁模式（WebView 閱讀）',
              AppContentMode.anime => '動畫網頁模式（WebView 觀看）',
              AppContentMode.darkManga => '暗黑漫網頁模式（WebView 閱讀）',
              AppContentMode.manga => '網頁模式（WebView 閱讀）',
            },
            icon: const Icon(Icons.language_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => WebBrowserScreen(
                    initialUrl: webUrl,
                    isNovelMode: isNovelMode,
                    contentMode: contentMode,
                    isAnimeMode: contentMode == AppContentMode.anime,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      floatingActionButton: ScrollToTopFab(
        controller: _scrollController,
        buttonKey: const ValueKey('search_scroll_to_top_fab'),
      ),
      body: DesktopContentFrame(
        maxWidth: 1320,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
          // 1. Draggable Source Switcher Bar (with left/right scroll buttons for Desktop/Web)
          SizedBox(
            height: 44,
            child: Row(
              children: [
                if (sources.length > 2)
                  IconButton(
                    key: const ValueKey('search_sources_scroll_left'),
                    tooltip: '向左捲動來源',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 36),
                    icon: const Icon(Icons.chevron_left_rounded, size: 22),
                    onPressed: () =>
                        _scrollHorizontalBar(_sourceBarController, -220),
                  ),
                Expanded(
                  child: ReorderableListView.builder(
                    scrollController: _sourceBarController,
                    padding: EdgeInsets.only(
                      left: sources.length > 2 ? 2 : 14,
                      right: 4,
                      top: 4,
                      bottom: 4,
                    ),
                    scrollDirection: Axis.horizontal,
                    buildDefaultDragHandles: false,
                    proxyDecorator: (child, index, animation) => Material(
                      color: Colors.transparent,
                      elevation: 4,
                      borderRadius: BorderRadius.circular(10),
                      child: child,
                    ),
                    itemCount: sources.length,
                    onReorder: _reorderSources,
                    itemBuilder: (context, index) {
                      final src = sources[index];
                      final selected = src.id == activeId;
                      return ReorderableDelayedDragStartListener(
                        key: ValueKey('search_src_${src.id}'),
                        index: index,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Center(
                            child: PillChip(
                              label: src.name,
                              selected: selected,
                              showCheckmark: true,
                              fontSize: 13,
                              horizontalPadding: 12,
                              verticalPadding: 6,
                              onTap: () => _switchSource(src.id),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (sources.length > 2)
                  IconButton(
                    key: const ValueKey('search_sources_scroll_right'),
                    tooltip: '向右捲動查看更多來源',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 36),
                    icon: const Icon(Icons.chevron_right_rounded, size: 22),
                    onPressed: () =>
                        _scrollHorizontalBar(_sourceBarController, 220),
                  ),
                if (sources.length > 1)
                  IconButton(
                    key: const ValueKey('search_reorder_sources_btn'),
                    tooltip: '調整來源順序（或長按標籤左右拖曳）',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.swap_horiz_rounded, size: 20),
                    onPressed: () => _showSourceOrderSheet(context),
                  ),
              ],
            ),
          ),

          // 2. Collapsible Source-Native Sort & Genre Filters (auto-collapses on downward scroll)
          if (showFilters)
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 200),
              crossFadeState: _filtersCollapsed
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              firstChild: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (browseOptions.sortOptions.isNotEmpty)
                    SizedBox(
                      height: 40,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        scrollDirection: Axis.horizontal,
                        itemCount: browseOptions.sortOptions.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 6),
                        itemBuilder: (context, idx) {
                          final opt = browseOptions.sortOptions[idx];
                          final selected = activeFilter.sortKey == opt.key;
                          return Center(
                            child: PillChip(
                              label: opt.label,
                              selected: selected,
                              fontSize: 12.5,
                              horizontalPadding: 11,
                              verticalPadding: 5,
                              onTap: () => search.setSortKey(opt.key),
                            ),
                          );
                        },
                      ),
                    ),
                  if (activeGenreOptions.isNotEmpty)
                    SizedBox(
                      height: 40,
                      child: Row(
                        children: [
                          if (kIsWeb && activeGenreOptions.length > 4)
                            IconButton(
                              tooltip: '向左捲動分類',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 34,
                              ),
                              icon: const Icon(
                                Icons.chevron_left_rounded,
                                size: 20,
                              ),
                              onPressed: () => _scrollHorizontalBar(
                                _genreBarController,
                                -200,
                              ),
                            ),
                          Expanded(
                            child: ListView.separated(
                              controller: _genreBarController,
                              padding: EdgeInsets.symmetric(
                                horizontal: (kIsWeb &&
                                        activeGenreOptions.length > 4)
                                    ? 4
                                    : 14,
                                vertical: 4,
                              ),
                              scrollDirection: Axis.horizontal,
                              itemCount: activeGenreOptions.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 6),
                              itemBuilder: (context, idx) {
                                final opt = activeGenreOptions[idx];
                                final selected =
                                    activeFilter.genreKey == opt.key;
                                final IconData? leadingIcon = switch (opt.key) {
                                  'artist' => Icons.brush_rounded,
                                  'group' => Icons.groups_rounded,
                                  'uncensored' => Icons.visibility_rounded,
                                  _ => null,
                                };
                                return Center(
                                  child: PillChip(
                                    label: opt.label,
                                    selected: selected,
                                    leadingIcon: leadingIcon,
                                    fontSize: 12.5,
                                    horizontalPadding: 11,
                                    verticalPadding: 5,
                                    onTap: () {
                                      search.setGenreKey(opt.key);
                                      if ((opt.key == 'artist' ||
                                              opt.key == 'group') &&
                                          _controller.text.trim().isEmpty) {
                                        _searchFocusNode.requestFocus();
                                      }
                                    },
                                  ),
                                );
                              },
                            ),
                          ),
                          if (kIsWeb && activeGenreOptions.length > 4)
                            IconButton(
                              tooltip: '向右捲動分類',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 34,
                              ),
                              icon: const Icon(
                                Icons.chevron_right_rounded,
                                size: 20,
                              ),
                              onPressed: () => _scrollHorizontalBar(
                                _genreBarController,
                                200,
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (isDarkMangaMode &&
                      (activeFilter.genreKey == 'artist' ||
                          activeFilter.genreKey == 'group') &&
                      isBrowsingCatalog)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 2, 14, 2),
                      child: Text(
                        activeFilter.genreKey == 'artist'
                            ? '已切換為「畫師」搜尋，請於上方輸入畫師名稱'
                            : '已切換為「社團」搜尋，請於上方輸入社團名稱',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                ],
              ),
              secondChild: InkWell(
                key: const ValueKey('search_filters_expand_bar'),
                onTap: () => setState(() => _filtersCollapsed = false),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 14,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '分類已收合（點擊展開排序與分類）',
                          style: TextStyle(
                            fontSize: 11.5,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // 3. Search History Chips (also collapses when scrolling down)
          if (search.history.isNotEmpty && !_filtersCollapsed)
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
                                child: PillChip(
                                  label: q,
                                  selected: false,
                                  fontSize: 12,
                                  horizontalPadding: 10,
                                  verticalPadding: 4,
                                  onTap: () => _submit(q),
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
      final emptyMsg = switch (settings.contentMode) {
        AppContentMode.novel => '找不到符合的輕小說',
        AppContentMode.anime => '找不到符合的動畫',
        AppContentMode.darkManga => '找不到符合的暗黑漫作品',
        AppContentMode.manga => '找不到符合的漫畫',
      };
      return Center(
        child: Text(emptyMsg),
      );
    }

    if (viewMode == MangaViewMode.detailedList) {
      return DesktopContentFrame(
        maxWidth: 960,
        child: ListView.separated(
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
        ),
      );
    }

    final isCompact = viewMode == MangaViewMode.compactGrid;
    final isLargeGrid = viewMode == MangaViewMode.largeGrid;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final isLargeScreen = w >= 600;
        final crossAxisCount = switch (viewMode) {
          MangaViewMode.compactGrid => w >= 1100
              ? 8
              : (w >= 860 ? 7 : (isLargeScreen ? 6 : 4)),
          MangaViewMode.mediumGrid => w >= 1100
              ? 6
              : (w >= 860 ? 5 : (isLargeScreen ? 4 : 3)),
          MangaViewMode.largeGrid => w >= 1000
              ? 4
              : (isLargeScreen ? 3 : 2),
          MangaViewMode.detailedList => 1,
        };

        return CustomScrollView(
          controller: _scrollController,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  mainAxisSpacing: isCompact ? 10 : (isLargeGrid ? 16 : 14),
                  crossAxisSpacing: isCompact ? 8 : (isLargeGrid ? 14 : 12),
                  childAspectRatio:
                      isCompact ? 0.58 : (isLargeGrid ? 0.60 : 0.56),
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
                      large: isLargeGrid,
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
      },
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

bool _hasKnownAuthor(String author) {
  final trimmed = author.trim();
  if (trimmed.isEmpty) return false;
  const placeholders = {
    '未知作者',
    '未知畫師',
    '未知画师',
    '未知',
    'unknown',
    'n/a',
    '-',
  };
  return !placeholders.contains(trimmed.toLowerCase());
}

class _SearchGridCard extends StatelessWidget {
  const _SearchGridCard({
    required this.manga,
    required this.headers,
    required this.compact,
    this.large = false,
  });

  final Manga manga;
  final Map<String, String> headers;
  final bool compact;
  final bool large;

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
                        ChineseConverter.convert(
                          manga.latestChapterTitle ??
                              '更新 ${manga.shortUpdatedDate}',
                          preferTraditional: context
                              .watch<SettingsProvider>()
                              .settings
                              .preferTraditionalChinese,
                        ),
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
            ChineseConverter.convert(
              manga.title,
              preferTraditional: context
                  .watch<SettingsProvider>()
                  .settings
                  .preferTraditionalChinese,
            ),
            maxLines: (large || manga.isNovel) ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: compact ? 11.5 : (large ? 14 : 13),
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
              ChineseConverter.convert(
                () {
                  final hasAuthor = _hasKnownAuthor(manga.author);
                  final lead = hasAuthor ? manga.author : manga.status;
                  if (manga.shortUpdatedDate != null) {
                    return lead.isNotEmpty
                        ? '$lead · ${manga.shortUpdatedDate}'
                        : '更新 ${manga.shortUpdatedDate}';
                  }
                  return lead;
                }(),
                preferTraditional: context
                    .watch<SettingsProvider>()
                    .settings
                    .preferTraditionalChinese,
              ),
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
                          ChineseConverter.convert(
                            manga.title,
                            preferTraditional: context
                                .watch<SettingsProvider>()
                                .settings
                                .preferTraditionalChinese,
                          ),
                          maxLines: manga.isNovel ? 2 : 1,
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
                    ChineseConverter.convert(
                      () {
                        final parts = <String>[
                          if (_hasKnownAuthor(manga.author)) manga.author,
                          if (manga.status.isNotEmpty) manga.status,
                          if (manga.normalizedUpdatedDate != null)
                            '更新 ${manga.normalizedUpdatedDate}',
                        ];
                        return parts.join(' · ');
                      }(),
                      preferTraditional: context
                          .watch<SettingsProvider>()
                          .settings
                          .preferTraditionalChinese,
                    ),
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
                      ChineseConverter.convert(
                        '最新：${manga.latestChapterTitle}',
                        preferTraditional: context
                            .watch<SettingsProvider>()
                            .settings
                            .preferTraditionalChinese,
                      ),
                      maxLines: manga.isNovel ? 2 : 1,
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
