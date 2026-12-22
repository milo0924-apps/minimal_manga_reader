import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/chapters/chapter_classifier.dart';
import '../../core/novel/novel_paginator.dart';
import '../../core/text/chinese_converter.dart';
import '../../models/chapter.dart';
import '../../models/manga.dart';
import '../../models/manga_page.dart';
import '../../models/reader_settings.dart';
import '../../models/reading_progress.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/download_provider.dart';
import '../../providers/settings_provider.dart';
import '../../sources/nhentai_source.dart';
import '../widgets/desktop_content_frame.dart';
import '../widgets/manga_cover_image.dart';
import '../widgets/manga_page_image.dart';
import '../widgets/scroll_to_top_fab.dart';
import 'anime_player_screen.dart';
import 'novel_reader_screen.dart';
import 'reader_screen.dart';
import 'search_screen.dart';

class MangaDetailScreen extends StatefulWidget {
  const MangaDetailScreen({
    super.key,
    required this.manga,
  });

  final Manga manga;

  /// Extracts unique artist (`畫師`) and group/circle (`社團`) names from a dark
  /// manga's tags, author string, or `[社團 (畫師)]` title header so each can be
  /// rendered as a direct one-tap search button.
  static ({List<String> artists, List<String> groups}) extractDarkMangaCredits(
    Manga manga,
  ) {
    final artists = <String>[];
    final groups = <String>[];

    void addUnique(List<String> target, String raw) {
      final cleaned = raw.trim();
      if (cleaned.isEmpty || cleaned == '未知畫師' || cleaned == '紳士漫畫') return;
      final lower = cleaned.toLowerCase();
      if (!target.any((e) => e.toLowerCase() == lower)) {
        target.add(cleaned);
      }
    }

    // 1. Prefer structured tags (`畫師:xxx`, `社團:yyy`) from detail metadata.
    for (final tag in manga.tags) {
      if (tag.startsWith('畫師:') || tag.startsWith('畫師：')) {
        addUnique(artists, tag.substring(3));
      } else if (tag.startsWith('社團:') || tag.startsWith('社團：')) {
        addUnique(groups, tag.substring(3));
      }
    }

    // 2. Parse formatted author string (`社團：A, B · 畫師：C, D`).
    for (final segment in manga.author.split(RegExp(r'\s*[·•|]\s*'))) {
      final trimmed = segment.trim();
      if (trimmed.startsWith('畫師:') || trimmed.startsWith('畫師：')) {
        for (final name in trimmed.substring(3).split(RegExp(r'[,、]'))) {
          addUnique(artists, name);
        }
      } else if (trimmed.startsWith('社團:') || trimmed.startsWith('社團：')) {
        for (final name in trimmed.substring(3).split(RegExp(r'[,、]'))) {
          addUnique(groups, name);
        }
      }
    }

    // 3. Fallback to `[社團 (畫師)]` title bracket header.
    if (artists.isEmpty && groups.isEmpty) {
      final parsed = NhentaiSource.parseTitleCredits(manga.title);
      if (parsed.group != null) addUnique(groups, parsed.group!);
      if (parsed.artist != null) addUnique(artists, parsed.artist!);
    }

    return (artists: artists, groups: groups);
  }

  /// Splits a manga/novel author string (e.g. `"ONE / 村田雄介"` or `"A, B"`)
  /// into individual searchable author names, skipping generic placeholders.
  static List<String> extractSearchableAuthors(String rawAuthor) {
    const placeholders = {
      '未知作者',
      '未知畫師',
      '未知',
      '佚名',
      '日文生肉',
      '禁漫天堂',
      '紳士漫畫',
      '原創',
      'unknown',
    };
    final result = <String>[];
    final seen = <String>{};
    for (final part in rawAuthor.split(RegExp(r'[,、/／;；|·•]+'))) {
      var cleaned = part.trim();
      cleaned = cleaned.replaceFirst(
        RegExp(r'^(?:作者|原作|作畫|漫畫|畫師|社團)\s*[:：]\s*'),
        '',
      );
      cleaned = cleaned.trim();
      if (cleaned.isEmpty) continue;
      final lower = cleaned.toLowerCase();
      if (placeholders.contains(cleaned) || placeholders.contains(lower)) {
        continue;
      }
      if (seen.add(lower)) {
        result.add(cleaned);
      }
    }
    return result;
  }

