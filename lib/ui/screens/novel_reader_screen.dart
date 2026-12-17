import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/chapters/chapter_classifier.dart';
import '../../core/novel/novel_paginator.dart';
import '../../core/text/chinese_converter.dart';
import '../../models/chapter.dart';
import '../../models/manga.dart';
import '../../models/novel_content.dart';
import '../../models/reader_settings.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/manga_cover_image.dart';
import '../widgets/reader_page_preview_card.dart';

/// Minimalist Light Novel reader supporting:
/// - Horizontal paged turning (`NovelReadingMode.paged`, default) and vertical
///   continuous scrolling (`NovelReadingMode.scroll`, 條頁拉動) with 1-tap switching
/// - Reliable center-tap HUD toggle + persistent subtle settings trigger (no SelectableText tap swallowing)
/// - 1-tap Traditional / Simplified Chinese conversion (defaulting to Traditional)
/// - Multi-line full chapter/volume titles & numbered episode badges in TOC
/// - Reading themes (Dark/Sepia/Light/Sage), font size, line-height, brightness, and Hive progress sync.
class NovelReaderScreen extends StatefulWidget {
  const NovelReaderScreen({
    super.key,
    required this.manga,
    required this.chapters,
    required this.initialChapterIndex,
    this.initialSectionIndex = 0,
    this.preloadedContent,
    this.saveProgress = true,
  });

  final Manga manga;
  final List<Chapter> chapters;
  final int initialChapterIndex;
  final int initialSectionIndex;
  final NovelChapterContent? preloadedContent;
  final bool saveProgress;

  @override
  State<NovelReaderScreen> createState() => _NovelReaderScreenState();
}

enum _NovelHudPanel {
  pages,
  brightness,
  theme,
  typography,
}

class _NovelReaderScreenState extends State<NovelReaderScreen> {
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();
  PageController _pageController = PageController();

  late int _chapterIndex;
  late int _sectionIndex;
  int _pageIndex = 0;
  NovelChapterContent? _content;
  bool _isLoading = true;
  String? _error;
  bool _showControls = false;
  _NovelHudPanel? _activeHudPanel;
  final ValueNotifier<int?> _sliderPreviewPageNotifier =
      ValueNotifier<int?>(null);

  // Pagination cache to keep page swiping smooth at 60 FPS.
  String _cachedPaginationKey = '';
  List<NovelPageSlice> _cachedPages = const [];
  String _cachedVolumeKey = '';
  List<int> _cachedSectionPageCounts = const [];
  bool _jumpToLastPageOnSectionLoad = false;
  int _pendingTargetPageInSection = -1;

  Chapter get _currentChapter => widget.chapters[_chapterIndex];

