import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/text/chinese_converter.dart';
import '../../models/reader_settings.dart';
import '../../models/reading_progress.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/background_update_settings_card.dart';
import '../widgets/desktop_content_frame.dart';
import '../widgets/manga_cover_image.dart';
import '../widgets/pill_chip.dart';
import '../widgets/scroll_to_top_fab.dart';
import 'manga_detail_screen.dart';
import 'web_browser_screen.dart';

class BookshelfScreen extends StatefulWidget {
  const BookshelfScreen({super.key});

  @override
  State<BookshelfScreen> createState() => _BookshelfScreenState();
}

class _BookshelfScreenState extends State<BookshelfScreen> {
  final ScrollController _scrollController = ScrollController();
  String? _sourceFilter;
  bool _onlyUpdated = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _openBackgroundUpdateSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return const SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '書架自動檢測與更新通知',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 10),
                BackgroundUpdateSettingsCard(compact: true),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleRefresh(BuildContext context) async {
    final provider = context.read<BookshelfProvider>();
    final contentMode = context.read<SettingsProvider>().contentMode;
    await provider.checkForUpdates(contentMode: contentMode);
    if (!context.mounted) return;
    final message = provider.lastRefreshMessage;
    if (message != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 2),
        ),
      );
    }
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

  static String _sortLabel(BookshelfSortOrder order) {
    switch (order) {
      case BookshelfSortOrder.recentlyRead:
        return '最近閱讀';
      case BookshelfSortOrder.latestUpdate:
        return '最新更新';
      case BookshelfSortOrder.addedAt:
        return '加入書架時間';
      case BookshelfSortOrder.titleAsc:
        return '書名排序';
    }
  }

  @override
  Widget build(BuildContext context) {
    final bookshelf = context.watch<BookshelfProvider>();
    final settingsProvider = context.watch<SettingsProvider>();
    final settings = settingsProvider.settings;
    final contentMode = settingsProvider.contentMode;
    final isNovelMode = settingsProvider.isNovelMode;
    final registry = settingsProvider.sourceRegistry;
    final allFavorites = bookshelf.favoritesForMode(contentMode: contentMode);
    final filteredFavorites = bookshelf.sortedFavorites(
      sortOrder: settings.bookshelfSortOrder,
      sourceFilter: _sourceFilter,
      onlyUpdated: _onlyUpdated,
      contentMode: contentMode,
    );

    final sourceCounts = <String, int>{};
    for (final entry in allFavorites) {
      sourceCounts[entry.manga.sourceId] =
          (sourceCounts[entry.manga.sourceId] ?? 0) + 1;
    }

    final modeSourceIds =
        settingsProvider.sourcesForCurrentMode.map((s) => s.id).toList();
    final List<String> chipSourceIds;
    if (contentMode == AppContentMode.novel ||
        contentMode == AppContentMode.anime ||
        contentMode == AppContentMode.darkManga) {
      // Always display every source in Light Novel, Anime & Dark Manga bookshelves
      // (plus any extra favorited sourceId) so source classification is always 1 tap away.
      chipSourceIds = [
        ...modeSourceIds,
        for (final sid in sourceCounts.keys)
          if (!modeSourceIds.contains(sid)) sid,
      ];
    } else {
      // In Manga mode, show sources that currently have favorites in user's preferred order.
      chipSourceIds = [
        for (final sid in modeSourceIds)
          if ((sourceCounts[sid] ?? 0) > 0) sid,
        for (final sid in sourceCounts.keys)
          if (!modeSourceIds.contains(sid)) sid,
      ];
    }
    final showSourceFilterBar = contentMode == AppContentMode.novel ||
        contentMode == AppContentMode.anime ||
        contentMode == AppContentMode.darkManga ||
        allFavorites.isNotEmpty;
    final updatedCount = allFavorites
        .where((e) => e.hasActiveNewChapters || e.isRecentlyUpdated)
        .length;

    final appBarTitle = switch (contentMode) {
      AppContentMode.novel => '輕小說書架',
      AppContentMode.anime => '動畫書架',
      AppContentMode.darkManga => '暗黑漫書架',
      AppContentMode.manga => '我的書架',
    };
    final webUrl = settings.webHomeUrlFor(contentMode);

    Future<void> selectMode(AppContentMode mode) async {
      if (contentMode == mode) return;
      if (mode == AppContentMode.darkManga &&
          !settings.acceptedDarkMangaWarning) {
        final accepted = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            icon: Icon(
              Icons.warning_amber_rounded,
              size: 36,
              color: Theme.of(ctx).colorScheme.error,
            ),
            title: const Text('成人內容提醒（18+）'),
            content: const Text(
              '此為 18 禁（成人限定）頁面，包含僅限成年人閱讀之內容。\n\n'
              '如您未滿 18 歲或沒有興趣，請直接返回；若點擊「已滿 18 歲，接受並進入」，之後將不再跳出此通知。',
            ),
            actions: [
              TextButton(
                key: const ValueKey('dark_manga_warning_cancel'),
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('直接返回'),
              ),
              FilledButton(
                key: const ValueKey('dark_manga_warning_accept'),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('已滿 18 歲，接受並進入'),
              ),
            ],
          ),
        );
        if (accepted != true || !mounted) return;
        await settingsProvider.setAcceptedDarkMangaWarning(true);
      }
      if (!mounted) return;
      setState(() {
        _sourceFilter = null;
        _onlyUpdated = false;
      });
      await settingsProvider.setContentMode(mode);
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 14,
        title: Text(
          appBarTitle,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          PopupMenuButton<MangaViewMode>(
            tooltip: '檢視方式',
            icon: Icon(_viewModeIcon(settings.bookshelfViewMode)),
            onSelected: settingsProvider.setBookshelfViewMode,
            itemBuilder: (context) => MangaViewMode.values
                .map(
                  (mode) => CheckedPopupMenuItem<MangaViewMode>(
                    value: mode,
                    checked: settings.bookshelfViewMode == mode,
                    child: Text(_viewModeLabel(mode)),
                  ),
                )
                .toList(),
          ),
          PopupMenuButton<BookshelfSortOrder>(
            tooltip: '排序方式',
            icon: const Icon(Icons.sort_rounded),
            onSelected: settingsProvider.setBookshelfSortOrder,
            itemBuilder: (context) => BookshelfSortOrder.values
                .map(
                  (order) => CheckedPopupMenuItem<BookshelfSortOrder>(
                    value: order,
                    checked: settings.bookshelfSortOrder == order,
                    child: Text(_sortLabel(order)),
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
            icon: const Icon(Icons.language_rounded),
          ),
          IconButton(
            key: const ValueKey('bookshelf_bg_notify_button'),
            tooltip: settings.backgroundUpdateCheckEnabled
                ? '背景更新通知已開啟（每 ${settings.backgroundUpdateIntervalHours} 小時）'
                : '設定定期背景檢查與更新通知',
            onPressed: () => _openBackgroundUpdateSheet(context),
            icon: Icon(
              settings.backgroundUpdateCheckEnabled
                  ? Icons.notifications_active_rounded
                  : Icons.notifications_none_rounded,
              color: settings.backgroundUpdateCheckEnabled
                  ? Theme.of(context).colorScheme.primary
                  : null,
            ),
          ),
          IconButton(
            tooltip: '檢查更新',
            onPressed: bookshelf.isCheckingUpdates
                ? null
                : () => _handleRefresh(context),
            icon: bookshelf.isCheckingUpdates
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: ScrollToTopFab(
        controller: _scrollController,
        buttonKey: const ValueKey('bookshelf_scroll_to_top_fab'),
      ),
      body: DesktopContentFrame(
        maxWidth: 1320,
        child: Column(
          children: [
            // 1-Tap 4-Mode Switcher (漫畫 / 輕小說 / 動畫區 / 暗黑漫)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.of(context).size.width >= 900
                        ? 580
                        : double.infinity,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _ModeSwitchPill(
                          key: const ValueKey('bookshelf_mode_manga'),
                          icon: Icons.menu_book_rounded,
                          label: '漫畫',
                          selected: contentMode == AppContentMode.manga,
                          onTap: () => selectMode(AppContentMode.manga),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _ModeSwitchPill(
                          key: const ValueKey('bookshelf_mode_novel'),
                          icon: Icons.auto_stories_rounded,
                          label: '輕小說',
                          selected: contentMode == AppContentMode.novel,
                          onTap: () => selectMode(AppContentMode.novel),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _ModeSwitchPill(
                          key: const ValueKey('bookshelf_mode_anime'),
                          icon: Icons.live_tv_rounded,
                          label: '動畫區',
                          selected: contentMode == AppContentMode.anime,
                          onTap: () => selectMode(AppContentMode.anime),
                        ),
                      ),
                      if (!settings.hideDarkManga) ...[
                        const SizedBox(width: 6),
                        Expanded(
                          child: _ModeSwitchPill(
                            key: const ValueKey('bookshelf_mode_darkManga'),
                            icon: Icons.dark_mode_rounded,
                            label: '暗黑漫',
                            selected: contentMode == AppContentMode.darkManga,
                            onTap: () => selectMode(AppContentMode.darkManga),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          if (showSourceFilterBar)
            SizedBox(
              key: const ValueKey('bookshelf_source_filter_bar'),
              height: 42,
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                scrollDirection: Axis.horizontal,
                children: [
                  Center(
                    child: PillChip(
                      label: '全部 (${allFavorites.length})',
                      selected: _sourceFilter == null && !_onlyUpdated,
                      showCheckmark: true,
                      onTap: () => setState(() {
                        _sourceFilter = null;
                        _onlyUpdated = false;
                      }),
                    ),
                  ),
                  if (updatedCount > 0) ...[
                    const SizedBox(width: 8),
                    Center(
                      child: PillChip(
                        label: '有更新 ($updatedCount)',
                        selected: _onlyUpdated,
                        showCheckmark: true,
                        onTap: () => setState(() {
                          _onlyUpdated = !_onlyUpdated;
                          if (_onlyUpdated) _sourceFilter = null;
                        }),
                      ),
                    ),
                  ],
                  for (final sid in chipSourceIds) ...[
                    const SizedBox(width: 8),
                    Center(
                      child: PillChip(
                        key: ValueKey('bookshelf_source_chip_$sid'),
                        label: (sourceCounts[sid] ?? 0) > 0
                            ? '${registry.shortLabelFor(sid)} (${sourceCounts[sid]})'
                            : registry.shortLabelFor(sid),
                        selected: _sourceFilter == sid && !_onlyUpdated,
                        showCheckmark: true,
                        onTap: () => setState(() {
                          final sel = !(_sourceFilter == sid && !_onlyUpdated);
                          _sourceFilter = sel ? sid : null;
                          _onlyUpdated = false;
                        }),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (bookshelf.isCheckingUpdates && bookshelf.checkTotalCount > 0)
            Padding(
              key: const ValueKey('bookshelf_refresh_progress_bar'),
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${bookshelf.isAutoRefreshing ? '自動更新書架中' : '正在檢查最新更新'} '
                          '(${bookshelf.checkProgressCount}/${bookshelf.checkTotalCount})...',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      minHeight: 3,
                      value: (bookshelf.checkProgressCount /
                              bookshelf.checkTotalCount)
                          .clamp(0.0, 1.0),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () => _handleRefresh(context),
              child: _buildBookshelfContent(
                context: context,
                favorites: filteredFavorites,
                isTotalEmpty: allFavorites.isEmpty,
                viewMode: settings.bookshelfViewMode,
                settingsProvider: settingsProvider,
              ),
            ),
          ),
        ],
        ),
      ),
    );
  }

  Widget _buildBookshelfContent({
    required BuildContext context,
    required List<ReadingProgress> favorites,
    required bool isTotalEmpty,
    required MangaViewMode viewMode,
    required SettingsProvider settingsProvider,
  }) {
    if (favorites.isEmpty) {
      final mode = settingsProvider.contentMode;
      final noun = switch (mode) {
        AppContentMode.novel => '輕小說',
        AppContentMode.anime => '動畫',
        AppContentMode.darkManga => '暗黑漫',
        AppContentMode.manga => '漫畫',
      };
      final emptyTitle = switch (mode) {
        AppContentMode.novel => '輕小說書架目前是空的',
        AppContentMode.anime => '動畫書架目前是空的',
        AppContentMode.darkManga => '暗黑漫書架目前是空的',
        AppContentMode.manga => '書架目前是空的',
      };
      final emptyIcon = switch (mode) {
        AppContentMode.novel => Icons.auto_stories_outlined,
        AppContentMode.anime => Icons.live_tv_outlined,
        AppContentMode.darkManga => Icons.dark_mode_outlined,
        AppContentMode.manga => Icons.menu_book_outlined,
      };
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 130),
          Icon(
            emptyIcon,
            size: 56,
            color: Colors.grey,
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              isTotalEmpty ? emptyTitle : '此篩選條件下尚無$noun',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              isTotalEmpty ? '前往「搜尋」分頁找尋$noun並加入收藏' : '切換上方篩選標籤以檢視其他收藏',
              style: const TextStyle(color: Colors.grey),
            ),
          ),
        ],
      );
    }

    final registry = settingsProvider.sourceRegistry;

    if (viewMode == MangaViewMode.detailedList) {
      return DesktopContentFrame(
        maxWidth: 960,
        child: ListView.separated(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: favorites.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final entry = favorites[index];
            final source = registry.resolve(entry.manga.sourceId);
            return _BookshelfDetailTile(
              entry: entry,
              headers: source.imageHeaders,
              sourceBadge: registry.shortLabelFor(entry.manga.sourceId),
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

        return GridView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
          physics: const AlwaysScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: isCompact ? 10 : (isLargeGrid ? 16 : 14),
            crossAxisSpacing: isCompact ? 8 : (isLargeGrid ? 14 : 12),
            childAspectRatio: isCompact ? 0.58 : (isLargeGrid ? 0.60 : 0.56),
          ),
          itemCount: favorites.length,
          itemBuilder: (context, index) {
            final entry = favorites[index];
            final source = registry.resolve(entry.manga.sourceId);
            return _BookshelfGridCard(
              entry: entry,
              headers: source.imageHeaders,
              sourceBadge: registry.shortLabelFor(entry.manga.sourceId),
              compact: isCompact,
              large: isLargeGrid,
            );
          },
        );
      },
    );
  }
}

class _BookshelfGridCard extends StatelessWidget {
  const _BookshelfGridCard({
    required this.entry,
    required this.headers,
    required this.sourceBadge,
    required this.compact,
    this.large = false,
  });

  final ReadingProgress entry;
  final Map<String, String> headers;
  final String sourceBadge;
  final bool compact;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        context.read<BookshelfProvider>().clearNewBadge(entry.manga);
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MangaDetailScreen(manga: entry.manga),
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
                  imageUrl: entry.manga.coverUrl,
                  headers: headers,
                ),
                Positioned(
                  top: 5,
                  left: 5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      sourceBadge,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: compact ? 8 : 9,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (entry.hasActiveNewChapters)
                  Positioned(
                    top: 5,
                    right: 5,
                    child: Container(
                      key: const ValueKey('bookshelf_new_badge'),
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 6 : 8,
                        vertical: compact ? 2.5 : 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.error,
                        borderRadius: BorderRadius.circular(6),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black38,
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Text(
                        'NEW',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: compact ? 10.5 : 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  )
                else if (entry.isRecentlyUpdated)
                  Positioned(
                    top: 5,
                    right: 5,
                    child: Container(
                      key: const ValueKey('bookshelf_recent_badge'),
                      padding: EdgeInsets.symmetric(
                        horizontal: compact ? 7 : 9,
                        vertical: compact ? 2.5 : 3.5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.deepOrange.shade600,
                        borderRadius: BorderRadius.circular(6),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black38,
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                      child: Text(
                        '新',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: compact ? 11.5 : 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                if (entry.lastChapterTitle != null)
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
                        entry.progressSummary,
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
              entry.manga.title,
              preferTraditional: context
                  .watch<SettingsProvider>()
                  .settings
                  .preferTraditionalChinese,
            ),
            maxLines: (large || entry.manga.isNovel) ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: compact ? 11.5 : (large ? 14 : 13),
            ),
          ),
          if (compact && entry.shortLastUpdatedDate != null) ...[
            const SizedBox(height: 1),
            Text(
              '更新 ${entry.shortLastUpdatedDate}',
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
                _subtitleLine(entry),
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

  static String _subtitleLine(ReadingProgress entry) {
    final latest = entry.latestChapterTitle ?? entry.manga.latestChapterTitle ?? '';
    final date = entry.shortLastUpdatedDate;
    if (latest.isNotEmpty && date != null) return '$latest · $date';
    if (date != null) return '更新 $date';
    return latest;
  }
}

class _BookshelfDetailTile extends StatelessWidget {
  const _BookshelfDetailTile({
    required this.entry,
    required this.headers,
    required this.sourceBadge,
  });

  final ReadingProgress entry;
  final Map<String, String> headers;
  final String sourceBadge;

  static String _formatDate(DateTime? dt) {
    if (dt == null) return '';
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final addedStr = _formatDate(entry.addedAt ?? entry.updatedAt);

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        context.read<BookshelfProvider>().clearNewBadge(entry.manga);
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MangaDetailScreen(manga: entry.manga),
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
              width: 76,
              height: 106,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MangaCoverImage(
                    imageUrl: entry.manga.coverUrl,
                    headers: headers,
                    borderRadius: 8,
                  ),
                  if (entry.hasActiveNewChapters)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: Container(
                        key: const ValueKey('bookshelf_detail_new_badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.error,
                          borderRadius: BorderRadius.circular(6),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black38,
                              blurRadius: 4,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                        child: const Text(
                          'NEW',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    )
                  else if (entry.isRecentlyUpdated)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: Container(
                        key: const ValueKey('bookshelf_detail_recent_badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.deepOrange.shade600,
                          borderRadius: BorderRadius.circular(6),
                          boxShadow: const [
                            BoxShadow(
                              color: Colors.black38,
                              blurRadius: 4,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                        child: const Text(
                          '新',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          sourceBadge,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        entry.manga.status,
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      if (addedStr.isNotEmpty)
                        Text(
                          '收藏 $addedStr',
                          style: TextStyle(
                            fontSize: 10,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    ChineseConverter.convert(
                      entry.manga.title,
                      preferTraditional: context
                          .watch<SettingsProvider>()
                          .settings
                          .preferTraditionalChinese,
                    ),
                    maxLines: entry.manga.isNovel ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    ChineseConverter.convert(
                      entry.manga.author,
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
                  const SizedBox(height: 4),
                  Text(
                    '閱讀進度：${entry.progressSummary}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if ((entry.latestChapterTitle ??
                          entry.manga.latestChapterTitle) !=
                      null) ...[
                    const SizedBox(height: 2),
                    Text(
                      '最新章節：${entry.latestChapterTitle ?? entry.manga.latestChapterTitle}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (entry.effectiveLastUpdatedDate != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      '最後更新：${entry.effectiveLastUpdatedDate}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: entry.isRecentlyUpdated
                            ? Colors.orange.shade700
                            : colorScheme.onSurfaceVariant,
                        fontWeight: entry.isRecentlyUpdated
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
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

class _ModeSwitchPill extends StatelessWidget {
  const _ModeSwitchPill({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? colorScheme.primaryContainer
          : colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: selected
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? colorScheme.onPrimaryContainer
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
