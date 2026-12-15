import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/reader_settings.dart';
import '../../models/reading_progress.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/manga_cover_image.dart';
import 'manga_detail_screen.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  static String _modeNoun(AppContentMode mode) => switch (mode) {
        AppContentMode.novel => '輕小說',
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

  @override
  Widget build(BuildContext context) {
    final bookshelf = context.watch<BookshelfProvider>();
    final settings = context.watch<SettingsProvider>();
    final contentMode = settings.contentMode;
    final noun = _modeNoun(contentMode);
    final registry = settings.sourceRegistry;
    final history = bookshelf.readingHistoryForMode(contentMode: contentMode);

    final title = switch (contentMode) {
      AppContentMode.novel => '輕小說歷史',
      AppContentMode.darkManga => '暗黑漫歷史',
      AppContentMode.manga => '閱讀歷史',
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (history.isNotEmpty)
            TextButton.icon(
              onPressed: () => _confirmClearAll(context, bookshelf, contentMode),
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: const Text('清空'),
            ),
        ],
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
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
              itemCount: history.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final entry = history[index];
                final source = registry.resolve(entry.manga.sourceId);
                return Dismissible(
                  key: ValueKey('hist_${entry.manga.sourceId}_${entry.manga.id}'),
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
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                  onDismissed: (_) {
                    bookshelf.removeFromHistory(entry.manga);
                  },
                  child: _HistoryTile(
                    entry: entry,
                    headers: source.imageHeaders,
                    sourceLabel: registry.shortLabelFor(entry.manga.sourceId),
                    timeLabel: _formatRelativeTime(entry.lastReadAt),
                    onDelete: () => bookshelf.removeFromHistory(entry.manga),
                  ),
                );
              },
            ),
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
                    entry.manga.title,
                    maxLines: 1,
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