  /// Resolves responsive grid column count for Dark Manga thumbnail preview.
  static int resolveDarkThumbnailColumns(
    double screenWidth,
    DarkThumbnailSize size,
  ) {
    switch (size) {
      case DarkThumbnailSize.small:
        return screenWidth >= 1000 ? 8 : (screenWidth >= 600 ? 6 : 4);
      case DarkThumbnailSize.medium:
        return screenWidth >= 1000 ? 6 : (screenWidth >= 600 ? 5 : 3);
      case DarkThumbnailSize.large:
        return screenWidth >= 1000 ? 4 : (screenWidth >= 600 ? 3 : 2);
    }
  }

  @override
  State<MangaDetailScreen> createState() => _MangaDetailScreenState();
}

class _MangaDetailScreenState extends State<MangaDetailScreen> {
  final ScrollController _scrollController = ScrollController();
  late Manga _manga;
  List<Chapter> _chapters = const [];
  bool _isLoading = true;
  String? _error;
  bool _descending = true;
  bool _expandDescription = false;
  bool _selectionMode = false;
  final Set<String> _selectedChapterIds = {};
  /// Null represents "全部"; otherwise filters by 話 (serial) / 卷 (volume) / 番外 (extra).
  ChapterCategory? _selectedCategory;
  bool _didAutoSelectCategory = false;
  List<MangaPage> _singleChapterPages = const [];
  bool _isLoadingThumbnails = false;
  String? _thumbnailError;
  bool _showDarkThumbnails = true;

