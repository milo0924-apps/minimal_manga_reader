import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/chapters/chapter_classifier.dart';
import '../../models/chapter.dart';
import '../../models/manga.dart';
import '../../models/novel_content.dart';
import '../../models/reader_settings.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/manga_cover_image.dart';

/// Minimalist Light Novel reader supporting UTF-8/GBK text volumes, inline
/// illustrations, sub-chapter TOC, reading themes (Dark/Sepia/Light/Sage),
/// font size & line-height adjustments, Z Fold 6 centered typography column,
/// and Hive reading progress persistence.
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

class _NovelReaderScreenState extends State<NovelReaderScreen> {
  final ScrollController _scrollController = ScrollController();

  late int _chapterIndex;
  late int _sectionIndex;
  NovelChapterContent? _content;
  bool _isLoading = true;
  String? _error;
  bool _showControls = false;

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
    super.dispose();
  }

  Future<void> _loadChapter(int chapterIdx, {int targetSection = 0}) async {
    setState(() {
      _chapterIndex = chapterIdx;
      _isLoading = true;
      _error = null;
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
          : targetSection.clamp(0, loaded.sections.length - 1);

      setState(() {
        _content = loaded;
        _sectionIndex = safeSection;
        _isLoading = false;
      });
      _scrollToTop();
      _persistProgress();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '載入輕小說章節失敗：$e';
        _isLoading = false;
      });
    }
  }

  void _scrollToTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    });
  }

  void _goToSection(int index) {
    final sections = _content?.sections ?? const <NovelSection>[];
    if (sections.isEmpty) return;
    final target = index.clamp(0, sections.length - 1);
    if (target == _sectionIndex) return;
    setState(() => _sectionIndex = target);
    _scrollToTop();
    _persistProgress();
  }

  void _goPrevSectionOrVolume() {
    if (_sectionIndex > 0) {
      _goToSection(_sectionIndex - 1);
    } else if (_chapterIndex > 0) {
      _loadChapter(_chapterIndex - 1, targetSection: 0);
    }
  }

  void _goNextSectionOrVolume() {
    final total = _content?.sections.length ?? 0;
    if (_sectionIndex + 1 < total) {
      _goToSection(_sectionIndex + 1);
    } else if (_chapterIndex + 1 < widget.chapters.length) {
      _loadChapter(_chapterIndex + 1, targetSection: 0);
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
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) {
        return DefaultTabController(
          length: 2,
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.65,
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
                          : ListView.builder(
                              itemCount: sections.length,
                              itemBuilder: (ctx, idx) {
                                final sec = sections[idx];
                                final isCurrent = idx == _sectionIndex;
                                return ListTile(
                                  dense: true,
                                  leading: Icon(
                                    sec.isImage
                                        ? Icons.image_outlined
                                        : Icons.article_outlined,
                                    size: 18,
                                    color: isCurrent
                                        ? Theme.of(context).colorScheme.primary
                                        : null,
                                  ),
                                  title: Text(
                                    sec.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: isCurrent
                                          ? FontWeight.w700
                                          : FontWeight.normal,
                                      color: isCurrent
                                          ? Theme.of(context)
                                              .colorScheme
                                              .primary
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
                      ListView.builder(
                        itemCount: widget.chapters.length,
                        itemBuilder: (ctx, idx) {
                          final ch = widget.chapters[idx];
                          final isCurrent = idx == _chapterIndex;
                          return ListTile(
                            dense: true,
                            title: Text(
                              ch.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: isCurrent
                                    ? FontWeight.w700
                                    : FontWeight.normal,
                                color: isCurrent
                                    ? Theme.of(context).colorScheme.primary
                                    : null,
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

  @override
  Widget build(BuildContext context) {
    final settingsProvider = context.watch<SettingsProvider>();
    final settings = settingsProvider.settings;
    final palette = _paletteFor(settings.novelReaderTheme);
    final sections = _content?.sections ?? const <NovelSection>[];
    final currentSection =
        sections.isNotEmpty ? sections[_sectionIndex.clamp(0, sections.length - 1)] : null;
    final dimmerAlpha = ((1.0 - settings.brightness) * 0.72).clamp(0.0, 0.72);

    return Scaffold(
      backgroundColor: palette.bg,
      body: Stack(
        children: [
          // Main Reading Surface
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTapUp: (details) {
              final size = MediaQuery.of(context).size;
              final dy = details.globalPosition.dy;
              final inCenterBand =
                  dy >= size.height * 0.22 && dy <= size.height * 0.78;
              if (inCenterBand) {
                setState(() => _showControls = !_showControls);
              }
            },
            child: _buildReaderBody(
              palette: palette,
              settings: settings,
              currentSection: currentSection,
              totalSections: sections.length,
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

          // Minimal persistent footer indicator when HUD is hidden
          if (!_showControls && !_isLoading && currentSection != null)
            Positioned(
              left: 16,
              right: 16,
              bottom: 8,
              child: IgnorePointer(
                child: SafeArea(
                  top: false,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_currentChapter.title} · ${currentSection.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: palette.secondary.withValues(alpha: 0.75),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${_sectionIndex + 1} / ${sections.length}',
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.secondary.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Top HUD bar
          if (_showControls)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                color: Colors.black.withValues(alpha: 0.86),
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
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
                                widget.manga.title,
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
                                    ? '${_currentChapter.title} · ${currentSection.title}'
                                    : _currentChapter.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: '章節目錄',
                          color: Colors.white,
                          icon: const Icon(Icons.toc_rounded),
                          onPressed: _showTocSheet,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // Bottom HUD bar
          if (_showControls)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                color: Colors.black.withValues(alpha: 0.88),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Section slider
                        if (sections.length > 1)
                          Row(
                            children: [
                              const Text(
                                '章節',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                              Expanded(
                                child: Slider(
                                  value: _sectionIndex.toDouble().clamp(
                                        0,
                                        (sections.length - 1).toDouble(),
                                      ),
                                  min: 0,
                                  max: (sections.length - 1).toDouble(),
                                  divisions: sections.length - 1,
                                  onChanged: (v) => _goToSection(v.round()),
                                ),
                              ),
                              Text(
                                '${_sectionIndex + 1}/${sections.length}',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),

                        // Brightness slider
                        Row(
                          children: [
                            const Icon(
                              Icons.brightness_6_outlined,
                              color: Colors.white70,
                              size: 18,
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
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),

                        // Font size & Line height
                        Row(
                          children: [
                            const Text(
                              '字級',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              color: Colors.white,
                              icon: const Icon(Icons.remove_circle_outline, size: 20),
                              onPressed: () => settingsProvider.setNovelFontSize(
                                settings.novelFontSize - 1,
                              ),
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
                              onPressed: () => settingsProvider.setNovelFontSize(
                                settings.novelFontSize + 1,
                              ),
                            ),
                            const Spacer(),
                            const Text(
                              '行距',
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              color: Colors.white,
                              icon: const Icon(Icons.remove_circle_outline, size: 20),
                              onPressed: () => settingsProvider.setNovelLineHeight(
                                settings.novelLineHeight - 0.1,
                              ),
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
                              onPressed: () => settingsProvider.setNovelLineHeight(
                                settings.novelLineHeight + 0.1,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 6),

                        // Theme chips
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: NovelReaderTheme.values.map((theme) {
                            final selected = settings.novelReaderTheme == theme;
                            final p = _paletteFor(theme);
                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 3),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () =>
                                      settingsProvider.setNovelReaderTheme(theme),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: p.bg,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: selected
                                            ? Theme.of(context)
                                                .colorScheme
                                                .primary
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
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),

                        const SizedBox(height: 8),

                        // Prev / Next volume controls
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TextButton.icon(
                              onPressed: _chapterIndex > 0
                                  ? () => _loadChapter(
                                        _chapterIndex - 1,
                                        targetSection: 0,
                                      )
                                  : null,
                              icon: const Icon(Icons.skip_previous_rounded, size: 18),
                              label: const Text('上一卷'),
                            ),
                            TextButton.icon(
                              onPressed: _showTocSheet,
                              icon: const Icon(Icons.menu_book_outlined, size: 18),
                              label: const Text('目錄'),
                            ),
                            TextButton.icon(
                              onPressed: _chapterIndex + 1 < widget.chapters.length
                                  ? () => _loadChapter(
                                        _chapterIndex + 1,
                                        targetSection: 0,
                                      )
                                  : null,
                              icon: const Icon(Icons.skip_next_rounded, size: 18),
                              label: const Text('下一卷'),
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
    );
  }

  Widget _buildReaderBody({
    required ({Color bg, Color text, Color secondary, Color surface}) palette,
    required ReaderSettings settings,
    required NovelSection? currentSection,
    required int totalSections,
  }) {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              '正在載入「${_currentChapter.title}」...',
              style: TextStyle(color: palette.secondary),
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
              Icon(Icons.error_outline_rounded, size: 42, color: palette.secondary),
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

    final hasPrev = _sectionIndex > 0 || _chapterIndex > 0;
    final hasNext = _sectionIndex + 1 < totalSections ||
        _chapterIndex + 1 < widget.chapters.length;
    final nextLabel = (_sectionIndex + 1 < totalSections) ? '下一節' : '下一卷';
    final prevLabel = (_sectionIndex > 0) ? '上一節' : '上一卷';

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 64),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  currentSection.title,
                  style: TextStyle(
                    fontSize: settings.novelFontSize + 4,
                    fontWeight: FontWeight.w700,
                    color: palette.text,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${_currentChapter.title}  ·  第 ${_sectionIndex + 1} / $totalSections 節',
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
                  SelectableText(
                    currentSection.text,
                    style: TextStyle(
                      fontSize: settings.novelFontSize,
                      height: settings.novelLineHeight,
                      color: palette.text,
                      letterSpacing: 0.3,
                    ),
                  ),
                const SizedBox(height: 36),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: hasPrev ? _goPrevSectionOrVolume : null,
                        icon: const Icon(Icons.chevron_left_rounded),
                        label: Text(prevLabel),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: hasNext ? _goNextSectionOrVolume : null,
                        icon: const Icon(Icons.chevron_right_rounded),
                        label: Text(nextLabel),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
