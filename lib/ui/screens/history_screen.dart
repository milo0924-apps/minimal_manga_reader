import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/text/chinese_converter.dart';
import '../../models/reader_settings.dart';
import '../../models/reading_progress.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/desktop_content_frame.dart';
import '../widgets/manga_cover_image.dart';
import '../widgets/scroll_to_top_fab.dart';
import 'manga_detail_screen.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  static String _modeNoun(AppContentMode mode) => switch (mode) {
        AppContentMode.novel => '輕小說',
        AppContentMode.anime => '動畫',
        AppContentMode.darkManga => '暗黑漫',
        AppContentMode.manga => '漫畫',
      };

  Future<void> _confirmClearAll(
    BuildContext context,
    BookshelfProvider bookshelf,
    AppContentMode contentMode,
  ) async {
    final noun = _modeNoun(contentMode);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('清空$noun閱讀歷史'),
        content: Text(
          '確定要清除所有最近$noun閱讀紀錄嗎？（不會移除已收藏在書架上的$noun）',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('確定清空'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await bookshelf.clearReadingHistory(contentMode: contentMode);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已清空$noun閱讀歷史紀錄')),
      );
    }
  }

  static String _formatRelativeTime(DateTime? dt) {
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return '剛剛';
    if (diff.inMinutes < 60) return '${diff.inMinutes} 分鐘前';
    if (diff.inHours < 24) return '${diff.inHours} 小時前';
    if (diff.inDays < 7) return '${diff.inDays} 天前';
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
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
    final bookshelf = context.watch<BookshelfProvider>();
    final settings = context.watch<SettingsProvider>();
    final contentMode = settings.contentMode;
    final viewMode = settings.settings.historyViewMode;
    final noun = _modeNoun(contentMode);
    final registry = settings.sourceRegistry;
    final history = bookshelf.readingHistoryForMode(contentMode: contentMode);

    final title = switch (contentMode) {
      AppContentMode.novel => '輕小說歷史',
      AppContentMode.anime => '動畫歷史',
      AppContentMode.darkManga => '暗黑漫歷史',
      AppContentMode.manga => '閱讀歷史',
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          PopupMenuButton<MangaViewMode>(
            tooltip: '檢視方式',
            icon: Icon(_viewModeIcon(viewMode)),
            onSelected: settings.setHistoryViewMode,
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
          if (history.isNotEmpty)
            TextButton.icon(
              onPressed: () => _confirmClearAll(context, bookshelf, contentMode),
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: const Text('清空'),
            ),
        ],
      ),
      floatingActionButton: ScrollToTopFab(
        controller: _scrollController,
        buttonKey: const ValueKey('history_scroll_to_top_fab'),
      ),
      body: history.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.history_rounded, size: 56, color: Colors.grey),
                  const SizedBox(height: 12),
                  Text(
                    '尚無$noun閱讀歷史紀錄',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '閱讀過的$noun會自動紀錄於此，無需先加入書架',
                    style: const TextStyle(color: Colors.grey),
                  ),
                ],
              ),
            )
          : (viewMode == MangaViewMode.detailedList
              ? DesktopContentFrame(
                  maxWidth: 960,
                  child: ListView.separated(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                    itemCount: history.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final entry = history[index];
                      final source = registry.resolve(entry.manga.sourceId);
                      return Dismissible(
                        key: ValueKey(
                            'hist_${entry.manga.sourceId}_${entry.manga.id}'),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 20),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.delete_outline_rounded,
                            color: Theme.of(context)
                                .colorScheme
                                .onErrorContainer,
                          ),
                        ),
                        onDismissed: (_) {
                          bookshelf.removeFromHistory(entry.manga);
                        },
                        child: _HistoryTile(
                          entry: entry,
                          headers: source.imageHeaders,
                          sourceLabel:
                              registry.shortLabelFor(entry.manga.sourceId),
                          timeLabel: _formatRelativeTime(entry.lastReadAt),
                          onDelete: () =>
                              bookshelf.removeFromHistory(entry.manga),
                        ),
                      );
                    },
                  ),
                )
              : DesktopContentFrame(
                  maxWidth: 1320,
                  child: _buildHistoryGrid(
                    context: context,
                    history: history,
                    viewMode: viewMode,
                    settings: settings,
                    bookshelf: bookshelf,
                  ),
                )),
    );
  }

  Widget _buildHistoryGrid({
    required BuildContext context,
    required List<ReadingProgress> history,
    required MangaViewMode viewMode,
    required SettingsProvider settings,
    required BookshelfProvider bookshelf,
  }) {
    final isCompact = viewMode == MangaViewMode.compactGrid;
    final isLargeGrid = viewMode == MangaViewMode.largeGrid;
    final registry = settings.sourceRegistry;
    final colorScheme = Theme.of(context).colorScheme;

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
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: isCompact ? 10 : (isLargeGrid ? 16 : 14),
            crossAxisSpacing: isCompact ? 8 : (isLargeGrid ? 14 : 12),
            childAspectRatio: isCompact ? 0.58 : (isLargeGrid ? 0.60 : 0.56),
          ),
          itemCount: history.length,
          itemBuilder: (context, index) {
            final entry = history[index];
            final source = registry.resolve(entry.manga.sourceId);
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => MangaDetailScreen(manga: entry.manga),
                  ),
                );
              },
              onLongPress: () => bookshelf.removeFromHistory(entry.manga),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        MangaCoverImage(
                      imageUrl: entry.manga.coverUrl,
                      headers: source.imageHeaders,
                    ),
                    Positioned(
                      left: 5,
                      top: 5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.68),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          registry.shortLabelFor(entry.manga.sourceId),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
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
                              fontSize: isCompact ? 9 : 10,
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
                maxLines: (isLargeGrid || entry.manga.isNovel) ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: isCompact ? 11.5 : (isLargeGrid ? 14 : 13),
                ),
              ),
              if (!isCompact) ...[
                const SizedBox(height: 2),
                Text(
                  _formatRelativeTime(entry.lastReadAt),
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
      },
    );
      },
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.entry,
    required this.headers,
    required this.sourceLabel,
    required this.timeLabel,
    required this.onDelete,
  });

  final ReadingProgress entry;
  final Map<String, String> headers;
  final String sourceLabel;
  final String timeLabel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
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
          children: [
            SizedBox(
              width: 68,
              height: 94,
              child: MangaCoverImage(
                imageUrl: entry.manga.coverUrl,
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
                          sourceLabel,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (entry.isFavorite)
                        Icon(
                          Icons.bookmark_rounded,
                          size: 14,
                          color: colorScheme.primary,
                        ),
                      const Spacer(),
                      Text(
                        timeLabel,
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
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
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    entry.progressSummary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: '刪除此紀錄',
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}