  @override
  void initState() {
    super.initState();
    _manga = widget.manga;
    _loadData();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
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
      ]).timeout(const Duration(seconds: 22));

      if (!mounted) return;
      final fetchedManga = results[0] as Manga;
      final fetchedChapters = results[1] as List<Chapter>;
      final freshDate = ChapterClassifier.maxDate([
        fetchedManga.normalizedUpdatedDate,
        ChapterClassifier.extractLatestDate(fetchedChapters),
      ]);
      final fallbackDate = freshDate ?? _manga.normalizedUpdatedDate;
      final mergedManga = fallbackDate != null
          ? fetchedManga.copyWith(lastUpdatedAt: fallbackDate)
          : fetchedManga;

      // Auto-select 話 tab when multiple categories (話/卷/番外) exist so main chapters stay clean.
      if (!_didAutoSelectCategory && fetchedChapters.isNotEmpty) {
        final hasSerial = fetchedChapters
            .any((c) => c.effectiveCategory == ChapterCategory.serial);
        final hasVolume = fetchedChapters
            .any((c) => c.effectiveCategory == ChapterCategory.volume);
        final hasExtra = fetchedChapters
            .any((c) => c.effectiveCategory == ChapterCategory.extra);
        final categoryCount =
            (hasSerial ? 1 : 0) + (hasVolume ? 1 : 0) + (hasExtra ? 1 : 0);
        if (categoryCount > 1 && hasSerial) {
          _selectedCategory = ChapterCategory.serial;
        }
        _didAutoSelectCategory = true;
      }

      setState(() {
        _manga = mergedManga;
        _chapters = fetchedChapters;
        _isLoading = false;
      });

      // Keep saved bookshelf/history entry synced with latest date & chapter info.
      await context.read<BookshelfProvider>().syncDetailMetadata(
            manga: mergedManga,
            chapters: fetchedChapters,
          );

      // For single-chapter Dark Manga, always auto-load page thumbnails by default.
      if (mounted &&
          mergedManga.contentMode == AppContentMode.darkManga &&
          fetchedChapters.length == 1 &&
          _showDarkThumbnails) {
        _loadSingleChapterThumbnails(fetchedChapters.first);
      }
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _error = kIsWeb
            ? '載入逾時：此來源在網頁版雲端代理回應過慢或遭到封鎖，請點擊重試、改用其他來源，或使用 Android App 版。'
            : '載入${_manga.isNovel ? '輕小說' : (_manga.isAnime ? '動畫' : '漫畫')}詳情逾時，請檢查網路連線後重試。';
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error =
            '載入${_manga.isNovel ? '輕小說' : (_manga.isAnime ? '動畫' : '漫畫')}詳情失敗：$e';
        _isLoading = false;
      });
    }
  }

  Future<void> _loadSingleChapterThumbnails(Chapter chapter) async {
    if (_isLoadingThumbnails) return;
    setState(() {
      _isLoadingThumbnails = true;
      _thumbnailError = null;
    });
    try {
      final registry = context.read<SettingsProvider>().sourceRegistry;
      final source = registry.getById(_manga.sourceId) ?? registry.activeSource;
      final pages = await source.getPageImages(chapter.url);
      if (!mounted) return;
      setState(() {
        _singleChapterPages = pages;
        _isLoadingThumbnails = false;
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _error = kIsWeb
            ? '載入逾時：此來源在網頁版雲端代理回應過慢或遭到封鎖，請點擊重試、改用其他來源，或使用 Android App 版。'
            : '載入${_manga.isNovel ? '輕小說' : (_manga.isAnime ? '動畫' : '漫畫')}詳情逾時，請檢查網路連線後重試。';
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _thumbnailError = '載入縮圖預覽失敗：$e';
        _isLoadingThumbnails = false;
      });
    }
  }

  void _openReader({
    required int chapterIndex,
    int initialPage = 0,
    List<Chapter>? chapterList,
  }) {
    final targetList = chapterList ?? _chapters;
    if (targetList.isEmpty) return;
    if (_manga.isAnime) {
      final safeIdx = chapterIndex.clamp(0, targetList.length - 1);
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AnimePlayerScreen(
            manga: _manga,
            chapters: targetList,
            initialChapterIndex: safeIdx,
          ),
        ),
      );
      return;
    }
    if (_manga.isNovel) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => NovelReaderScreen(
            manga: _manga,
            chapters: targetList,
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
          chapters: targetList,
          initialChapterIndex: chapterIndex,
          initialPageIndex: initialPage,
        ),
      ),
    );
  }

  Future<void> _searchByCredit({
    required String keyword,
    required String genreKey,
  }) async {
    await SearchScreen.openScopedSearch(
      context,
      query: keyword,
      genreKey: genreKey,
      sourceId: _manga.sourceId,
      contentMode: _manga.contentMode,
    );
  }

  Future<void> _searchByAuthor(String authorName) async {
    await SearchScreen.openScopedSearch(
      context,
      query: authorName,
      sourceId: _manga.sourceId,
      contentMode: _manga.contentMode,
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
    final preferTrad = settings.settings.preferTraditionalChinese;
    String tx(String raw) =>
        ChineseConverter.convert(raw, preferTraditional: preferTrad);
    final displayTitle = tx(_manga.title);
    final displayAuthor = tx(_manga.author);
    final displayStatus = tx(_manga.status);
    final displayDescription = tx(_manga.description);

    final serialChapters = _chapters
        .where((c) => c.effectiveCategory == ChapterCategory.serial)
        .toList();
    final volumeChapters = _chapters
        .where((c) => c.effectiveCategory == ChapterCategory.volume)
        .toList();
    final extraChapters = _chapters
        .where((c) => c.effectiveCategory == ChapterCategory.extra)
        .toList();

    final nonEmptyCategoryCount = (serialChapters.isNotEmpty ? 1 : 0) +
        (volumeChapters.isNotEmpty ? 1 : 0) +
        (extraChapters.isNotEmpty ? 1 : 0);

    final List<Chapter> activeCategoryChapters;
    switch (_selectedCategory) {
      case ChapterCategory.serial:
        activeCategoryChapters =
            serialChapters.isNotEmpty ? serialChapters : _chapters;
        break;
      case ChapterCategory.volume:
        activeCategoryChapters =
            volumeChapters.isNotEmpty ? volumeChapters : _chapters;
        break;
      case ChapterCategory.extra:
        activeCategoryChapters =
            extraChapters.isNotEmpty ? extraChapters : _chapters;
        break;
      case null:
        activeCategoryChapters = _chapters;
        break;
    }

    final displayedChapters = _descending
        ? activeCategoryChapters.reversed.toList()
        : activeCategoryChapters;

    final newChapterIdSet =
        (progress?.activeNewChapterIds ?? const <String>[]).toSet();
    final effectiveUpdatedDate = _manga.normalizedUpdatedDate ??
        ChapterClassifier.extractLatestDate(_chapters) ??
        progress?.effectiveLastUpdatedDate;
    final isDateWithinRecentWindow = ChapterClassifier.isWithinDays(
      effectiveUpdatedDate,
      days: ReadingProgress.recentUpdateDays,
    );
    final isWorkRecentlyUpdated =
        newChapterIdSet.isNotEmpty || isDateWithinRecentWindow;
    final latestChapterInActiveId = activeCategoryChapters.isNotEmpty
        ? activeCategoryChapters.last.id
        : null;
    final latestPrimaryChapter =
        ChapterClassifier.pickLatestPrimaryChapter(_chapters);

    int? resumeChapterIndex;
    if (progress?.lastChapterId != null) {
      final idx =
          _chapters.indexWhere((c) => c.id == progress!.lastChapterId);
      if (idx != -1) resumeChapterIndex = idx;
    }

    final darkCredits = _manga.isDarkManga
        ? MangaDetailScreen.extractDarkMangaCredits(_manga)
        : (artists: const <String>[], groups: const <String>[]);
    final hasDarkCreditButtons =
        _manga.isDarkManga &&
        (darkCredits.artists.isNotEmpty || darkCredits.groups.isNotEmpty);

    final isDesktop = MediaQuery.of(context).size.width >= 900;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selectionMode
              ? '已選擇 ${_selectedChapterIds.length} 話'
              : displayTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_chapters.isNotEmpty && !_manga.isNovel && !_manga.isAnime && !kIsWeb)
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
      floatingActionButton: ScrollToTopFab(
        controller: _scrollController,
        buttonKey: const ValueKey('detail_scroll_to_top_fab'),
      ),
      body: DesktopContentFrame(
        maxWidth: 1140,
        child: RefreshIndicator(
          onRefresh: _loadData,
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    isDesktop ? 24 : 16,
                    isDesktop ? 16 : 8,
                    isDesktop ? 24 : 16,
                    12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: isDesktop ? 156 : 112,
                            height: isDesktop ? 218 : 156,
                            child: MangaCoverImage(
                              imageUrl: _manga.coverUrl,
                              headers: headers,
                              borderRadius: 10,
                            ),
                          ),
                          SizedBox(width: isDesktop ? 22 : 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                displayTitle,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (hasDarkCreditButtons)
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final artist in darkCredits.artists)
                                      _CreditSearchButton(
                                        key: ValueKey('credit_artist_$artist'),
                                        icon: Icons.brush_rounded,
                                        prefix: '畫師',
                                        name: artist,
                                        onTap: () => _searchByCredit(
                                          keyword: artist,
                                          genreKey: 'artist',
                                        ),
                                      ),
                                    for (final group in darkCredits.groups)
                                      _CreditSearchButton(
                                        key: ValueKey('credit_group_$group'),
                                        icon: Icons.groups_rounded,
                                        prefix: '社團',
                                        name: group,
                                        onTap: () => _searchByCredit(
                                          keyword: group,
                                          genreKey: 'group',
                                        ),
                                      ),
                                  ],
                                )
                              else ...[
                                Builder(
                                  builder: (context) {
                                    final authors = MangaDetailScreen
                                        .extractSearchableAuthors(displayAuthor);
                                    if (authors.isEmpty) {
                                      return Text(
                                        '作者：$displayAuthor',
                                        style: TextStyle(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                      );
                                    }
                                    return Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: [
                                        for (final authorName in authors)
                                          _CreditSearchButton(
                                            key: ValueKey(
                                              'author_search_$authorName',
                                            ),
                                            icon: Icons.person_search_rounded,
                                            prefix: '作者',
                                            name: authorName,
                                            onTap: () =>
                                                _searchByAuthor(authorName),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              ],
                              const SizedBox(height: 4),
                              Text(
                                '狀態：$displayStatus',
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
                              if (effectiveUpdatedDate != null) ...[
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        '最後更新：$effectiveUpdatedDate',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: isWorkRecentlyUpdated
                                              ? Colors.orange.shade700
                                              : colorScheme.onSurfaceVariant,
                                          fontWeight: isWorkRecentlyUpdated
                                              ? FontWeight.w600
                                              : FontWeight.normal,
                                        ),
                                      ),
                                    ),
                                    if (isWorkRecentlyUpdated)
                                      Container(
                                        margin: const EdgeInsets.only(left: 6),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: newChapterIdSet.isNotEmpty
                                              ? colorScheme.error
                                              : Colors.orange.shade700,
                                          borderRadius:
                                              BorderRadius.circular(5),
                                        ),
                                        child: Text(
                                          newChapterIdSet.isNotEmpty
                                              ? 'NEW'
                                              : '新',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                              if (latestPrimaryChapter != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  '最新：${tx(latestPrimaryChapter.title)}',
                                  maxLines: _manga.isNovel ? 2 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.secondary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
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
                        children: _manga.tags.map((tag) {
                          if (_manga.isDarkManga) {
                            final isArtistTag =
                                tag.startsWith('畫師:') || tag.startsWith('畫師：');
                            final isGroupTag =
                                tag.startsWith('社團:') || tag.startsWith('社團：');
                            final query = (isArtistTag || isGroupTag)
                                ? tag.substring(3).trim()
                                : tag.trim();
                            final genreKey = isArtistTag
                                ? 'artist'
                                : (isGroupTag ? 'group' : '');
                            return ActionChip(
                              avatar: isArtistTag
                                  ? const Icon(Icons.brush_rounded, size: 14)
                                  : (isGroupTag
                                      ? const Icon(Icons.groups_rounded, size: 14)
                                      : null),
                              label: Text(
                                tag,
                                style: const TextStyle(fontSize: 12),
                              ),
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              onPressed: query.isEmpty
                                  ? null
                                  : () => _searchByCredit(
                                        keyword: query,
                                        genreKey: genreKey,
                                      ),
                            );
                          }
                          return Chip(
                            label: Text(
                              tag,
                              style: const TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          );
                        }).toList(),
                      ),
                    ],
                    if (_manga.description.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      GestureDetector(
                        onTap: () => setState(
                          () => _expandDescription = !_expandDescription,
                        ),
                        child: Text(
                          displayDescription,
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
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: isDesktop ? 440 : double.infinity,
                      ),
                      child: Row(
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
                                    ? '${_manga.isAnime ? '繼續觀看' : '繼續閱讀'} (${progress!.lastChapterTitle})'
                                    : (_manga.isAnime ? '開始觀看' : '開始閱讀'),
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
                    ),
                    const SizedBox(height: 20),
                    Builder(
                      builder: (context) {
                        final isSingleDarkManga = !_isLoading &&
                            _manga.contentMode == AppContentMode.darkManga &&
                            _chapters.length == 1;
                        final showDarkThumbnails =
                            isSingleDarkManga && _showDarkThumbnails;
                        final thumbSize = settings.settings.darkThumbnailSize;
                        final thumbSizeIcon = switch (thumbSize) {
                          DarkThumbnailSize.small => Icons.apps_rounded,
                          DarkThumbnailSize.medium => Icons.grid_view_rounded,
                          DarkThumbnailSize.large => Icons.crop_portrait_rounded,
                        };
                        return Row(
                          children: [
                            Expanded(
                              child: Text(
                                showDarkThumbnails
                                    ? (_singleChapterPages.isNotEmpty
                                        ? '縮圖預覽（共 ${_singleChapterPages.length} 頁）'
                                        : '縮圖預覽')
                                    : (_manga.isNovel
                                        ? '卷次／章節列表（共 ${_chapters.length} 卷）'
                                        : (_manga.isAnime
                                            ? '劇集列表（共 ${_chapters.length} 集）'
                                            : (downloadedCount > 0
                                                ? '章節列表（共 ${_chapters.length} 話 · 已下載 $downloadedCount）'
                                                : '章節列表（共 ${_chapters.length} 話）'))),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (showDarkThumbnails)
                              PopupMenuButton<DarkThumbnailSize>(
                                key: const ValueKey(
                                  'detail_dark_thumbnail_size_menu',
                                ),
                                tooltip: '縮圖大小',
                                icon: Icon(thumbSizeIcon, size: 20),
                                onSelected: settings.setDarkThumbnailSize,
                                itemBuilder: (context) => [
                                  CheckedPopupMenuItem<DarkThumbnailSize>(
                                    value: DarkThumbnailSize.small,
                                    checked:
                                        thumbSize == DarkThumbnailSize.small,
                                    child: const Text('小圖示'),
                                  ),
                                  CheckedPopupMenuItem<DarkThumbnailSize>(
                                    value: DarkThumbnailSize.medium,
                                    checked:
                                        thumbSize == DarkThumbnailSize.medium,
                                    child: const Text('中圖示'),
                                  ),
                                  CheckedPopupMenuItem<DarkThumbnailSize>(
                                    value: DarkThumbnailSize.large,
                                    checked:
                                        thumbSize == DarkThumbnailSize.large,
                                    child: const Text('大圖示'),
                                  ),
                                ],
                              ),
                            if (isSingleDarkManga)
                              TextButton.icon(
                                key: const ValueKey(
                                  'detail_dark_thumbnail_toggle',
                                ),
                                onPressed: () {
                                  final next = !_showDarkThumbnails;
                                  setState(() => _showDarkThumbnails = next);
                                  if (next &&
                                      _singleChapterPages.isEmpty &&
                                      !_isLoadingThumbnails &&
                                      _chapters.isNotEmpty) {
                                    _loadSingleChapterThumbnails(
                                      _chapters.first,
                                    );
                                  }
                                },
                                icon: Icon(
                                  showDarkThumbnails
                                      ? Icons.format_list_bulleted_rounded
                                      : Icons.photo_library_outlined,
                                  size: 16,
                                ),
                                label: Text(
                                  showDarkThumbnails ? '顯示話數' : '顯示縮圖',
                                ),
                              ),
                            if (!showDarkThumbnails) ...[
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
                          ],
                        );
                      },
                    ),
                    if (!_isLoading && nonEmptyCategoryCount > 1) ...[
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            if (serialChapters.isNotEmpty)
                              _buildCategoryChip(
                                label: '話 (${serialChapters.length})',
                                selected:
                                    _selectedCategory == ChapterCategory.serial,
                                hasNew: serialChapters
                                    .any((c) => newChapterIdSet.contains(c.id)),
                                onTap: () => setState(
                                  () => _selectedCategory =
                                      ChapterCategory.serial,
                                ),
                                colorScheme: colorScheme,
                              ),
                            if (volumeChapters.isNotEmpty)
                              _buildCategoryChip(
                                label: '卷 (${volumeChapters.length})',
                                selected:
                                    _selectedCategory == ChapterCategory.volume,
                                hasNew: volumeChapters
                                    .any((c) => newChapterIdSet.contains(c.id)),
                                onTap: () => setState(
                                  () => _selectedCategory =
                                      ChapterCategory.volume,
                                ),
                                colorScheme: colorScheme,
                              ),
                            if (extraChapters.isNotEmpty)
                              _buildCategoryChip(
                                label: '番外 (${extraChapters.length})',
                                selected:
                                    _selectedCategory == ChapterCategory.extra,
                                hasNew: extraChapters
                                    .any((c) => newChapterIdSet.contains(c.id)),
                                onTap: () => setState(
                                  () => _selectedCategory =
                                      ChapterCategory.extra,
                                ),
                                colorScheme: colorScheme,
                              ),
                            _buildCategoryChip(
                              label: '全部 (${_chapters.length})',
                              selected: _selectedCategory == null,
                              hasNew: newChapterIdSet.isNotEmpty,
                              onTap: () =>
                                  setState(() => _selectedCategory = null),
                              colorScheme: colorScheme,
                            ),
                          ],
                        ),
                      ),
                    ],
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
            else if (_manga.contentMode == AppContentMode.darkManga &&
                _chapters.length == 1 &&
                _showDarkThumbnails)
              if (_isLoadingThumbnails)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 40),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(),
                          SizedBox(height: 10),
                          Text('正在載入頁面縮圖...'),
                        ],
                      ),
                    ),
                  ),
                )
              else if (_thumbnailError != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_thumbnailError!, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            children: [
                              FilledButton.tonal(
                                onPressed: () =>
                                    _loadSingleChapterThumbnails(_chapters.first),
                                child: const Text('重新載入縮圖'),
                              ),
                              OutlinedButton(
                                onPressed: () => _openReader(
                                  chapterIndex: 0,
                                  chapterList: _chapters,
                                ),
                                child: const Text('直接開始閱讀'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverLayoutBuilder(
                  builder: (context, constraints) {
                    final thumbCols =
                        MangaDetailScreen.resolveDarkThumbnailColumns(
                      constraints.crossAxisExtent,
                      settings.settings.darkThumbnailSize,
                    );
                    final thumbSpacing =
                        settings.settings.darkThumbnailSize ==
                                DarkThumbnailSize.large
                            ? 10.0
                            : 8.0;
                    final horizPad = isDesktop ? 24.0 : 16.0;
                    final tileLogicalWidth =
                        (constraints.crossAxisExtent -
                                horizPad * 2 -
                                thumbSpacing * (thumbCols - 1)) /
                            thumbCols;
                    final thumbCacheWidth = kIsWeb
                        ? null
                        : (tileLogicalWidth *
                                MediaQuery.devicePixelRatioOf(context) *
                                1.25)
                            .round()
                            .clamp(220, 600);

                    return SliverPadding(
                      key: const ValueKey('detail_dark_thumbnail_grid'),
                      padding: EdgeInsets.fromLTRB(
                        horizPad,
                        4,
                        horizPad,
                        32,
                      ),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: thumbCols,
                          mainAxisSpacing: thumbSpacing,
                          crossAxisSpacing: thumbSpacing,
                          childAspectRatio: 0.70,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, idx) {
                            final page = _singleChapterPages[idx];
                            return InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => _openReader(
                                chapterIndex: 0,
                                initialPage: idx,
                                chapterList: _chapters,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Container(
                                      color: colorScheme.surfaceContainerHighest,
                                      child: MangaPageImage(
                                        imageUrl: page.imageUrl,
                                        headers: page.headers,
                                        fit: BoxFit.cover,
                                        filterQuality: FilterQuality.medium,
                                        memCacheWidth: thumbCacheWidth,
                                        placeholder: (_, __) => const Center(
                                          child: SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          ),
                                        ),
                                        errorWidget: (_, __, ___) =>
                                            const Center(
                                          child: Icon(
                                            Icons.broken_image_outlined,
                                            size: 22,
                                          ),
                                        ),
                                      ),
                                    ),
                                Positioned(
                                  right: 4,
                                  bottom: 4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          Colors.black.withValues(alpha: 0.72),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '${idx + 1}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                      childCount: _singleChapterPages.length,
                    ),
                  ),
                );
                  },
                )
            else if (chapterColumns > 1 && !_manga.isNovel)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  isDesktop ? 24 : 16,
                  0,
                  isDesktop ? 24 : 16,
                  32,
                ),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: chapterColumns,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    mainAxisExtent: isDesktop ? 46 : 44,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, idx) {
                      final chapter = displayedChapters[idx];
                      final canonicalIndex =
                          activeCategoryChapters.indexOf(chapter);
                      final isLastRead = progress?.lastChapterId == chapter.id;
                      final isTrackedNew = newChapterIdSet.contains(chapter.id);
                      final alreadyReadLatest = progress?.hasReadLatest ?? false;
                      final isRecentLatest = !isTrackedNew &&
                          !isLastRead &&
                          !alreadyReadLatest &&
                          chapter.id == latestChapterInActiveId &&
                          (isDateWithinRecentWindow ||
                              ChapterClassifier.isWithinDays(
                                chapter.publishedAt,
                                days: ReadingProgress.recentUpdateDays,
                              ));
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
                              chapterList: activeCategoryChapters,
                              initialPage: isLastRead
                                  ? (progress?.lastPageIndex ?? 0)
                                  : 0,
                            );
                          },
                          onLongPress: () {
                            if (!_manga.isNovel &&
                                !_manga.isAnime &&
                                !isDownloaded &&
                                !isDownloading) {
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
                                  : (isTrackedNew
                                      ? Border.all(
                                          color: colorScheme.error
                                              .withValues(alpha: 0.7),
                                          width: 1,
                                        )
                                      : null),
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
                                    tx(chapter.title),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: _selectionMode
                                        ? TextAlign.start
                                        : TextAlign.center,
                                    style: TextStyle(
                                      fontSize:
                                          chapterColumns >= 4 ? 11.5 : 12.5,
                                      fontWeight: (isLastRead || isTrackedNew)
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: isLastRead
                                          ? colorScheme.primary
                                          : null,
                                    ),
                                  ),
                                ),
                                if (isTrackedNew || isRecentLatest)
                                  Container(
                                    margin: const EdgeInsets.only(left: 3),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isTrackedNew
                                          ? colorScheme.error
                                          : Colors.orange.shade700,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      isTrackedNew ? 'NEW' : '新',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.bold,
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
                padding: EdgeInsets.fromLTRB(
                  isDesktop ? 24 : 16,
                  0,
                  isDesktop ? 24 : 16,
                  32,
                ),
                sliver: SliverList.separated(
                  itemCount: displayedChapters.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (context, idx) {
                    final chapter = displayedChapters[idx];
                    final canonicalIndex =
                        activeCategoryChapters.indexOf(chapter);
                    final isLastRead = progress?.lastChapterId == chapter.id;
                    final isTrackedNew = newChapterIdSet.contains(chapter.id);
                    final alreadyReadLatest = progress?.hasReadLatest ?? false;
                    final isRecentLatest = !isTrackedNew &&
                        !isLastRead &&
                        !alreadyReadLatest &&
                        chapter.id == latestChapterInActiveId &&
                        (isDateWithinRecentWindow ||
                            ChapterClassifier.isWithinDays(
                              chapter.publishedAt,
                              days: ReadingProgress.recentUpdateDays,
                            ));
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
                            : (_manga.isNovel
                                ? Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isLastRead
                                          ? colorScheme.primaryContainer
                                          : colorScheme.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      NovelPaginator.extractEpisodeBadge(
                                            tx(chapter.title),
                                          ) ??
                                          '第${canonicalIndex + 1}集',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: isLastRead
                                            ? colorScheme.onPrimaryContainer
                                            : colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  )
                                : null),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                tx(chapter.title),
                                maxLines: _manga.isNovel ? 3 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: (isLastRead || isTrackedNew)
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isLastRead ? colorScheme.primary : null,
                                ),
                              ),
                            ),
                            if (isTrackedNew || isRecentLatest)
                              Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: isTrackedNew
                                      ? colorScheme.error
                                      : Colors.orange.shade700,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isTrackedNew ? 'NEW' : '新',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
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
                        trailing: (_selectionMode || _manga.isNovel || _manga.isAnime)
                            ? (_manga.isAnime
                                ? const Icon(Icons.play_circle_outline_rounded, size: 22)
                                : (_manga.isNovel
                                    ? const Icon(Icons.chevron_right_rounded, size: 20)
                                    : null))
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
                            chapterList: activeCategoryChapters,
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
      ),
    );
  }

  Widget _buildCategoryChip({
    required String label,
    required bool selected,
    required bool hasNew,
    required VoidCallback onTap,
    required ColorScheme colorScheme,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(fontSize: 12)),
            if (hasNew)
              Container(
                margin: const EdgeInsets.only(left: 5),
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: colorScheme.error,
                  shape: BoxShape.circle,
                ),
              ),
          ],
        ),
        selected: selected,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => onTap(),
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

class _CreditSearchButton extends StatelessWidget {
  const _CreditSearchButton({
    super.key,
    required this.icon,
    required this.prefix,
    required this.name,
    required this.onTap,
  });

  final IconData icon;
  final String prefix;
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 13,
                color: colorScheme.onSecondaryContainer,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '$prefix：$name',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.search_rounded,
                size: 13,
                color: colorScheme.primary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
