import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/chapter.dart';
import '../../models/manga.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/download_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/manga_cover_image.dart';
import 'novel_reader_screen.dart';
import 'reader_screen.dart';

class MangaDetailScreen extends StatefulWidget {
  const MangaDetailScreen({
    super.key,
    required this.manga,
  });

  final Manga manga;

  @override
  State<MangaDetailScreen> createState() => _MangaDetailScreenState();
}

class _MangaDetailScreenState extends State<MangaDetailScreen> {
  late Manga _manga;
  List<Chapter> _chapters = const [];
  bool _isLoading = true;
  String? _error;
  bool _descending = true;
  bool _expandDescription = false;
  bool _selectionMode = false;
  final Set<String> _selectedChapterIds = {};

  @override
  void initState() {
    super.initState();
    _manga = widget.manga;
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final registry = context.read<SettingsProvider>().sourceRegistry;
      final source = registry.getById(_manga.sourceId) ?? registry.activeSource;

      final results = await Future.wait<dynamic>([
        source.getMangaDetail(_manga.url),
        source.getChapterList(_manga.url),
      ]);

      if (!mounted) return;
      setState(() {
        _manga = results[0] as Manga;
        _chapters = results[1] as List<Chapter>;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '載入${_manga.isNovel ? '輕小說' : '漫畫'}詳情失敗：$e';
        _isLoading = false;
      });
    }
  }

  void _openReader({required int chapterIndex, int initialPage = 0}) {
    if (_chapters.isEmpty) return;
    if (_manga.isNovel) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => NovelReaderScreen(
            manga: _manga,
            chapters: _chapters,
            initialChapterIndex: chapterIndex,
            initialSectionIndex: initialPage,
          ),
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderScreen(
          manga: _manga,
          chapters: _chapters,
          initialChapterIndex: chapterIndex,
          initialPageIndex: initialPage,
        ),
      ),
    );
  }

  void _toggleSelectionMode() {
    setState(() {
      _selectionMode = !_selectionMode;
      if (!_selectionMode) _selectedChapterIds.clear();
    });
  }

  void _selectAllUndownloaded(DownloadProvider downloads) {
    setState(() {
      _selectedChapterIds
        ..clear()
        ..addAll(
          _chapters
              .where((c) => !downloads.isDownloaded(_manga, c))
              .map((c) => c.id),
        );
    });
  }

  void _startBatchDownload(DownloadProvider downloads) {
    final chosen =
        _chapters.where((c) => _selectedChapterIds.contains(c.id)).toList();
    if (chosen.isEmpty) return;

    final added = downloads.enqueueChapters(manga: _manga, chapters: chosen);
    setState(() {
      _selectionMode = false;
      _selectedChapterIds.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added > 0 ? '已將 $added 話加入背景下載佇列' : '選取的章節皆已下載或正在佇列中',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bookshelf = context.watch<BookshelfProvider>();
    final downloads = context.watch<DownloadProvider>();
    final settings = context.watch<SettingsProvider>();
    final progress = bookshelf.getProgress(_manga);
    final isFavorite = progress?.isFavorite ?? false;
    final mangaSource = settings.sourceRegistry.resolve(_manga.sourceId);
    final headers = mangaSource.imageHeaders;
    final colorScheme = Theme.of(context).colorScheme;
    final downloadedCount = downloads.downloadedCountForManga(_manga);
    final chapterColumns = settings.settings.chapterGridColumns;

    final displayedChapters =
        _descending ? _chapters.reversed.toList() : _chapters;

    int? resumeChapterIndex;
    if (progress?.lastChapterId != null) {
      final idx =
          _chapters.indexWhere((c) => c.id == progress!.lastChapterId);
      if (idx != -1) resumeChapterIndex = idx;
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selectionMode
              ? '已選擇 ${_selectedChapterIds.length} 話'
              : _manga.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_chapters.isNotEmpty && !_manga.isNovel)
            IconButton(
              tooltip: _selectionMode ? '退出批次下載' : '批次下載章節',
              icon: Icon(
                _selectionMode
                    ? Icons.close_rounded
                    : Icons.download_for_offline_outlined,
              ),
              onPressed: _toggleSelectionMode,
            ),
          if (!_selectionMode)
            IconButton(
              tooltip: isFavorite ? '移出書架' : '加入書架',
              icon: Icon(
                isFavorite
                    ? Icons.bookmark_rounded
                    : Icons.bookmark_border_rounded,
                color: isFavorite ? colorScheme.primary : null,
              ),
              onPressed: () {
                bookshelf.toggleFavorite(_manga, knownChapters: _chapters);
              },
            ),
        ],
      ),
      bottomNavigationBar: _selectionMode
          ? SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainer,
                  border: Border(
                    top: BorderSide(color: colorScheme.outlineVariant),
                  ),
                ),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () => _selectAllUndownloaded(downloads),
                      child: const Text('全選未下載'),
                    ),
                    const Spacer(),
                    FilledButton.icon(
                      onPressed: _selectedChapterIds.isEmpty
                          ? null
                          : () => _startBatchDownload(downloads),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: Text('下載 (${_selectedChapterIds.length})'),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 112,
                          height: 156,
                          child: MangaCoverImage(
                            imageUrl: _manga.coverUrl,
                            headers: headers,
                            borderRadius: 10,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _manga.title,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '作者：${_manga.author}',
                                style: TextStyle(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '狀態：${_manga.status}',
                                style: TextStyle(
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '來源：${mangaSource.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              if (progress?.lastChapterTitle != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  '上次閱讀：${progress!.progressSummary}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.primary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (_manga.tags.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: _manga.tags
                            .map(
                              (tag) => Chip(
                                label: Text(tag, style: const TextStyle(fontSize: 12)),
                                visualDensity: VisualDensity.compact,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.shrinkWrap,
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    if (_manga.description.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      GestureDetector(
                        onTap: () => setState(
                          () => _expandDescription = !_expandDescription,
                        ),
                        child: Text(
                          _manga.description,
                          maxLines: _expandDescription ? null : 3,
                          overflow: _expandDescription
                              ? TextOverflow.visible
                              : TextOverflow.ellipsis,
                          style: TextStyle(
                            height: 1.45,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _chapters.isEmpty
                                ? null
                                : () {
                                    if (resumeChapterIndex != null) {
                                      _openReader(
                                        chapterIndex: resumeChapterIndex,
                                        initialPage:
                                            progress?.lastPageIndex ?? 0,
                                      );
                                    } else {
                                      _openReader(chapterIndex: 0);
                                    }
                                  },
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: Text(
                              resumeChapterIndex != null
                                  ? '繼續閱讀 (${progress!.lastChapterTitle})'
                                  : '開始閱讀',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: () {
                            bookshelf.toggleFavorite(
                              _manga,
                              knownChapters: _chapters,
                            );
                          },
                          icon: Icon(
                            isFavorite
                                ? Icons.check_rounded
                                : Icons.add_rounded,
                          ),
                          label: Text(isFavorite ? '已收藏' : '收藏'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _manga.isNovel
                                ? '卷次／章節列表（共 ${_chapters.length} 卷）'
                                : (downloadedCount > 0
                                    ? '章節列表（共 ${_chapters.length} 話 · 已下載 $downloadedCount）'
                                    : '章節列表（共 ${_chapters.length} 話）'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        PopupMenuButton<int>(
                          tooltip: '章節排版欄數',
                          icon: Icon(
                            chapterColumns == 1
                                ? Icons.view_agenda_outlined
                                : Icons.grid_view_rounded,
                            size: 20,
                          ),
                          onSelected: settings.setChapterGridColumns,
                          itemBuilder: (context) => [
                            CheckedPopupMenuItem<int>(
                              value: 1,
                              checked: chapterColumns == 1,
                              child: const Text('詳細列表（1 欄）'),
                            ),
                            for (final cols in const [2, 3, 4, 5])
                              CheckedPopupMenuItem<int>(
                                value: cols,
                                checked: chapterColumns == cols,
                                child: Text('每行顯示 $cols 個章節'),
                              ),
                          ],
                        ),
                        TextButton.icon(
                          onPressed: () =>
                              setState(() => _descending = !_descending),
                          icon: Icon(
                            _descending
                                ? Icons.south_rounded
                                : Icons.north_rounded,
                            size: 16,
                          ),
                          label: Text(_descending ? '倒序' : '正序'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (_isLoading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!),
                      const SizedBox(height: 10),
                      FilledButton.tonal(
                        onPressed: _loadData,
                        child: const Text('重新載入'),
                      ),
                    ],
                  ),
                ),
              )
            else if (chapterColumns > 1)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: chapterColumns,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: chapterColumns >= 4 ? 2.1 : 2.5,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, idx) {
                      final chapter = displayedChapters[idx];
                      final canonicalIndex = _chapters.indexOf(chapter);
                      final isLastRead = progress?.lastChapterId == chapter.id;
                      final isDownloaded =
                          downloads.isDownloaded(_manga, chapter);
                      final isDownloading =
                          downloads.isDownloading(_manga, chapter);
                      final isSelected =
                          _selectedChapterIds.contains(chapter.id);

                      return Material(
                        color: isSelected
                            ? colorScheme.primaryContainer
                            : isLastRead
                                ? colorScheme.primaryContainer.withAlpha(110)
                                : colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            if (_selectionMode) {
                              setState(() {
                                if (isSelected) {
                                  _selectedChapterIds.remove(chapter.id);
                                } else {
                                  _selectedChapterIds.add(chapter.id);
                                }
                              });
                              return;
                            }
                            _openReader(
                              chapterIndex: canonicalIndex,
                              initialPage: isLastRead
                                  ? (progress?.lastPageIndex ?? 0)
                                  : 0,
                            );
                          },
                          onLongPress: () {
                            if (!isDownloaded && !isDownloading) {
                              downloads.enqueueChapters(
                                manga: _manga,
                                chapters: [chapter],
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('已加入下載佇列：${chapter.title}'),
                                ),
                              );
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: (isLastRead || isSelected)
                                  ? Border.all(
                                      color: colorScheme.primary,
                                      width: 1.2,
                                    )
                                  : null,
                            ),
                            child: Row(
                              children: [
                                if (_selectionMode)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 4),
                                    child: Icon(
                                      isSelected
                                          ? Icons.check_box_rounded
                                          : Icons.check_box_outline_blank_rounded,
                                      size: 16,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                Expanded(
                                  child: Text(
                                    chapter.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: _selectionMode
                                        ? TextAlign.start
                                        : TextAlign.center,
                                    style: TextStyle(
                                      fontSize:
                                          chapterColumns >= 4 ? 11.5 : 12.5,
                                      fontWeight: isLastRead
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: isLastRead
                                          ? colorScheme.primary
                                          : null,
                                    ),
                                  ),
                                ),
                                if (isDownloading)
                                  const SizedBox(
                                    width: 12,
                                    height: 12,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.6,
                                    ),
                                  )
                                else if (isDownloaded)
                                  Icon(
                                    Icons.download_done_rounded,
                                    size: 14,
                                    color: colorScheme.primary,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                    childCount: displayedChapters.length,
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                sliver: SliverList.separated(
                  itemCount: displayedChapters.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, idx) {
                    final chapter = displayedChapters[idx];
                    final canonicalIndex = _chapters.indexOf(chapter);
                    final isLastRead = progress?.lastChapterId == chapter.id;
                    final isDownloaded = downloads.isDownloaded(_manga, chapter);
                    final isDownloading =
                        downloads.isDownloading(_manga, chapter);
                    final isQueued = downloads.isQueued(_manga, chapter);
                    final dlProgress = downloads.progressFor(_manga, chapter);
                    final isSelected = _selectedChapterIds.contains(chapter.id);

                    return Material(
                      color: isLastRead
                          ? colorScheme.primaryContainer.withAlpha(90)
                          : colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(10),
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                        leading: _selectionMode
                            ? Checkbox(
                                value: isSelected,
                                onChanged: (_) {
                                  setState(() {
                                    if (isSelected) {
                                      _selectedChapterIds.remove(chapter.id);
                                    } else {
                                      _selectedChapterIds.add(chapter.id);
                                    }
                                  });
                                },
                              )
                            : null,
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                chapter.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: isLastRead
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isLastRead ? colorScheme.primary : null,
                                ),
                              ),
                            ),
                            if (isDownloaded)
                              Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: colorScheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '已下載',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: colorScheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        subtitle: chapter.publishedAt != null
                            ? Text(
                                chapter.publishedAt!,
                                style: const TextStyle(fontSize: 12),
                              )
                            : null,
                        trailing: (_selectionMode || _manga.isNovel)
                            ? (_manga.isNovel
                                ? const Icon(Icons.chevron_right_rounded, size: 20)
                                : null)
                            : _buildChapterTrailing(
                                chapter: chapter,
                                downloads: downloads,
                                isDownloaded: isDownloaded,
                                isDownloading: isDownloading,
                                isQueued: isQueued,
                                dlProgress: dlProgress,
                                colorScheme: colorScheme,
                              ),
                        onTap: () {
                          if (_selectionMode) {
                            setState(() {
                              if (isSelected) {
                                _selectedChapterIds.remove(chapter.id);
                              } else {
                                _selectedChapterIds.add(chapter.id);
                              }
                            });
                            return;
                          }
                          _openReader(
                            chapterIndex: canonicalIndex,
                            initialPage: isLastRead
                                ? (progress?.lastPageIndex ?? 0)
                                : 0,
                          );
                        },
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildChapterTrailing({
    required Chapter chapter,
    required DownloadProvider downloads,
    required bool isDownloaded,
    required bool isDownloading,
    required bool isQueued,
    required DownloadProgressInfo? dlProgress,
    required ColorScheme colorScheme,
  }) {
    if (isDownloading) {
      final label = (dlProgress != null && dlProgress.total > 0)
          ? '${dlProgress.completed}/${dlProgress.total}'
          : '...';
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(fontSize: 11)),
          const SizedBox(width: 6),
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ],
      );
    }

    if (isQueued) {
      return Text(
        '排隊中',
        style: TextStyle(fontSize: 11, color: colorScheme.onSurfaceVariant),
      );
    }

    if (isDownloaded) {
      return IconButton(
        tooltip: '移除離線快取',
        icon: Icon(
          Icons.delete_outline_rounded,
          size: 20,
          color: colorScheme.onSurfaceVariant,
        ),
        onPressed: () async {
          await downloads.deleteChapter(_manga, chapter);
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('已刪除「${chapter.title}」離線快取')),
          );
        },
      );
    }

    return IconButton(
      tooltip: '下載本章節',
      icon: const Icon(Icons.download_outlined, size: 20),
      onPressed: () {
        downloads.enqueueChapters(manga: _manga, chapters: [chapter]);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已加入下載佇列：${chapter.title}')),
        );
      },
    );
  }
}
