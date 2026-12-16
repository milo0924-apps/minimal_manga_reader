import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/chapters/chapter_classifier.dart';
import '../../core/platform/external_url_launcher.dart';
import '../../core/platform/screen_orientation_helper.dart';
import '../../models/anime_video_source.dart';
import '../../models/chapter.dart';
import '../../models/manga.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/anime_video_view.dart';
import '../widgets/desktop_content_frame.dart';
import 'web_browser_screen.dart';

/// Dedicated in-app Anime Video Player screen.
///
/// Resolves each episode's direct video stream (`.m3u8` / `.mp4` / clean YouTube embed)
/// and plays it immediately in-app with episode switching, playback speed, fullscreen
/// landscape mode, and automatic watch-progress tracking—never jumping to the host webpage.
class AnimePlayerScreen extends StatefulWidget {
  const AnimePlayerScreen({
    super.key,
    required this.manga,
    required this.chapters,
    required this.initialChapterIndex,
  });

  final Manga manga;
  final List<Chapter> chapters;
  final int initialChapterIndex;

  @override
  State<AnimePlayerScreen> createState() => _AnimePlayerScreenState();
}

class _AnimePlayerScreenState extends State<AnimePlayerScreen> {
  static const List<double> _speedOptions = [0.75, 1.0, 1.25, 1.5, 2.0];

  late int _currentIndex;
  AnimeVideoSource? _videoSource;
  bool _isResolving = true;
  String? _error;
  bool _isFullscreen = false;
  bool _isLandscape = false;
  bool _hasSyncedInitialOrientation = false;
  bool _autoPlayNext = true;
  double _playbackRate = 1.0;
  int _reloadNonce = 0;

  Chapter get _currentEpisode => widget.chapters[_currentIndex];
  bool get _hasPrev => _currentIndex > 0;
  bool get _hasNext => _currentIndex < widget.chapters.length - 1;

  @override
  void initState() {
    super.initState();
    _currentIndex =
        widget.initialChapterIndex.clamp(0, widget.chapters.length - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadEpisode(_currentIndex);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hasSyncedInitialOrientation) {
      _hasSyncedInitialOrientation = true;
      final size = MediaQuery.sizeOf(context);
      _isLandscape = size.width > size.height;
    }
  }

  @override
  void dispose() {
    if (_isFullscreen || _isLandscape) {
      _restoreSystemUi();
    }
    super.dispose();
  }

  Future<void> _restoreSystemUi() async {
    if (kIsWeb) return;
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await ScreenOrientationHelper.reset();
  }

  Future<void> _applyOrientation({required bool landscape}) async {
    if (kIsWeb) return;
    if (landscape) {
      await ScreenOrientationHelper.setLandscape();
    } else {
      await ScreenOrientationHelper.setPortrait();
    }
  }