  @override
  void initState() {
    super.initState();
    _chapterIndex = widget.initialChapterIndex.clamp(
      0,
      widget.chapters.length - 1,
    );
    _sectionIndex = widget.initialSectionIndex.clamp(0, 99999);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _loadChapter(_chapterIndex, targetSection: _sectionIndex);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _scrollController.dispose();
    _pageController.dispose();
    _sliderPreviewPageNotifier.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String _tx(String raw, bool preferTrad) =>
      ChineseConverter.convert(raw, preferTraditional: preferTrad);

  Future<void> _loadChapter(
    int chapterIdx, {
    int targetSection = 0,
    bool jumpToEnd = false,
  }) async {
    _sliderPreviewPageNotifier.value = null;
    setState(() {
      _chapterIndex = chapterIdx;
      _isLoading = true;
      _error = null;
      _cachedPaginationKey = '';
      _cachedVolumeKey = '';
      _cachedSectionPageCounts = const [];
      _pendingTargetPageInSection = -1;
    });

    try {
      NovelChapterContent loaded;
      if (widget.preloadedContent != null &&
          chapterIdx == widget.initialChapterIndex) {
        loaded = widget.preloadedContent!;
      } else {
        final registry = context.read<SettingsProvider>().sourceRegistry;
        final source = registry.resolve(widget.manga.sourceId);
        loaded = await source.getNovelContent(widget.chapters[chapterIdx].url);
      }

      if (!mounted) return;
      final safeSection = loaded.sections.isEmpty
          ? 0
          : (jumpToEnd
              ? loaded.sections.length - 1
              : targetSection.clamp(0, loaded.sections.length - 1));

      _jumpToLastPageOnSectionLoad = jumpToEnd;
      setState(() {
        _content = loaded;
        _sectionIndex = safeSection;
        _pageIndex = 0;
        _isLoading = false;
      });
      _resetPageAndScroll(0);
      _persistProgress();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '載入輕小說章節失敗：$e';
        _isLoading = false;
      });
    }
  }

  void _resetPageAndScroll(int page) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      if (_pageController.hasClients) {
        _pageController.jumpToPage(page);
      }
    });
  }

  void _goToSection(int index, {bool jumpToLastPage = false}) {
    final sections = _content?.sections ?? const <NovelSection>[];
    if (sections.isEmpty) return;
    final target = index.clamp(0, sections.length - 1);
    if (target == _sectionIndex && !jumpToLastPage) return;
    _jumpToLastPageOnSectionLoad = jumpToLastPage;
    setState(() {
      _sectionIndex = target;
      _pageIndex = 0;
      _cachedPaginationKey = '';
    });
    _resetPageAndScroll(0);
    _persistProgress();
  }

  void _goPrevSectionOrVolume({bool toLastPage = false}) {
    if (_sectionIndex > 0) {
      _goToSection(_sectionIndex - 1, jumpToLastPage: toLastPage);
    } else if (_chapterIndex > 0) {
      _loadChapter(_chapterIndex - 1, targetSection: 0, jumpToEnd: toLastPage);
    }
  }

  void _goNextSectionOrVolume() {
    final total = _content?.sections.length ?? 0;
    if (_sectionIndex + 1 < total) {
      _goToSection(_sectionIndex + 1);
    } else if (_chapterIndex + 1 < widget.chapters.length) {
      _loadChapter(_chapterIndex + 1, targetSection: 0);
    } else if (mounted) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 2),
            content: Text('已到達最後一章的最後一頁'),
          ),
        );
    }
  }

  void _goToPage(int targetPage, int totalPages) {
    if (totalPages <= 0) return;
    final safe = targetPage.clamp(0, totalPages - 1);
    if (safe == _pageIndex) return;
    setState(() => _pageIndex = safe);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        safe,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _turnPrevPage(int totalPages) {
    if (_pageIndex > 0) {
      _goToPage(_pageIndex - 1, totalPages);
    } else {
      _goPrevSectionOrVolume(toLastPage: true);
    }
  }

  void _turnNextPage(int totalPages) {
    if (_pageIndex + 1 < totalPages) {
      _goToPage(_pageIndex + 1, totalPages);
    } else {
      _goNextSectionOrVolume();
    }
  }

  void _toggleControls() {
    setState(() {
      _showControls = !_showControls;
      if (!_showControls) {
        _activeHudPanel = null;
        _sliderPreviewPageNotifier.value = null;
      }
    });
  }

  ({String sectionTitle, String snippet}) _describePreviewPage({
    required int targetIndex,
    required bool showVolumePages,
    required bool preferTrad,
  }) {
    final sections = _content?.sections ?? const <NovelSection>[];
    if (sections.isEmpty) {
      return (sectionTitle: '', snippet: '');
    }
    if (!showVolumePages || _cachedSectionPageCounts.isEmpty) {
      final sec = sections[_sectionIndex.clamp(0, sections.length - 1)];
      final title = _tx(sec.title, preferTrad);
      if (_cachedPages.isNotEmpty) {
        final slice = _cachedPages[targetIndex.clamp(0, _cachedPages.length - 1)];
        final preview = slice.isImagePage
            ? '[插圖頁]'
            : slice.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        return (sectionTitle: title, snippet: preview);
      }
      return (sectionTitle: title, snippet: '');
    }

    var remaining = targetIndex.clamp(0, _volumeTotalPages - 1);
    for (var i = 0; i < _cachedSectionPageCounts.length; i++) {
      final count = _cachedSectionPageCounts[i];
      if (remaining < count || i == _cachedSectionPageCounts.length - 1) {
        final sec = sections[i.clamp(0, sections.length - 1)];
        final title = _tx(sec.title, preferTrad);
        if (i == _sectionIndex && _cachedPages.isNotEmpty) {
          final slice = _cachedPages[remaining.clamp(0, _cachedPages.length - 1)];
          final preview = slice.isImagePage
              ? '[插圖頁]'
              : slice.text.replaceAll(RegExp(r'\s+'), ' ').trim();
          return (sectionTitle: title, snippet: preview);
        }
        final rawText = sec.isImage
            ? '[插圖頁]'
            : _tx(sec.text, preferTrad).replaceAll(RegExp(r'\s+'), ' ').trim();
        final snippet =
            rawText.length > 90 ? '${rawText.substring(0, 90)}…' : rawText;
        return (sectionTitle: title, snippet: snippet);
      }
      remaining -= count;
    }
    return (sectionTitle: '', snippet: '');
  }

  void _toggleHudPanel(_NovelHudPanel panel) {
    setState(() {
      _activeHudPanel = _activeHudPanel == panel ? null : panel;
    });
  }

  void _ensureVolumePageCounts({
    required List<NovelSection> sections,
    required TextStyle bodyStyle,
    required double pageWidth,
    required double pageHeight,
    required bool preferTrad,
  }) {
    if (sections.isEmpty) return;
    final key =
        '$_chapterIndex|${sections.length}|${pageWidth.round()}x${pageHeight.round()}|'
        '${bodyStyle.fontSize}|${bodyStyle.height}|$preferTrad';
    if (_cachedVolumeKey == key &&
        _cachedSectionPageCounts.length == sections.length) {
      return;
    }
    final counts = <int>[];
    for (var i = 0; i < sections.length; i++) {
      if (i == _sectionIndex && _cachedPages.isNotEmpty) {
        counts.add(_cachedPages.length);
      } else {
        final sec = sections[i];
        final pages = NovelPaginator.paginate(
          bodyText: _tx(sec.text, preferTrad),
          textStyle: bodyStyle,
          maxWidth: pageWidth,
          maxHeight: pageHeight,
          imageUrl: sec.isImage ? sec.imageUrl : null,
          firstPageHeaderReserve: 84.0,
        );
        counts.add(pages.isEmpty ? 1 : pages.length);
      }
    }
    _cachedVolumeKey = key;
    _cachedSectionPageCounts = counts;
  }

  int get _volumeTotalPages {
    if (_cachedSectionPageCounts.isEmpty) {
      return _cachedPages.isEmpty ? 1 : _cachedPages.length;
    }
    var sum = 0;
    for (final c in _cachedSectionPageCounts) {
      sum += c;
    }
    return sum > 0 ? sum : 1;
  }

  int _volumeGlobalPageIndex(int sectionIdx, int pageInSection) {
    if (_cachedSectionPageCounts.isEmpty) return pageInSection;
    var offset = 0;
    final limit = sectionIdx.clamp(0, _cachedSectionPageCounts.length);
    for (var i = 0; i < limit; i++) {
      offset += _cachedSectionPageCounts[i];
    }
    return offset + pageInSection;
  }

  void _jumpToVolumeGlobalPage(int globalPageIndex, int currentSectionPages) {
    if (_cachedSectionPageCounts.isEmpty) {
      _goToPage(globalPageIndex, currentSectionPages);
      return;
    }
    var remaining = globalPageIndex.clamp(0, _volumeTotalPages - 1);
    for (var i = 0; i < _cachedSectionPageCounts.length; i++) {
      final count = _cachedSectionPageCounts[i];
      if (remaining < count || i == _cachedSectionPageCounts.length - 1) {
        final targetPage = remaining.clamp(0, count - 1);
        if (i == _sectionIndex) {
          _goToPage(targetPage, currentSectionPages);
        } else {
          _pendingTargetPageInSection = targetPage;
          _goToSection(i);
        }
        return;
      }
      remaining -= count;
    }
  }

  void _persistProgress() {
    if (!widget.saveProgress || !mounted) return;
    final totalSections = _content?.sections.length ?? 1;
    final latestPrimary =
        ChapterClassifier.pickLatestPrimaryChapter(widget.chapters);
    final isLatest = _chapterIndex >= widget.chapters.length - 1 ||
        (latestPrimary != null && latestPrimary.id == _currentChapter.id);
    context.read<BookshelfProvider>().updateReadingProgress(
          manga: widget.manga,
          chapter: _currentChapter,
          pageIndex: _sectionIndex,
          totalPages: totalSections > 0 ? totalSections : 1,
          totalChapterCount: widget.chapters.length,
          latestChapterTitle:
              widget.chapters.isNotEmpty ? widget.chapters.last.title : null,
          isLatestChapter: isLatest,
        );
  }

  List<NovelPageSlice> _resolvePages({
    required NovelSection section,
    required String displayText,
    required TextStyle bodyStyle,
    required double pageWidth,
    required double pageHeight,
    required bool preferTrad,
  }) {
    final key =
        '$_chapterIndex|$_sectionIndex|${pageWidth.round()}x${pageHeight.round()}|'
        '${bodyStyle.fontSize}|${bodyStyle.height}|$preferTrad|${displayText.length}';
    if (_cachedPaginationKey == key && _cachedPages.isNotEmpty) {
      return _cachedPages;
    }

    final pages = NovelPaginator.paginate(
      bodyText: displayText,
      textStyle: bodyStyle,
      maxWidth: pageWidth,
      maxHeight: pageHeight,
      imageUrl: section.isImage ? section.imageUrl : null,
      firstPageHeaderReserve: 84.0,
    );
    _cachedPaginationKey = key;
    _cachedPages = pages;

    final targetPage = _pendingTargetPageInSection >= 0
        ? _pendingTargetPageInSection.clamp(0, pages.length - 1)
        : (_jumpToLastPageOnSectionLoad
            ? pages.length - 1
            : _pageIndex.clamp(0, pages.length - 1));
    _jumpToLastPageOnSectionLoad = false;
    _pendingTargetPageInSection = -1;

    if (targetPage != _pageIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _pageIndex = targetPage);
        if (_pageController.hasClients) {
          _pageController.jumpToPage(targetPage);
        }
      });
    }
    return pages;
  }

  ({Color bg, Color text, Color secondary, Color surface}) _paletteFor(
    NovelReaderTheme theme,
  ) {
    switch (theme) {
      case NovelReaderTheme.dark:
        return (
          bg: const Color(0xFF121214),
          text: const Color(0xFFE3E3E6),
          secondary: const Color(0xFF9A9AA3),
          surface: const Color(0xFF1E1E22),
        );
      case NovelReaderTheme.sepia:
        return (
          bg: const Color(0xFFF5ECD7),
          text: const Color(0xFF3A2D1C),
          secondary: const Color(0xFF7D6B53),
          surface: const Color(0xFFEBE0C5),
        );
      case NovelReaderTheme.light:
        return (
          bg: const Color(0xFFFAFAFA),
          text: const Color(0xFF202124),
          secondary: const Color(0xFF5F6368),
          surface: const Color(0xFFEDEDED),
        );
      case NovelReaderTheme.sage:
        return (
          bg: const Color(0xFFE2EFE0),
          text: const Color(0xFF1E3320),
          secondary: const Color(0xFF4F6B52),
          surface: const Color(0xFFD2E4CF),
        );
    }
  }

  static String _themeLabel(NovelReaderTheme theme) {
    switch (theme) {
      case NovelReaderTheme.dark:
        return '深色';
      case NovelReaderTheme.sepia:
        return '米黃';
      case NovelReaderTheme.light:
        return '淺色';
      case NovelReaderTheme.sage:
        return '護眼綠';
    }
  }

  void _showTocSheet() {
    final sections = _content?.sections ?? const <NovelSection>[];
    final preferTrad =
        context.read<SettingsProvider>().settings.preferTraditionalChinese;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) {
        final colorScheme = Theme.of(sheetCtx).colorScheme;
        return DefaultTabController(
          length: 2,
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.72,
            child: Column(
              children: [
                const TabBar(
                  tabs: [
                    Tab(text: '本卷章節目錄'),
                    Tab(text: '全書卷次'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      sections.isEmpty
                          ? const Center(child: Text('無分節目錄'))
                          : ListView.separated(
                              itemCount: sections.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (ctx, idx) {
                                final sec = sections[idx];
                                final isCurrent = idx == _sectionIndex;
                                final secTitle = _tx(sec.title, preferTrad);
                                final epBadge =
                                    NovelPaginator.extractEpisodeBadge(secTitle);
                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 4,
                                  ),
                                  leading: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isCurrent
                                          ? colorScheme.primaryContainer
                                          : colorScheme.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      epBadge ?? '${idx + 1}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: isCurrent
                                            ? colorScheme.onPrimaryContainer
                                            : colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  title: Text(
                                    secTitle,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: isCurrent
                                          ? FontWeight.w700
                                          : FontWeight.normal,
                                      color: isCurrent
                                          ? colorScheme.primary
                                          : null,
                                    ),
                                  ),
                                  trailing: Text(
                                    '${idx + 1}/${sections.length}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  onTap: () {
                                    Navigator.of(sheetCtx).pop();
                                    _goToSection(idx);
                                  },
                                );
                              },
                            ),
                      ListView.separated(
                        itemCount: widget.chapters.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (ctx, idx) {
                          final ch = widget.chapters[idx];
                          final isCurrent = idx == _chapterIndex;
                          final chTitle = _tx(ch.title, preferTrad);
                          final badge =
                              NovelPaginator.extractEpisodeBadge(chTitle);
                          return ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            leading: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: isCurrent
                                    ? colorScheme.primaryContainer
                                    : colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                badge ?? '第${idx + 1}集',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: isCurrent
                                      ? colorScheme.onPrimaryContainer
                                      : colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            title: Text(
                              chTitle,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: isCurrent
                                    ? FontWeight.w700
                                    : FontWeight.normal,
                                color: isCurrent ? colorScheme.primary : null,
                              ),
                            ),
                            subtitle: ch.publishedAt != null
                                ? Text(
                                    ch.publishedAt!,
                                    style: const TextStyle(fontSize: 11),
                                  )
                                : null,
                            onTap: () {
                              Navigator.of(sheetCtx).pop();
                              _loadChapter(idx, targetSection: 0);
                            },
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _handleKeyEvent(KeyEvent event, NovelReadingMode mode) {
    if (event is! KeyDownEvent) return;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (_showControls) {
        _toggleControls();
      } else {
        Navigator.of(context).maybePop();
      }
      return;
    }
    if (mode == NovelReadingMode.paged) {
      final totalPages = _cachedPages.length;
      if (key == LogicalKeyboardKey.arrowRight ||
          key == LogicalKeyboardKey.pageDown ||
          key == LogicalKeyboardKey.space) {
        _turnNextPage(totalPages);
      } else if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.pageUp) {
        _turnPrevPage(totalPages);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsProvider = context.watch<SettingsProvider>();
    final settings = settingsProvider.settings;
    final preferTrad = settings.preferTraditionalChinese;
    final novelMode = settings.novelReadingMode;
    final palette = _paletteFor(settings.novelReaderTheme);
    final sections = _content?.sections ?? const <NovelSection>[];
    final currentSection = sections.isNotEmpty
        ? sections[_sectionIndex.clamp(0, sections.length - 1)]
        : null;
    final dimmerAlpha = ((1.0 - settings.brightness) * 0.72).clamp(0.0, 0.72);
    final displayBookTitle = _tx(widget.manga.title, preferTrad);
    final displayChapterTitle = _tx(_currentChapter.title, preferTrad);
    final displaySectionTitle =
        currentSection != null ? _tx(currentSection.title, preferTrad) : '';
    final totalPages = _cachedPages.isEmpty ? 1 : _cachedPages.length;
    final safePageIdx = _pageIndex.clamp(0, totalPages - 1);
    final showVolumePages = settings.novelShowVolumeTotalPages;
    final displayTotalPages =
        showVolumePages ? _volumeTotalPages : totalPages;
    final displayPageIdx = showVolumePages
        ? _volumeGlobalPageIndex(_sectionIndex, safePageIdx)
            .clamp(0, displayTotalPages - 1)
        : safePageIdx;

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (ev) => _handleKeyEvent(ev, novelMode),
      child: Scaffold(
        backgroundColor: palette.bg,
        body: Stack(
          children: [
            // Main Reading Surface (Paged or Scroll)
            Positioned.fill(
              child: _buildReaderBody(
                palette: palette,
                settings: settings,
                currentSection: currentSection,
                totalSections: sections.length,
                preferTrad: preferTrad,
                displayChapterTitle: displayChapterTitle,
                displaySectionTitle: displaySectionTitle,
              ),
            ),

            // Software brightness dimmer
            if (dimmerAlpha > 0.01)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    color: Colors.black.withValues(alpha: dimmerAlpha),
                  ),
                ),
              ),

            // Subtle corner menu button when HUD is hidden (failsafe so users can ALWAYS open settings)
            if (!_showControls && !_isLoading)
              Positioned(
                top: 8,
                right: 10,
                child: SafeArea(
                  child: Material(
                    color: palette.surface.withValues(alpha: 0.75),
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      key: const ValueKey('novel_reader_floating_menu_btn'),
                      borderRadius: BorderRadius.circular(18),
                      onTap: _toggleControls,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.tune_rounded,
                              size: 15,
                              color: palette.secondary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '設定',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: palette.secondary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // Minimal persistent footer indicator when HUD is hidden (tapping it also opens settings)
            if (!_showControls && !_isLoading && currentSection != null)
              Positioned(
                left: 14,
                right: 14,
                bottom: 6,
                child: SafeArea(
                  top: false,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggleControls,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '$displayChapterTitle · $displaySectionTitle',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: palette.secondary.withValues(alpha: 0.8),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            novelMode == NovelReadingMode.paged
                                ? (showVolumePages
                                    ? '整卷 第 ${displayPageIdx + 1}/$displayTotalPages 頁'
                                    : (sections.length > 1
                                        ? '第 ${safePageIdx + 1}/$totalPages 頁 · ${_sectionIndex + 1}/${sections.length} 節'
                                        : '第 ${safePageIdx + 1}/$totalPages 頁'))
                                : '第 ${_sectionIndex + 1}/${sections.length} 節',
                            style: TextStyle(
                              fontSize: 11,
                              color: palette.secondary.withValues(alpha: 0.8),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

            // Top HUD bar (with compact icon toggles for 頁數 / 光暗 / 底色 / 字型)
            if (_showControls)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  key: const ValueKey('novel_reader_top_hud'),
                  color: Colors.black.withValues(alpha: 0.90),
                  child: SafeArea(
                    bottom: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 6, 10, 4),
                          child: Row(
                            children: [
                              IconButton(
                                color: Colors.white,
                                icon: const Icon(Icons.arrow_back_rounded),
                                onPressed: () => Navigator.of(context).pop(),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      displayBookTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      currentSection != null
                                          ? '第 ${_chapterIndex + 1}/${widget.chapters.length} 卷 · $displayChapterTitle · $displaySectionTitle'
                                          : '第 ${_chapterIndex + 1}/${widget.chapters.length} 卷 · $displayChapterTitle',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              // 1-tap 繁 / 簡 conversion button
                              Material(
                                color: preferTrad
                                    ? Theme.of(context)
                                        .colorScheme
                                        .primary
                                        .withValues(alpha: 0.25)
                                    : Colors.white12,
                                borderRadius: BorderRadius.circular(16),
                                child: InkWell(
                                  key: const ValueKey(
                                    'novel_reader_script_toggle_btn',
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () {
                                    _cachedPaginationKey = '';
                                    _cachedVolumeKey = '';
                                    settingsProvider.toggleTraditionalChinese();
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    child: Text(
                                      preferTrad ? '繁體' : '簡體',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // Top quick-setting icon bar: 頁數 / 光暗 / 底色 / 字型
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: _TopHudIconButton(
                                  key: const ValueKey('novel_hud_pages_btn'),
                                  icon: Icons.format_list_numbered_rounded,
                                  label: showVolumePages ? '整卷頁數' : '頁數',
                                  active:
                                      _activeHudPanel == _NovelHudPanel.pages,
                                  onTap: () =>
                                      _toggleHudPanel(_NovelHudPanel.pages),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _TopHudIconButton(
                                  key:
                                      const ValueKey('novel_hud_brightness_btn'),
                                  icon: Icons.brightness_6_outlined,
                                  label: '光暗',
                                  active: _activeHudPanel ==
                                      _NovelHudPanel.brightness,
                                  onTap: () => _toggleHudPanel(
                                    _NovelHudPanel.brightness,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _TopHudIconButton(
                                  key: const ValueKey('novel_hud_theme_btn'),
                                  icon: Icons.palette_outlined,
                                  label: '底色',
                                  active:
                                      _activeHudPanel == _NovelHudPanel.theme,
                                  onTap: () =>
                                      _toggleHudPanel(_NovelHudPanel.theme),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: _TopHudIconButton(
                                  key:
                                      const ValueKey('novel_hud_typography_btn'),
                                  icon: Icons.text_fields_rounded,
                                  label: '字型',
                                  active: _activeHudPanel ==
                                      _NovelHudPanel.typography,
                                  onTap: () => _toggleHudPanel(
                                    _NovelHudPanel.typography,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // On-demand sub-panel (only displayed when its top icon is tapped)
                        if (_activeHudPanel != null)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
                            decoration: const BoxDecoration(
                              border: Border(
                                top: BorderSide(color: Colors.white12),
                              ),
                            ),
                            child: _buildActiveHudSubPanel(
                              settings: settings,
                              settingsProvider: settingsProvider,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),

            // Floating page preview card while scrubbing the Novel page slider
            if (_showControls &&
                novelMode == NovelReadingMode.paged &&
                displayTotalPages > 1)
              Positioned(
                left: 0,
                right: 0,
                bottom: 132,
                child: IgnorePointer(
                  child: SafeArea(
                    top: false,
                    child: ValueListenableBuilder<int?>(
                      valueListenable: _sliderPreviewPageNotifier,
                      builder: (context, previewIdx, _) {
                        if (previewIdx == null) return const SizedBox.shrink();
                        final safePreview =
                            previewIdx.clamp(0, displayTotalPages - 1);
                        final desc = _describePreviewPage(
                          targetIndex: safePreview,
                          showVolumePages: showVolumePages,
                          preferTrad: preferTrad,
                        );
                        return Center(
                          child: NovelPagePreviewCard(
                            pageNumber: safePreview + 1,
                            totalPages: displayTotalPages,
                            isVolumeMode: showVolumePages,
                            sectionTitle: desc.sectionTitle,
                            snippet: desc.snippet,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),

            // Bottom HUD bar (compact: optional Page Slider + Reading Mode & 章節 button;
            // chapter slider and 上一卷/下一卷 buttons are intentionally hidden)
            if (_showControls)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  key: const ValueKey('novel_reader_bottom_hud'),
                  color: Colors.black.withValues(alpha: 0.90),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Page slider in Paged mode (single section or whole volume;
                          // shows floating preview while dragging and jumps on release)
                          if (novelMode == NovelReadingMode.paged &&
                              displayTotalPages > 1) ...[
                            ValueListenableBuilder<int?>(
                              valueListenable: _sliderPreviewPageNotifier,
                              builder: (context, previewIdx, _) {
                                final activeIdx = (previewIdx ?? displayPageIdx)
                                    .clamp(0, displayTotalPages - 1);
                                return Row(
                                  children: [
                                    Text(
                                      showVolumePages ? '整卷頁數' : '頁數',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                    Expanded(
                                      child: Slider(
                                        key: const ValueKey(
                                          'novel_reader_page_slider',
                                        ),
                                        value: activeIdx.toDouble(),
                                        min: 0,
                                        max: (displayTotalPages - 1).toDouble(),
                                        divisions: displayTotalPages - 1,
                                        onChangeStart: (v) {
                                          _sliderPreviewPageNotifier.value =
                                              v.round();
                                        },
                                        onChanged: (v) {
                                          _sliderPreviewPageNotifier.value =
                                              v.round();
                                        },
                                        onChangeEnd: (v) {
                                          final target = v.round();
                                          _sliderPreviewPageNotifier.value =
                                              null;
                                          if (showVolumePages) {
                                            _jumpToVolumeGlobalPage(
                                              target,
                                              totalPages,
                                            );
                                          } else {
                                            _goToPage(target, totalPages);
                                          }
                                        },
                                      ),
                                    ),
                                    Text(
                                      '${activeIdx + 1}/$displayTotalPages',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 6),
                          ],

                          // Reading Mode switcher (翻頁 / 條頁拉動) + bottom 章節 button
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: _HudModeChip(
                                  key: const ValueKey('novel_mode_paged_btn'),
                                  icon: Icons.auto_stories_rounded,
                                  label: '翻頁模式',
                                  selected: novelMode == NovelReadingMode.paged,
                                  onTap: () => settingsProvider
                                      .setNovelReadingMode(
                                          NovelReadingMode.paged),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 3,
                                child: _HudModeChip(
                                  key: const ValueKey('novel_mode_scroll_btn'),
                                  icon: Icons.view_day_rounded,
                                  label: '條頁拉動',
                                  selected:
                                      novelMode == NovelReadingMode.scroll,
                                  onTap: () => settingsProvider
                                      .setNovelReadingMode(
                                          NovelReadingMode.scroll),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: _HudModeChip(
                                  key: const ValueKey('novel_bottom_chapters_btn'),
                                  icon: Icons.toc_rounded,
                                  label: '章節',
                                  selected: false,
                                  onTap: _showTocSheet,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildReaderBody({
    required ({Color bg, Color text, Color secondary, Color surface}) palette,
    required ReaderSettings settings,
    required NovelSection? currentSection,
    required int totalSections,
    required bool preferTrad,
    required String displayChapterTitle,
    required String displaySectionTitle,
  }) {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '正在載入「$displayChapterTitle」...',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.secondary),
              ),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 42,
                color: palette.secondary,
              ),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.text),
              ),
              const SizedBox(height: 14),
              FilledButton.tonal(
                onPressed: () => _loadChapter(
                  _chapterIndex,
                  targetSection: _sectionIndex,
                ),
                child: const Text('重新載入'),
              ),
            ],
          ),
        ),
      );
    }

    if (currentSection == null) {
      return Center(
        child: Text(
          '本章節暫無可顯示的文字內容',
          style: TextStyle(color: palette.secondary),
        ),
      );
    }

    final displayBodyText = _tx(currentSection.text, preferTrad);
    final bodyStyle = TextStyle(
      fontSize: settings.novelFontSize,
      height: settings.novelLineHeight,
      color: palette.text,
      letterSpacing: 0.3,
    );

    if (settings.novelReadingMode == NovelReadingMode.paged) {
      return SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxColWidth = constraints.maxWidth.clamp(0.0, 720.0);
            const hPad = 22.0;
            const topPad = 36.0;
            const bottomPad = 36.0;
            final textWidth = (maxColWidth - hPad * 2).clamp(160.0, 700.0);
            final textHeight =
                (constraints.maxHeight - topPad - bottomPad).clamp(140.0, 2000.0);

            final pages = _resolvePages(
              section: currentSection,
              displayText: displayBodyText,
              bodyStyle: bodyStyle,
              pageWidth: textWidth,
              pageHeight: textHeight,
              preferTrad: preferTrad,
            );

            if (settings.novelShowVolumeTotalPages && _content != null) {
              _ensureVolumePageCounts(
                sections: _content!.sections,
                bodyStyle: bodyStyle,
                pageWidth: textWidth,
                pageHeight: textHeight,
                preferTrad: preferTrad,
              );
            }

            return GestureDetector(
              key: const ValueKey('novel_paged_surface'),
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                final width = MediaQuery.of(context).size.width;
                final dx = details.globalPosition.dx;
                if (_showControls) {
                  _toggleControls();
                  return;
                }
                if (dx < width * 0.28) {
                  _turnPrevPage(pages.length);
                } else if (dx > width * 0.72) {
                  _turnNextPage(pages.length);
                } else {
                  _toggleControls();
                }
              },
              child: PageView.builder(
                controller: _pageController,
                itemCount: pages.length,
                onPageChanged: (idx) {
                  setState(() => _pageIndex = idx);
                },
                itemBuilder: (context, idx) {
                  final slice = pages[idx];
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          hPad,
                          topPad,
                          hPad,
                          bottomPad,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (slice.isFirstPageOfSection) ...[
                              Text(
                                displaySectionTitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: settings.novelFontSize + 3,
                                  fontWeight: FontWeight.w700,
                                  color: palette.text,
                                  height: 1.3,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '$displayChapterTitle · 第 ${_sectionIndex + 1}/$totalSections 節',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: palette.secondary,
                                ),
                              ),
                              Divider(
                                height: 18,
                                color: palette.secondary.withValues(alpha: 0.25),
                              ),
                            ],
                            Expanded(
                              child: slice.isImagePage
                                  ? Center(
                                      child: MangaCoverImage(
                                        imageUrl: slice.imageUrl!,
                                        headers:
                                            _content?.imageHeaders ?? const {},
                                        fit: BoxFit.contain,
                                        borderRadius: 8,
                                      ),
                                    )
                                  : Text(
                                      slice.text,
                                      style: bodyStyle,
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      );
    }

    // Vertical scroll mode (條頁拉動) — uses standard Text (not SelectableText)
    // so tapping anywhere in the reading area reliably opens settings!
    final hasPrevSection = _sectionIndex > 0;
    final hasNextSection = _sectionIndex + 1 < totalSections;

    return SafeArea(
      child: GestureDetector(
        key: const ValueKey('novel_scroll_surface'),
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          final size = MediaQuery.of(context).size;
          final dy = details.globalPosition.dy;
          if (_showControls ||
              (dy >= size.height * 0.15 && dy <= size.height * 0.85)) {
            _toggleControls();
          }
        },
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SingleChildScrollView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(22, 34, 22, 64),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    displaySectionTitle,
                    style: TextStyle(
                      fontSize: settings.novelFontSize + 4,
                      fontWeight: FontWeight.w700,
                      color: palette.text,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '$displayChapterTitle  ·  第 ${_sectionIndex + 1} / $totalSections 節',
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.secondary,
                    ),
                  ),
                  Divider(
                    height: 28,
                    color: palette.secondary.withValues(alpha: 0.25),
                  ),
                  if (currentSection.isImage)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: MangaCoverImage(
                        imageUrl: currentSection.imageUrl!,
                        headers: _content?.imageHeaders ?? const {},
                        fit: BoxFit.contain,
                        borderRadius: 8,
                      ),
                    )
                  else
                    Text(
                      displayBodyText,
                      style: bodyStyle,
                    ),
                  if (totalSections > 1) ...[
                    const SizedBox(height: 36),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: hasPrevSection
                                ? () => _goToSection(_sectionIndex - 1)
                                : null,
                            icon: const Icon(Icons.chevron_left_rounded),
                            label: const Text('上一節'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: hasNextSection
                                ? () => _goToSection(_sectionIndex + 1)
                                : null,
                            icon: const Icon(Icons.chevron_right_rounded),
                            label: const Text('下一節'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActiveHudSubPanel({
    required ReaderSettings settings,
    required SettingsProvider settingsProvider,
  }) {
    switch (_activeHudPanel) {
      case _NovelHudPanel.pages:
        final showVolume = settings.novelShowVolumeTotalPages;
        return Column(
          key: const ValueKey('novel_panel_pages'),
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '頁數顯示設定',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _HudModeChip(
                    key: const ValueKey('novel_pages_mode_section_btn'),
                    icon: Icons.article_outlined,
                    label: '單節頁數',
                    selected: !showVolume,
                    onTap: () =>
                        settingsProvider.setNovelShowVolumeTotalPages(false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _HudModeChip(
                    key: const ValueKey('novel_pages_mode_volume_btn'),
                    icon: Icons.menu_book_rounded,
                    label: '整卷總頁數',
                    selected: showVolume,
                    onTap: () {
                      _cachedVolumeKey = '';
                      settingsProvider.setNovelShowVolumeTotalPages(true);
                    },
                  ),
                ),
              ],
            ),
          ],
        );

      case _NovelHudPanel.brightness:
        return Row(
          key: const ValueKey('novel_panel_brightness'),
          children: [
            const Icon(
              Icons.brightness_6_outlined,
              color: Colors.white70,
              size: 18,
            ),
            const SizedBox(width: 6),
            const Text(
              '光暗',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            Expanded(
              child: Slider(
                value: settings.brightness,
                min: 0.25,
                max: 1.0,
                onChanged: settingsProvider.setBrightness,
              ),
            ),
            Text(
              '${(settings.brightness * 100).round()}%',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        );

      case _NovelHudPanel.theme:
        return Row(
          key: const ValueKey('novel_panel_theme'),
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: NovelReaderTheme.values.map((theme) {
            final selected = settings.novelReaderTheme == theme;
            final p = _paletteFor(theme);
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => settingsProvider.setNovelReaderTheme(theme),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(
                      color: p.bg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Colors.white24,
                        width: selected ? 2 : 1,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _themeLabel(theme),
                      style: TextStyle(
                        color: p.text,
                        fontSize: 12,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        );

      case _NovelHudPanel.typography:
        return Row(
          key: const ValueKey('novel_panel_typography'),
          children: [
            const Text(
              '字級',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              color: Colors.white,
              icon: const Icon(Icons.remove_circle_outline, size: 20),
              onPressed: () {
                _cachedPaginationKey = '';
                _cachedVolumeKey = '';
                settingsProvider.setNovelFontSize(settings.novelFontSize - 1);
              },
            ),
            Text(
              '${settings.novelFontSize.round()}',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              color: Colors.white,
              icon: const Icon(Icons.add_circle_outline, size: 20),
              onPressed: () {
                _cachedPaginationKey = '';
                _cachedVolumeKey = '';
                settingsProvider.setNovelFontSize(settings.novelFontSize + 1);
              },
            ),
            const Spacer(),
            const Text(
              '行距',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              color: Colors.white,
              icon: const Icon(Icons.remove_circle_outline, size: 20),
              onPressed: () {
                _cachedPaginationKey = '';
                _cachedVolumeKey = '';
                settingsProvider
                    .setNovelLineHeight(settings.novelLineHeight - 0.1);
              },
            ),
            Text(
              settings.novelLineHeight.toStringAsFixed(1),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              color: Colors.white,
              icon: const Icon(Icons.add_circle_outline, size: 20),
              onPressed: () {
                _cachedPaginationKey = '';
                _cachedVolumeKey = '';
                settingsProvider
                    .setNovelLineHeight(settings.novelLineHeight + 0.1);
              },
            ),
          ],
        );

      case null:
        return const SizedBox.shrink();
    }
  }
}

class _TopHudIconButton extends StatelessWidget {
  const _TopHudIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Material(
      color: active ? primary.withValues(alpha: 0.28) : Colors.white10,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active ? primary : Colors.white12,
              width: active ? 1.4 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color: active ? primary : Colors.white70,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? Colors.white : Colors.white70,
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

class _HudModeChip extends StatelessWidget {
  const _HudModeChip({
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
    final primary = Theme.of(context).colorScheme.primary;
    return Material(
      color: selected ? primary.withValues(alpha: 0.25) : Colors.white10,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? primary : Colors.white24,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? primary : Colors.white70,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? Colors.white : Colors.white70,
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