  /// Toggles fullscreen mode. On normal phones, entering fullscreen always
  /// defaults to Landscape (橫屏) for comfortable 16:9 viewing.
  Future<void> _toggleFullscreen() async {
    final nextFullscreen = !_isFullscreen;
    setState(() {
      _isFullscreen = nextFullscreen;
      _isLandscape = nextFullscreen;
    });
    if (kIsWeb) return;
    if (nextFullscreen) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await _applyOrientation(landscape: true);
    } else {
      await _restoreSystemUi();
    }
  }

  /// Explicit 1-tap Landscape ↔ Portrait screen rotation toggle available right
  /// on the player screen (both in normal view and in fullscreen mode).
  Future<void> _toggleOrientation() async {
    final nextLandscape = !_isLandscape;
    setState(() => _isLandscape = nextLandscape);
    if (kIsWeb) return;
    await _applyOrientation(landscape: nextLandscape);
  }

  Future<void> _loadEpisode(int index, {bool forceReload = false}) async {
    final safeIdx = index.clamp(0, widget.chapters.length - 1);
    final episode = widget.chapters[safeIdx];

    setState(() {
      _currentIndex = safeIdx;
      _isResolving = true;
      _error = null;
      if (forceReload) _reloadNonce++;
    });

    // Record watch progress & dismiss unread badges on Bookshelf.
    final latestPrimary =
        ChapterClassifier.pickLatestPrimaryChapter(widget.chapters);
    final isLatest = safeIdx >= widget.chapters.length - 1 ||
        (latestPrimary != null && latestPrimary.id == episode.id);
    final bookshelf = context.read<BookshelfProvider>();
    bookshelf.clearNewBadge(widget.manga);
    bookshelf.updateReadingProgress(
      manga: widget.manga,
      chapter: episode,
      pageIndex: 0,
      totalPages: 1,
      totalChapterCount: widget.chapters.length,
      latestChapterTitle: widget.chapters.last.title,
      isLatestChapter: isLatest,
    );

    try {
      final registry = context.read<SettingsProvider>().sourceRegistry;
      final source = registry.resolve(widget.manga.sourceId);
      final resolved = await source.getAnimeVideoSource(episode.url);
      if (!mounted || _currentIndex != safeIdx) return;
      setState(() {
        _videoSource = resolved;
        _isResolving = false;
      });
    } catch (e) {
      if (!mounted || _currentIndex != safeIdx) return;
      setState(() {
        _videoSource = null;
        _error = '$e';
        _isResolving = false;
      });
    }
  }

  void _handleEpisodeEnded() {
    if (!mounted || !_autoPlayNext || !_hasNext) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('即將自動播放下一集：${widget.chapters[_currentIndex + 1].title}'),
        duration: const Duration(seconds: 2),
      ),
    );
    _loadEpisode(_currentIndex + 1);
  }

  void _openFallbackWeb() {
    final url = _currentEpisode.url;
    if (kIsWeb) {
      ExternalUrlLauncher.openUrl(url);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WebBrowserScreen(
          initialUrl: url,
          isAnimeMode: true,
        ),
      ),
    );
  }

  Widget _buildVideoStage({required bool fullscreen}) {
    final Widget content;
    if (_isResolving) {
      content = const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: Colors.white),
              SizedBox(height: 12),
              Text(
                '正在解析影片串流…',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    } else if (_error != null || _videoSource == null) {
      content = ColoredBox(
        color: Colors.black,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: Colors.orangeAccent,
                  size: 40,
                ),
                const SizedBox(height: 10),
                Text(
                  _error ?? '無法解析此集影片串流',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () =>
                          _loadEpisode(_currentIndex, forceReload: true),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('重新載入'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _openFallbackWeb,
                      icon: const Icon(Icons.open_in_browser_rounded, size: 18),
                      label: const Text('備援網頁檢視'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    } else {
      content = AnimeVideoView(
        key: ValueKey('video_${_currentEpisode.id}_$_reloadNonce'),
        source: _videoSource!,
        playbackRate: _playbackRate,
        onEnded: _handleEpisodeEnded,
      );
    }

    if (fullscreen) {
      return Stack(
        fit: StackFit.expand,
        children: [
          content,
          Positioned(
            top: 10,
            left: 12,
            child: SafeArea(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Material(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      key: const ValueKey('anime_player_exit_fullscreen_btn'),
                      borderRadius: BorderRadius.circular(20),
                      onTap: _toggleFullscreen,
                      child: const Padding(
                        padding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.fullscreen_exit_rounded,
                              color: Colors.white,
                              size: 18,
                            ),
                            SizedBox(width: 4),
                            Text(
                              '退出全螢幕',
                              style:
                                  TextStyle(color: Colors.white, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(20),
                    child: InkWell(
                      key: const ValueKey(
                        'anime_player_fullscreen_orientation_btn',
                      ),
                      borderRadius: BorderRadius.circular(20),
                      onTap: _toggleOrientation,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.screen_rotation_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              _isLandscape ? '切換直屏' : '切換橫屏',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final size = MediaQuery.of(context).size;
    final maxByWidth = size.width >= 900 ? 600.0 : 420.0;
    final maxPlayerHeight = (size.height * 0.56).clamp(180.0, maxByWidth);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxPlayerHeight),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            content,
            if (!kIsWeb)
              Positioned(
                top: 8,
                right: 8,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Material(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        key: const ValueKey(
                          'anime_player_overlay_orientation_btn',
                        ),
                        borderRadius: BorderRadius.circular(18),
                        onTap: _toggleOrientation,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.screen_rotation_rounded,
                                color: Colors.white,
                                size: 15,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _isLandscape ? '直屏' : '橫屏',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Material(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        key: const ValueKey(
                          'anime_player_overlay_fullscreen_btn',
                        ),
                        borderRadius: BorderRadius.circular(18),
                        onTap: _toggleFullscreen,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.fullscreen_rounded,
                                color: Colors.white,
                                size: 16,
                              ),
                              SizedBox(width: 3),
                              Text(
                                '橫屏全螢幕',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final supportsSpeed = _videoSource?.supportsPlaybackSpeed ?? false;

    if (_isFullscreen) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _toggleFullscreen();
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: _buildVideoStage(fullscreen: true),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.manga.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            Text(
              _currentEpisode.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          if (supportsSpeed)
            PopupMenuButton<double>(
              key: const ValueKey('anime_player_speed_menu'),
              tooltip: '播放速度',
              onSelected: (rate) => setState(() => _playbackRate = rate),
              itemBuilder: (_) => _speedOptions
                  .map(
                    (r) => CheckedPopupMenuItem<double>(
                      value: r,
                      checked: (_playbackRate - r).abs() < 0.01,
                      child: Text('${r}x'),
                    ),
                  )
                  .toList(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Center(
                  child: Text(
                    '${_playbackRate}x',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ),
            ),
          IconButton(
            key: const ValueKey('anime_player_orientation_btn'),
            tooltip: _isLandscape ? '切換直屏' : '切換橫屏',
            icon: const Icon(Icons.screen_rotation_rounded),
            onPressed: _toggleOrientation,
          ),
          IconButton(
            key: const ValueKey('anime_player_reload_btn'),
            tooltip: '重新載入影片',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _loadEpisode(_currentIndex, forceReload: true),
          ),
          IconButton(
            key: const ValueKey('anime_player_fullscreen_btn'),
            tooltip: '橫屏全螢幕播放',
            icon: const Icon(Icons.fullscreen_rounded),
            onPressed: _toggleFullscreen,
          ),
        ],
      ),
      body: DesktopContentFrame(
        maxWidth: 1140,
        child: Column(
          children: [
            _buildVideoStage(fullscreen: false),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerLow,
                border: Border(
                  bottom: BorderSide(color: colorScheme.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('anime_player_prev_btn'),
                    onPressed:
                        _hasPrev ? () => _loadEpisode(_currentIndex - 1) : null,
                    icon: const Icon(Icons.skip_previous_rounded, size: 18),
                    label: const Text('上一集'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Center(
                      child: Text(
                        '第 ${_currentIndex + 1} / ${widget.chapters.length} 集',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const ValueKey('anime_player_next_btn'),
                    onPressed:
                        _hasNext ? () => _loadEpisode(_currentIndex + 1) : null,
                    icon: const Icon(Icons.skip_next_rounded, size: 18),
                    label: const Text('下一集'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(
                children: [
                  Text(
                    '選集（共 ${widget.chapters.length} 集）',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  if (supportsSpeed)
                    FilterChip(
                      label: const Text('自動連播', style: TextStyle(fontSize: 12)),
                      selected: _autoPlayNext,
                      onSelected: (v) => setState(() => _autoPlayNext = v),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  final cols = w >= 900 ? 6 : (w >= 600 ? 5 : 3);
                  return GridView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      mainAxisExtent: 44,
                    ),
                    itemCount: widget.chapters.length,
                    itemBuilder: (context, index) {
                      final ep = widget.chapters[index];
                      final isCurrent = index == _currentIndex;
                      return Material(
                        color: isCurrent
                            ? colorScheme.primaryContainer
                            : colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          key: ValueKey('anime_ep_tile_$index'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _loadEpisode(index),
                          child: Container(
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isCurrent
                                    ? colorScheme.primary
                                    : colorScheme.outlineVariant
                                        .withValues(alpha: 0.4),
                                width: isCurrent ? 1.5 : 1,
                              ),
                            ),
                            child: Text(
                              ep.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: isCurrent
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isCurrent
                                    ? colorScheme.onPrimaryContainer
                                    : colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
