import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/chapters/chapter_classifier.dart';
import '../../core/network/web_proxy.dart';
import '../../core/reader/reader_page_prefetcher.dart';
import '../../core/reader/reading_mode_detector.dart';
import '../../models/chapter.dart';
import '../../models/manga.dart';
import '../../models/manga_page.dart';
import '../../models/reader_settings.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/download_provider.dart';
import '../../providers/settings_provider.dart';
import '../widgets/local_file_image.dart';
import '../widgets/manga_page_image.dart';
import '../widgets/no_wheel_zoom_interactive_viewer.dart';
import '../widgets/reader_page_preview_card.dart';
import '../widgets/reader_zoomable_page.dart';

class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.manga,
    required this.chapters,
    required this.initialChapterIndex,
    this.initialPageIndex = 0,
    this.preloadedPages,
    this.saveProgress = true,
  });

  final Manga manga;
  final List<Chapter> chapters;
  final int initialChapterIndex;
  final int initialPageIndex;

  /// Optional pre-extracted pages (e.g. from the visible [WebBrowserScreen]).
  final List<MangaPage>? preloadedPages;

  /// Set false for ad-hoc webpage extractions so Bookshelf/History stays clean.
  final bool saveProgress;

  /// Computes the effective reading column width for Webtoon mode.
  /// Optimized for large foldables like Samsung Galaxy Z Fold 6 and desktop screens.
  static double resolveWebtoonWidth(
    Size viewport,
    ReaderSettings settings,
  ) {
    final isWideDesktop = viewport.width >= 840;
    switch (settings.webtoonAspectMode) {
      case WebtoonAspectMode.fullWidth:
        // On ultrawide desktop monitors (>= 1100dp), cap comfortable reading width
        // to avoid giant unreadable stretched panels while keeping phones & foldables 100%.
        return viewport.width >= 1100 ? 920.0 : viewport.width;
      case WebtoonAspectMode.ratio4x3:
        final maxW = isWideDesktop ? 720.0 : viewport.width;
        return (viewport.height * 3 / 4).clamp(240.0, maxW.clamp(240.0, viewport.width));
      case WebtoonAspectMode.ratio9x16:
        final maxW = isWideDesktop ? 560.0 : viewport.width;
        return (viewport.height * 9 / 16).clamp(240.0, maxW.clamp(240.0, viewport.width));
      case WebtoonAspectMode.custom:
        return (viewport.width * settings.webtoonWidthFraction)
            .clamp(240.0, viewport.width);
    }
  }

  /// Returns true only when a single tap lands in the center zone
  /// (middle 40% horizontally and vertically: 30%..70% of width & height)
  /// so scrolling/holding near edges in Webtoon mode never triggers the HUD.
  static bool isWebtoonCenterTap(Offset position, Size viewport) {
    if (viewport.width <= 0 || viewport.height <= 0) return false;
    final inHorizontalCenter = position.dx >= viewport.width * 0.3 &&
        position.dx <= viewport.width * 0.7;
    final inVerticalCenter = position.dy >= viewport.height * 0.3 &&
        position.dy <= viewport.height * 0.7;
    return inHorizontalCenter && inVerticalCenter;
  }

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  late int _chapterIndex;
  late int _currentPageIndex;

  List<MangaPage> _pages = const [];
  bool _isLoading = true;
  bool _isOfflineChapter = false;
  String? _error;

  bool _showOverlay = false;
  bool _isCurrentPageZoomed = false;
  bool _isMangaMultiTouch = false;
  final ValueNotifier<int?> _sliderPreviewPageNotifier =
      ValueNotifier<int?>(null);
  final ValueNotifier<String?> _edgeChapterHintNotifier =
      ValueNotifier<String?>(null);
  bool _hasShownLastPagePrompt = false;
  DateTime? _lastPagePromptAt;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>?
      _lastPageSnackController;
  Timer? _lastPageSnackDismissTimer;
  bool _edgeGestureStartedAtFirst = false;
  bool _edgeGestureStartedAtLast = false;
  double _edgePullForward = 0.0;
  double _edgePullBackward = 0.0;
  bool _edgeSwitchTriggered = false;
  ReadingMode? _sessionReadingMode;
  bool _autoSwitchedNoticePending = false;
  bool _userManuallyOverrodeMode = false;
  bool _hasProbedImageAspect = false;

  // Auto-scroll state for Webtoon mode
  bool _autoScrollActive = false;
  int _autoScrollSpeedLevel = 1; // 0 = slow, 1 = medium, 2 = fast
  Timer? _autoScrollTimer;

  PageController? _pageController;
  ScrollController _webtoonScrollController =
      ScrollController(keepScrollOffset: false);
  final TransformationController _webtoonTransformController =
      TransformationController();
  TapDownDetails? _webtoonDoubleTapDetails;
  bool _isWebtoonZoomed = false;
  bool _isWebtoonMultiTouch = false;
  double _webtoonScale = 1.0;
  late final ReaderPagePrefetcher _prefetcher;
  final Map<String, List<MangaPage>> _prefetchedChapterPages = {};
  final Set<String> _prefetchingChapterUrls = {};
  final Set<Timer> _activePrefetchTimers = {};

  Chapter get _currentChapter => widget.chapters[_chapterIndex];
  bool get _hasPrevChapter => _chapterIndex > 0;
  bool get _hasNextChapter => _chapterIndex < widget.chapters.length - 1;

  ReadingMode _effectiveReadingMode(ReaderSettings settings) =>
      _sessionReadingMode ?? settings.readingMode;

  @override
  void initState() {
    super.initState();
    final initialSettings = context.read<SettingsProvider>().settings;
    final detected = initialSettings.autoSwitchReadingMode
        ? ReadingModeDetector.detect(widget.manga)
        : null;
    _sessionReadingMode = detected ?? initialSettings.readingMode;
    _autoSwitchedNoticePending =
        detected != null && detected != initialSettings.readingMode;
    _chapterIndex =
        widget.initialChapterIndex.clamp(0, widget.chapters.length - 1);
    _currentPageIndex = widget.initialPageIndex;
    _prefetcher = ReaderPagePrefetcher(
      loadImage: _precacheMangaPage,
      maxConcurrency: 3,
    );
    // Give Flutter's image cache a larger budget so a 10–20 page prefetch
    // window never evicts anchor+1 / anchor+2 from RAM before the user flips.
    final imageCache = PaintingBinding.instance.imageCache;
    final targetMaxBytes = kIsWeb ? (160 << 20) : (240 << 20);
    if (imageCache.maximumSizeBytes < targetMaxBytes) {
      imageCache.maximumSizeBytes = targetMaxBytes;
    }
    if (imageCache.maximumSize < 120) {
      imageCache.maximumSize = 120;
    }
    _webtoonScrollController.addListener(_onWebtoonScroll);
    _webtoonTransformController.addListener(_onWebtoonTransformChanged);
    _applySystemUiVisibility(visible: false);
    _loadChapter(_chapterIndex, targetPage: _currentPageIndex);
    if (_autoSwitchedNoticePending) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final label = _sessionReadingMode == ReadingMode.webtoon ? '條漫' : '日漫';
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
            content: Text('已依作品類型自動切換為「$label模式」'),
          ),
        );
      });
    }
  }

  @override
  void deactivate() {
    _dismissLastPagePrompt();
    super.deactivate();
  }

  @override
  void dispose() {
    _dismissLastPagePrompt();
    _stopAutoScroll();
    for (final timer in _activePrefetchTimers) {
      timer.cancel();
    }
    _activePrefetchTimers.clear();
    _prefetcher.dispose();
    _prefetchedChapterPages.clear();
    _prefetchingChapterUrls.clear();
    _webtoonScrollController.removeListener(_onWebtoonScroll);
    _webtoonScrollController.dispose();
    _webtoonTransformController.removeListener(_onWebtoonTransformChanged);
    _webtoonTransformController.dispose();
    _sliderPreviewPageNotifier.dispose();
    _edgeChapterHintNotifier.dispose();
    _pageController?.dispose();
    _applySystemUiVisibility(visible: true);
    super.dispose();
  }

  void _onWebtoonTransformChanged() {
    final scale = _webtoonTransformController.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.02;
    if (zoomed != _isWebtoonZoomed || (scale - _webtoonScale).abs() > 0.05) {
      if (!mounted) return;
      setState(() {
        _isWebtoonZoomed = zoomed;
        _webtoonScale = scale;
      });
    }
  }

  void _resetWebtoonZoom() {
    _webtoonTransformController.value = Matrix4.identity();
  }

  void _handleWebtoonDoubleTap(double configuredScale) {
    if (_isWebtoonZoomed) {
      _resetWebtoonZoom();
      return;
    }
    final pos = _webtoonDoubleTapDetails?.localPosition ?? Offset.zero;
    final targetScale = configuredScale.clamp(1.25, 4.0);
    _webtoonTransformController.value = Matrix4.identity()
      ..translate(-pos.dx * (targetScale - 1), -pos.dy * (targetScale - 1))
      ..scale(targetScale);
  }

  void _applySystemUiVisibility({required bool visible}) {
    if (visible) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
  }

  void _toggleOverlay() {
    if (!_showOverlay && _autoScrollActive) {
      _stopAutoScroll();
    }
    setState(() {
      _showOverlay = !_showOverlay;
      if (!_showOverlay) {
        _sliderPreviewPageNotifier.value = null;
      }
    });
    _applySystemUiVisibility(visible: _showOverlay);
  }

  void _startAutoScroll() {
    _autoScrollTimer?.cancel();
    const speeds = [1.1, 2.1, 3.5];
    final delta = speeds[_autoScrollSpeedLevel.clamp(0, 2)];

    setState(() {
      _autoScrollActive = true;
      _showOverlay = false;
    });
    _applySystemUiVisibility(visible: false);

    _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 25), (_) {
      if (!mounted || !_webtoonScrollController.hasClients) {
        _stopAutoScroll();
        return;
      }
      final pos = _webtoonScrollController.position;
      if (pos.pixels >= pos.maxScrollExtent) {
        _stopAutoScroll();
        return;
      }
      _webtoonScrollController.jumpTo(
        (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent),
      );
    });
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    if (_autoScrollActive && mounted) {
      setState(() => _autoScrollActive = false);
    } else {
      _autoScrollActive = false;
    }
  }

  static String aspectModeShortLabel(ReaderSettings settings) {
    switch (settings.webtoonAspectMode) {
      case WebtoonAspectMode.fullWidth:
        return '滿版';
      case WebtoonAspectMode.ratio4x3:
        return '4:3';
      case WebtoonAspectMode.ratio9x16:
        return '9:16';
      case WebtoonAspectMode.custom:
        return '${(settings.webtoonWidthFraction * 100).round()}%';
    }
  }

  int _spreadCount(bool doublePage) {
    if (_pages.isEmpty) return 0;
    return doublePage ? (_pages.length / 2).ceil() : _pages.length;
  }

  int _pageIndexToSlot(int pageIndex, bool doublePage) =>
      doublePage ? pageIndex ~/ 2 : pageIndex;

  int _slotToPageIndex(int slot, bool doublePage) =>
      doublePage ? (slot * 2).clamp(0, _pages.length - 1) : slot;

  void _dismissLastPagePrompt() {
    _lastPageSnackDismissTimer?.cancel();
    _lastPageSnackDismissTimer = null;
    final controller = _lastPageSnackController;
    _lastPageSnackController = null;
    if (controller != null) {
      try {
        controller.close();
      } catch (_) {}
    }
  }

  void _triggerLastPagePrompt({bool force = false}) {
    if (!mounted || _hasNextChapter || _pages.isEmpty) return;
    if (!force && _hasShownLastPagePrompt) return;
    final now = DateTime.now();
    if (_lastPagePromptAt != null &&
        now.difference(_lastPagePromptAt!) < const Duration(seconds: 2)) {
      return;
    }
    _hasShownLastPagePrompt = true;
    _lastPagePromptAt = now;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    _dismissLastPagePrompt();
    messenger.hideCurrentSnackBar();
    final controller = messenger.showSnackBar(
      SnackBar(
        key: const ValueKey('reader_last_page_snackbar'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        persist: false,
        content: const Row(
          children: [
            Icon(Icons.flag_rounded, color: Colors.amber, size: 18),
            SizedBox(width: 8),
            Expanded(
              child: Text('已到達最後一話的最後一頁'),
            ),
          ],
        ),
        action: SnackBarAction(
          label: '返回詳情',
          onPressed: () {
            _dismissLastPagePrompt();
            if (mounted) Navigator.of(context).maybePop();
          },
        ),
      ),
    );
    _lastPageSnackController = controller;
    _lastPageSnackDismissTimer = Timer(const Duration(seconds: 3), () {
      if (_lastPageSnackController == controller) {
        _dismissLastPagePrompt();
      }
    });
    controller.closed.whenComplete(() {
      if (_lastPageSnackController == controller) {
        _lastPageSnackDismissTimer?.cancel();
        _lastPageSnackDismissTimer = null;
        _lastPageSnackController = null;
      }
    });
  }

  void _replaceWebtoonScrollController() {
    final old = _webtoonScrollController;
    old.removeListener(_onWebtoonScroll);
    _webtoonScrollController = ScrollController(keepScrollOffset: false)
      ..addListener(_onWebtoonScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      old.dispose();
    });
  }

  Future<void> _loadChapter(
    int chapterIndex, {
    int targetPage = 0,
    bool startAtLastPage = false,
  }) async {
    _stopAutoScroll();
    _dismissLastPagePrompt();
    _hasShownLastPagePrompt = false;
    _lastPagePromptAt = null;
    _resetEdgeChapterGesture();
    _resetWebtoonZoom();
    setState(() {
      _chapterIndex = chapterIndex;
      _isLoading = true;
      _isOfflineChapter = false;
      _error = null;
      _isCurrentPageZoomed = false;
      _pages = const [];
    });

    try {
      late final List<MangaPage> fetchedPages;
      var loadedFromOffline = false;

      if (widget.preloadedPages != null &&
          chapterIndex == widget.initialChapterIndex) {
        fetchedPages = widget.preloadedPages!;
      } else {
        final downloadProvider = context.read<DownloadProvider>();
        final localPaths = downloadProvider.getVerifiedLocalPaths(
          widget.manga,
          _currentChapter,
        );

        if (localPaths != null && localPaths.isNotEmpty) {
          loadedFromOffline = true;
          fetchedPages = List<MangaPage>.generate(
            localPaths.length,
            (i) => MangaPage(
              index: i,
              imageUrl: '',
              localFilePath: localPaths[i],
            ),
          );
        } else {
          final prefetched = _prefetchedChapterPages.remove(_currentChapter.url);
          if (prefetched != null && prefetched.isNotEmpty) {
            fetchedPages = prefetched;
          } else {
            final registry = context.read<SettingsProvider>().sourceRegistry;
            final source = registry.resolve(widget.manga.sourceId);
            fetchedPages = await source.getPageImages(_currentChapter.url);
          }
        }
      }

      if (!mounted) return;

      final safePage = fetchedPages.isEmpty
          ? 0
          : (startAtLastPage
              ? fetchedPages.length - 1
              : targetPage.clamp(0, fetchedPages.length - 1));
      final doublePage =
          context.read<SettingsProvider>().settings.doublePageSpread;

      _pageController?.dispose();
      _pageController = PageController(
        initialPage: _pageIndexToSlot(safePage, doublePage),
        keepPage: false,
      );
      if (_webtoonScrollController.hasClients ||
          _webtoonScrollController.initialScrollOffset != 0.0) {
        _replaceWebtoonScrollController();
      }
      _prefetcher.setChapter(fetchedPages);

      _sliderPreviewPageNotifier.value = null;
      setState(() {
        _pages = fetchedPages;
        _isOfflineChapter = loadedFromOffline;
        _currentPageIndex = safePage;
        _isLoading = false;
      });

      _saveProgress();
      _probePageDimensionsForAutoMode(fetchedPages);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _prefetchUpcomingPages(safePage);
        final settings = context.read<SettingsProvider>().settings;
        if (_effectiveReadingMode(settings) == ReadingMode.webtoon &&
            _webtoonScrollController.hasClients) {
          if (safePage == 0) {
            _webtoonScrollController.jumpTo(0.0);
          } else {
            _jumpWebtoonToPage(safePage);
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '載入章節圖片失敗：$e';
        _isLoading = false;
      });
    }
  }

  void _saveProgress() {
    if (!widget.saveProgress || !mounted || _pages.isEmpty) return;
    final latestPrimary =
        ChapterClassifier.pickLatestPrimaryChapter(widget.chapters);
    final isLatest = !_hasNextChapter ||
        (latestPrimary != null && latestPrimary.id == _currentChapter.id);
    context.read<BookshelfProvider>().updateReadingProgress(
          manga: widget.manga,
          chapter: _currentChapter,
          pageIndex: _currentPageIndex,
          totalPages: _pages.length,
          totalChapterCount: widget.chapters.length,
          latestChapterTitle:
              widget.chapters.isNotEmpty ? widget.chapters.last.title : null,
          isLatestChapter: isLatest,
        );
  }

  Future<void> _precacheSingleUrl(
    String url, {
    Map<String, String>? headers,
  }) async {
    if (!mounted) return;
    final provider = CachedNetworkImageProvider(url, headers: headers);
    Object? loadError;
    final completer = Completer<void>();
    late final Timer timeoutTimer;
    timeoutTimer = Timer(const Duration(seconds: 18), () {
      _activePrefetchTimers.remove(timeoutTimer);
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('Image prefetch timed out', const Duration(seconds: 18)),
        );
      }
    });
    _activePrefetchTimers.add(timeoutTimer);

    unawaited(
      precacheImage(
        provider,
        context,
        onError: (err, _) {
          loadError = err;
        },
      ).then(
        (_) {
          timeoutTimer.cancel();
          _activePrefetchTimers.remove(timeoutTimer);
          if (!completer.isCompleted) {
            if (loadError != null) {
              completer.completeError(loadError!);
            } else {
              completer.complete();
            }
          }
        },
        onError: (Object err, StackTrace st) {
          timeoutTimer.cancel();
          _activePrefetchTimers.remove(timeoutTimer);
          if (!completer.isCompleted) {
            completer.completeError(err, st);
          }
        },
      ),
    );
    return completer.future;
  }

  bool get _isThrottledProxyChapter {
    if (_isOfflineChapter || _pages.isEmpty) return false;
    final sample = _pages.first;
    if (sample.isLocalFile || sample.imageUrl.isEmpty) return false;
    return WebProxy.isThrottledEdgeProxyRequest(
      sample.imageUrl,
      sample.headers,
    );
  }

  Future<void> _precacheMangaPage(MangaPage page) async {
    if (!mounted || page.isLocalFile || page.imageUrl.isEmpty) return;
    final resolved = WebProxy.resolveImageRequest(page.imageUrl, page.headers);
    try {
      await _precacheSingleUrl(resolved.url, headers: resolved.headers);
    } catch (_) {
      if (!mounted || kIsWeb || resolved.isProxied) rethrow;
      final edgeUrl = WebProxy.buildNativeEdgeFallbackUrl(
        page.imageUrl,
        headers: page.headers,
      );
      if (edgeUrl == null) rethrow;
      await _precacheSingleUrl(edgeUrl, headers: null);
      WebProxy.markCloudflarePreferredFor(page.imageUrl);
    }
  }

  void _prefetchUpcomingPages(int fromIndex) {
    if (!mounted || _pages.isEmpty) return;
    final settings = context.read<SettingsProvider>().settings;
    final aheadCount = settings.prefetchAheadCount;
    if (aheadCount <= 0) return;

    if (_isThrottledProxyChapter) {
      // Shared EU Edge Proxy (`i.hamreus.com`): drip 1 page at a time with
      // gentle spacing so background prefetch never triggers CDN concurrency drops.
      _prefetcher.setConcurrency(
        1,
        interRequestDelay: const Duration(milliseconds: 220),
      );
    } else {
      _prefetcher.setConcurrency(3);
    }

    _prefetcher.prefetchFrom(
      anchorIndex: fromIndex,
      aheadCount: aheadCount,
    );

    if (settings.prefetchNextChapter &&
        _hasNextChapter &&
        (_pages.length - 1 - fromIndex) <= 5) {
      unawaited(_prefetchNextChapterIfNeeded());
    }
  }

  Future<void> _prefetchNextChapterIfNeeded() async {
    if (!mounted || !_hasNextChapter) return;
    final currentChapterIdx = _chapterIndex;
    final nextChapter = widget.chapters[currentChapterIdx + 1];
    final nextUrl = nextChapter.url;

    final alreadyCached = _prefetchedChapterPages[nextUrl];
    if (alreadyCached != null) {
      _prefetcher.setNextChapterPages(alreadyCached, count: 3);
      return;
    }
    if (_prefetchingChapterUrls.contains(nextUrl)) return;

    // Skip network fetch if next chapter is already downloaded offline.
    final downloadProvider = context.read<DownloadProvider>();
    final localPaths = downloadProvider.getVerifiedLocalPaths(
      widget.manga,
      nextChapter,
    );
    if (localPaths != null && localPaths.isNotEmpty) return;

    _prefetchingChapterUrls.add(nextUrl);
    try {
      final registry = context.read<SettingsProvider>().sourceRegistry;
      final source = registry.resolve(widget.manga.sourceId);
      final nextPages = await source
          .getPageImages(nextUrl)
          .timeout(const Duration(seconds: 18));
      if (!mounted || nextPages.isEmpty) return;
      // Keep memory map bounded to at most 2 upcoming chapters.
      if (_prefetchedChapterPages.length >= 2) {
        _prefetchedChapterPages.remove(_prefetchedChapterPages.keys.first);
      }
      _prefetchedChapterPages[nextUrl] = nextPages;
      if (_chapterIndex == currentChapterIdx) {
        _prefetcher.setNextChapterPages(nextPages, count: 3);
      }
    } catch (_) {
      // Background next-chapter warmup is best-effort; never surface errors.
    } finally {
      _prefetchingChapterUrls.remove(nextUrl);
    }
  }

  void _onSlotChanged(int newSlot, bool doublePage) {
    final newIndex = _slotToPageIndex(newSlot, doublePage);
    if (newIndex == _currentPageIndex) return;
    setState(() {
      _currentPageIndex = newIndex;
      _isCurrentPageZoomed = false;
    });
    _saveProgress();
    _prefetchUpcomingPages(newIndex);
    if (!_hasNextChapter) {
      if (newSlot >= _spreadCount(doublePage) - 1) {
        _triggerLastPagePrompt();
      } else {
        _hasShownLastPagePrompt = false;
      }
    }
  }

  void _onWebtoonScroll() {
    if (!_webtoonScrollController.hasClients || _pages.length <= 1) return;
    final position = _webtoonScrollController.position;
    if (position.maxScrollExtent <= 0) return;

    final ratio =
        (position.pixels / position.maxScrollExtent).clamp(0.0, 1.0);
    final estimatedIndex = (ratio * (_pages.length - 1)).round();
    if (estimatedIndex != _currentPageIndex) {
      setState(() {
        _currentPageIndex = estimatedIndex;
      });
      _saveProgress();
      _prefetchUpcomingPages(estimatedIndex);
    }

    if (!_hasNextChapter) {
      if (position.pixels >= position.maxScrollExtent - 24) {
        _triggerLastPagePrompt();
      } else if (position.pixels < position.maxScrollExtent - 180) {
        _hasShownLastPagePrompt = false;
      }
    }
  }

  void _jumpToPage(int pageIndex) {
    if (_pages.isEmpty) return;
    final target = pageIndex.clamp(0, _pages.length - 1);
    final settings = context.read<SettingsProvider>().settings;

    setState(() {
      _currentPageIndex = target;
    });

    if (_effectiveReadingMode(settings) == ReadingMode.manga) {
      if (_pageController != null && _pageController!.hasClients) {
        _pageController!.jumpToPage(
          _pageIndexToSlot(target, settings.doublePageSpread),
        );
      }
    } else {
      _jumpWebtoonToPage(target);
    }
    _saveProgress();
    _prefetchUpcomingPages(target);
  }

  void _jumpWebtoonToPage(int pageIndex) {
    if (!_webtoonScrollController.hasClients || _pages.length <= 1) return;
    final maxExtent = _webtoonScrollController.position.maxScrollExtent;
    if (maxExtent <= 0) return;
    final targetOffset = maxExtent * (pageIndex / (_pages.length - 1));
    _webtoonScrollController.jumpTo(targetOffset.clamp(0.0, maxExtent));
  }

  void _handleReaderTapUp(TapUpDetails details, ReaderSettings settings) {
    final viewport = MediaQuery.of(context).size;

    if (_showOverlay) {
      _toggleOverlay();
      return;
    }

    if (_effectiveReadingMode(settings) == ReadingMode.webtoon) {
      if (ReaderScreen.isWebtoonCenterTap(details.globalPosition, viewport)) {
        _toggleOverlay();
      }
      return;
    }

    final dx = details.globalPosition.dx;
    if (!_isCurrentPageZoomed) {
      if (dx < viewport.width * 0.3) {
        final delta = settings.rightToLeft ? 1 : -1;
        _stepSlot(delta, settings.doublePageSpread);
        return;
      } else if (dx > viewport.width * 0.7) {
        final delta = settings.rightToLeft ? -1 : 1;
        _stepSlot(delta, settings.doublePageSpread);
        return;
      }
    }
    _toggleOverlay();
  }

  void _stepSlot(int delta, bool doublePage) {
    final currentSlot = _pageIndexToSlot(_currentPageIndex, doublePage);
    final nextSlot = currentSlot + delta;
    final maxSlots = _spreadCount(doublePage);
    if (nextSlot >= 0 && nextSlot < maxSlots) {
      _pageController?.animateToPage(
        nextSlot,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else if (delta > 0 && _hasNextChapter) {
      _loadChapter(_chapterIndex + 1);
    } else if (delta > 0 && !_hasNextChapter) {
      _triggerLastPagePrompt(force: true);
    } else if (delta < 0 && _hasPrevChapter) {
      _loadChapter(_chapterIndex - 1, startAtLastPage: true);
    }
  }

  void _resetEdgeChapterGesture() {
    _edgeGestureStartedAtFirst = false;
    _edgeGestureStartedAtLast = false;
    _edgePullForward = 0.0;
    _edgePullBackward = 0.0;
    _edgeSwitchTriggered = false;
    if (_edgeChapterHintNotifier.value != null) {
      _edgeChapterHintNotifier.value = null;
    }
  }

  /// Handles edge over-swipe / over-pull in both Manga (`PageView`) and
  /// Webtoon (`ListView`) modes so flipping past the last page advances to the
  /// next chapter and flipping back from page 1 lands on the previous chapter's
  /// last page.
  bool _handleEdgeChapterScrollNotification(
    ScrollNotification notification, {
    required bool isWebtoon,
    required double doublePageThreshold,
  }) {
    if (_isLoading || _pages.isEmpty) return false;
    if (isWebtoon && (_isWebtoonZoomed || _isWebtoonMultiTouch)) return false;
    if (!isWebtoon && (_isCurrentPageZoomed || _isMangaMultiTouch)) {
      return false;
    }
    if (notification.depth != 0) return false;

    final metrics = notification.metrics;
    final threshold = doublePageThreshold;

    if (notification is ScrollStartNotification) {
      final edgeTolerance = isWebtoon ? 40.0 : 8.0;
      _edgeGestureStartedAtFirst =
          metrics.pixels <= metrics.minScrollExtent + edgeTolerance;
      _edgeGestureStartedAtLast =
          metrics.pixels >= metrics.maxScrollExtent - edgeTolerance;
      _edgePullForward = 0.0;
      _edgePullBackward = 0.0;
      _edgeSwitchTriggered = false;
      _edgeChapterHintNotifier.value = null;
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      if (_edgeSwitchTriggered) return false;
      // For Webtoon, require active finger drag so inertial scroll doesn't skip.
      if (isWebtoon && notification.dragDetails == null) return false;

      if (_edgeGestureStartedAtLast &&
          metrics.pixels > metrics.maxScrollExtent) {
        final over = metrics.pixels - metrics.maxScrollExtent;
        if (over > _edgePullForward) _edgePullForward = over;
        if (_edgePullForward >= threshold) {
          _edgeChapterHintNotifier.value =
              _hasNextChapter ? '放開切換至下一話' : '已是最後一話最後一頁';
        } else if (_edgePullForward > 14 && _hasNextChapter) {
          _edgeChapterHintNotifier.value = '繼續滑動切換至下一話';
        }
      } else if (_edgeGestureStartedAtFirst &&
          metrics.pixels < metrics.minScrollExtent) {
        final over = metrics.minScrollExtent - metrics.pixels;
        if (over > _edgePullBackward) _edgePullBackward = over;
        if (_edgePullBackward >= threshold && _hasPrevChapter) {
          _edgeChapterHintNotifier.value = '放開回到上一話尾頁';
        } else if (_edgePullBackward > 14 && _hasPrevChapter) {
          _edgeChapterHintNotifier.value = '繼續滑動回到上一話尾頁';
        }
      }
      return false;
    }

    if (notification is OverscrollNotification) {
      if (_edgeSwitchTriggered) return false;
      if (isWebtoon && notification.dragDetails == null) return false;

      if (_edgeGestureStartedAtLast && notification.overscroll > 0) {
        _edgePullForward += notification.overscroll;
        if (_edgePullForward >= threshold) {
          _edgeChapterHintNotifier.value =
              _hasNextChapter ? '放開切換至下一話' : '已是最後一話最後一頁';
        } else if (_edgePullForward > 14 && _hasNextChapter) {
          _edgeChapterHintNotifier.value = '繼續滑動切換至下一話';
        }
      } else if (_edgeGestureStartedAtFirst && notification.overscroll < 0) {
        _edgePullBackward += -notification.overscroll;
        if (_edgePullBackward >= threshold && _hasPrevChapter) {
          _edgeChapterHintNotifier.value = '放開回到上一話尾頁';
        } else if (_edgePullBackward > 14 && _hasPrevChapter) {
          _edgeChapterHintNotifier.value = '繼續滑動回到上一話尾頁';
        }
      }
      return false;
    }

    if (notification is UserScrollNotification &&
        notification.direction == ScrollDirection.idle) {
      if (!_edgeSwitchTriggered) {
        if (_edgeGestureStartedAtLast && _edgePullForward >= threshold) {
          _edgeSwitchTriggered = true;
          _edgeChapterHintNotifier.value = null;
          if (_hasNextChapter) {
            _loadChapter(_chapterIndex + 1);
          } else {
            _triggerLastPagePrompt(force: true);
          }
        } else if (_edgeGestureStartedAtFirst &&
            _edgePullBackward >= threshold &&
            _hasPrevChapter) {
          _edgeSwitchTriggered = true;
          _edgeChapterHintNotifier.value = null;
          _loadChapter(_chapterIndex - 1, startAtLastPage: true);
        }
      }
      return false;
    }

    if (notification is ScrollEndNotification) {
      final forward = _edgePullForward;
      final backward = _edgePullBackward;
      final startedAtLast = _edgeGestureStartedAtLast;
      final startedAtFirst = _edgeGestureStartedAtFirst;
      final alreadyTriggered = _edgeSwitchTriggered;
      _resetEdgeChapterGesture();

      if (alreadyTriggered) return false;
      if (startedAtLast && forward >= threshold) {
        _edgeSwitchTriggered = true;
        if (_hasNextChapter) {
          _loadChapter(_chapterIndex + 1);
        } else {
          _triggerLastPagePrompt(force: true);
        }
      } else if (startedAtFirst && backward >= threshold && _hasPrevChapter) {
        _edgeSwitchTriggered = true;
        _loadChapter(_chapterIndex - 1, startAtLastPage: true);
      }
      return false;
    }

    return false;
  }

  Future<void> _probePageDimensionsForAutoMode(List<MangaPage> pages) async {
    if (!mounted ||
        _hasProbedImageAspect ||
        _userManuallyOverrodeMode ||
        pages.isEmpty) {
      return;
    }
    final settings = context.read<SettingsProvider>().settings;
    if (!settings.autoSwitchReadingMode) return;
    // Skip probing if metadata/source already gave a high-confidence decision.
    if (ReadingModeDetector.detect(widget.manga) != null) {
      _hasProbedImageAspect = true;
      return;
    }
    _hasProbedImageAspect = true;

    // Sample up to 3 interior pages (skipping page 0 cover/credits when possible).
    final startIdx = pages.length > 2 ? 1 : 0;
    final samplePages = pages
        .skip(startIdx)
        .take(3)
        .where((p) => p.imageUrl.trim().isNotEmpty && p.localFilePath == null)
        .toList();
    if (samplePages.isEmpty) return;

    final sizes = <Size>[];
    for (final page in samplePages) {
      if (!mounted || _userManuallyOverrodeMode) return;
      final size = await _resolveNetworkImageSize(page);
      if (size != null) {
        sizes.add(size);
        // Short-circuit as soon as a clear tall webtoon strip is observed.
        if (size.width > 0 && size.height / size.width >= 2.2) {
          break;
        }
      }
    }

    if (!mounted || _userManuallyOverrodeMode || sizes.isEmpty) return;
    final detected = ReadingModeDetector.detectFromPageSizes(
      sizes,
      totalPages: pages.length,
    );
    if (detected == null) return;
    final current = _effectiveReadingMode(
      context.read<SettingsProvider>().settings,
    );
    if (detected == current) return;

    final doublePage =
        context.read<SettingsProvider>().settings.doublePageSpread;
    setState(() => _sessionReadingMode = detected);
    if (detected == ReadingMode.manga) {
      _pageController?.dispose();
      _pageController = PageController(
        initialPage: _pageIndexToSlot(_currentPageIndex, doublePage),
        keepPage: false,
      );
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _jumpWebtoonToPage(_currentPageIndex);
      });
    }
    final label = detected == ReadingMode.webtoon ? '條漫' : '日漫';
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        content: Text('已依內頁圖片比例自動切換為「$label模式」（實驗性）'),
      ),
    );
  }

  Future<Size?> _resolveNetworkImageSize(MangaPage page) async {
    final resolvedUrl = WebProxy.proxyImageUrl(
      page.imageUrl,
      page.headers,
    );
    final provider = CachedNetworkImageProvider(
      resolvedUrl,
      headers: kIsWeb ? null : page.headers,
    );
    final completer = Completer<Size?>();
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        if (!completer.isCompleted) {
          completer.complete(
            Size(
              info.image.width.toDouble(),
              info.image.height.toDouble(),
            ),
          );
        }
        stream.removeListener(listener);
      },
      onError: (Object _, StackTrace? __) {
        if (!completer.isCompleted) completer.complete(null);
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return completer.future.timeout(
      const Duration(seconds: 4),
      onTimeout: () {
        stream.removeListener(listener);
        return null;
      },
    );
  }

  void _switchReadingMode(ReadingMode nextMode) {
    _stopAutoScroll();
    final settingsProvider = context.read<SettingsProvider>();
    final currentMode = _effectiveReadingMode(settingsProvider.settings);
    if (currentMode == nextMode) return;
    _userManuallyOverrodeMode = true;
    setState(() => _sessionReadingMode = nextMode);
    if (!settingsProvider.settings.autoSwitchReadingMode) {
      settingsProvider.setReadingMode(nextMode);
    }

    if (nextMode == ReadingMode.manga) {
      final doublePage = settingsProvider.settings.doublePageSpread;
      _pageController?.dispose();
      _pageController = PageController(
        initialPage: _pageIndexToSlot(_currentPageIndex, doublePage),
        keepPage: false,
      );
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _jumpWebtoonToPage(_currentPageIndex);
      });
    }
  }

  void _toggleDoublePageSpread() {
    final settingsProvider = context.read<SettingsProvider>();
    final next = !settingsProvider.settings.doublePageSpread;
    settingsProvider.setDoublePageSpread(next);
    _pageController?.dispose();
    _pageController = PageController(
      initialPage: _pageIndexToSlot(_currentPageIndex, next),
      keepPage: false,
    );
  }

  void _openDisplaySettingsSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final settingsProvider = context.watch<SettingsProvider>();
            final settings = settingsProvider.settings;

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '條漫畫面比例（大螢幕／摺疊機優化）',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('滿版 (100%)'),
                          selected: settings.webtoonAspectMode ==
                              WebtoonAspectMode.fullWidth,
                          onSelected: (_) => settingsProvider
                              .setWebtoonAspectMode(WebtoonAspectMode.fullWidth),
                        ),
                        ChoiceChip(
                          label: const Text('4:3 比例（Z Fold 推薦）'),
                          selected: settings.webtoonAspectMode ==
                              WebtoonAspectMode.ratio4x3,
                          onSelected: (_) => settingsProvider
                              .setWebtoonAspectMode(WebtoonAspectMode.ratio4x3),
                        ),
                        ChoiceChip(
                          label: const Text('9:16 手機比例'),
                          selected: settings.webtoonAspectMode ==
                              WebtoonAspectMode.ratio9x16,
                          onSelected: (_) => settingsProvider
                              .setWebtoonAspectMode(WebtoonAspectMode.ratio9x16),
                        ),
                        ChoiceChip(
                          label: Text(
                            '自訂 (${(settings.webtoonWidthFraction * 100).round()}%)',
                          ),
                          selected: settings.webtoonAspectMode ==
                              WebtoonAspectMode.custom,
                          onSelected: (_) => settingsProvider
                              .setWebtoonAspectMode(WebtoonAspectMode.custom),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Text('自訂寬度', style: TextStyle(fontSize: 13)),
                        Expanded(
                          child: Slider(
                            value: settings.webtoonWidthFraction.clamp(0.25, 1.0),
                            min: 0.25,
                            max: 1.0,
                            divisions: 15,
                            label:
                                '${(settings.webtoonWidthFraction * 100).round()}%',
                            onChanged: settingsProvider.setWebtoonWidthFraction,
                          ),
                        ),
                        Text(
                          '${(settings.webtoonWidthFraction * 100).round()}%',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    const Text(
                      '條漫自動捲動（解放雙手）',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        SegmentedButton<int>(
                          segments: const [
                            ButtonSegment(value: 0, label: Text('慢')),
                            ButtonSegment(value: 1, label: Text('中')),
                            ButtonSegment(value: 2, label: Text('快')),
                          ],
                          selected: {_autoScrollSpeedLevel},
                          onSelectionChanged: (sel) {
                            setSheetState(
                              () => _autoScrollSpeedLevel = sel.first,
                            );
                            setState(() => _autoScrollSpeedLevel = sel.first);
                            if (_autoScrollActive) {
                              _startAutoScroll();
                            }
                          },
                        ),
                        const Spacer(),
                        FilledButton.icon(
                          onPressed: () {
                            Navigator.of(sheetCtx).pop();
                            if (_autoScrollActive) {
                              _stopAutoScroll();
                            } else {
                              _startAutoScroll();
                            }
                          },
                          icon: Icon(
                            _autoScrollActive
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                          label: Text(_autoScrollActive ? '暫停捲動' : '開始捲動'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openChapterSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Text(
                      '章節選擇（共 ${widget.chapters.length} 話）',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: widget.chapters.length,
                  itemBuilder: (context, idx) {
                    final chapter = widget.chapters[idx];
                    final isCurrent = idx == _chapterIndex;
                    return ListTile(
                      title: Text(
                        chapter.title,
                        style: TextStyle(
                          fontWeight:
                              isCurrent ? FontWeight.bold : FontWeight.normal,
                          color: isCurrent
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                      ),
                      trailing:
                          isCurrent ? const Icon(Icons.check_rounded) : null,
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        if (idx != _chapterIndex) {
                          _loadChapter(idx);
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final settings = context.read<SettingsProvider>().settings;

    if (key == LogicalKeyboardKey.escape) {
      if (_showOverlay) {
        _toggleOverlay();
      } else {
        Navigator.of(context).maybePop();
      }
      return KeyEventResult.handled;
    }

    if (_effectiveReadingMode(settings) == ReadingMode.webtoon) {
      if (key == LogicalKeyboardKey.arrowDown ||
          key == LogicalKeyboardKey.keyS ||
          key == LogicalKeyboardKey.space ||
          key == LogicalKeyboardKey.pageDown) {
        _scrollWebtoonBy(key == LogicalKeyboardKey.pageDown ? 640 : 320);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowUp ||
          key == LogicalKeyboardKey.keyW ||
          key == LogicalKeyboardKey.pageUp) {
        _scrollWebtoonBy(key == LogicalKeyboardKey.pageUp ? -640 : -320);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.equal ||
          key == LogicalKeyboardKey.add ||
          key == LogicalKeyboardKey.numpadAdd) {
        final next = (_webtoonScale + 0.25).clamp(1.0, 4.0);
        _webtoonTransformController.value = Matrix4.identity()..scale(next);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.minus ||
          key == LogicalKeyboardKey.numpadSubtract) {
        final next = (_webtoonScale - 0.25).clamp(1.0, 4.0);
        _webtoonTransformController.value =
            next <= 1.02 ? Matrix4.identity() : (Matrix4.identity()..scale(next));
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.digit0 ||
          key == LogicalKeyboardKey.numpad0) {
        _resetWebtoonZoom();
        return KeyEventResult.handled;
      }
    } else {
      final rtl = settings.rightToLeft;
      if (key == LogicalKeyboardKey.arrowRight ||
          key == LogicalKeyboardKey.keyD) {
        _stepSlot(rtl ? -1 : 1, settings.doublePageSpread);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft ||
          key == LogicalKeyboardKey.keyA ||
          key == LogicalKeyboardKey.space) {
        _stepSlot(
          key == LogicalKeyboardKey.space ? 1 : (rtl ? 1 : -1),
          settings.doublePageSpread,
        );
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _scrollWebtoonBy(double delta) {
    if (!_webtoonScrollController.hasClients) return;
    final pos = _webtoonScrollController.position;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    _webtoonScrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsProvider = context.watch<SettingsProvider>();
    final settings = settingsProvider.settings;
    final dimmerAlpha =
        ((1.0 - settings.brightness) * 200).round().clamp(0, 180);

    return Focus(
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Reader Canvas (pointer down pauses auto-scroll gracefully)
          Listener(
            onPointerDown: (_) {
              if (_autoScrollActive) _stopAutoScroll();
            },
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapUp: (details) => _handleReaderTapUp(details, settings),
              child: _buildReaderContent(settings),
            ),
          ),

          // 2. Software Brightness Dimmer Overlay
          if (dimmerAlpha > 0)
            IgnorePointer(
              child: Container(
                color: Color.fromARGB(dimmerAlpha, 0, 0, 0),
              ),
            ),

          // 3. Floating page indicator when toolbar is hidden
          if (!_showOverlay && !_isLoading && _pages.isNotEmpty)
            Positioned(
              right: 12,
              bottom: 12,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _autoScrollActive
                        ? '自動捲動中 · ${_currentPageIndex + 1} / ${_pages.length}'
                        : '${_currentPageIndex + 1} / ${_pages.length}',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),

          // 3.5 Floating Edge Chapter-Switch Hint while pulling past first/last page
          Positioned(
            left: 0,
            right: 0,
            bottom: 72,
            child: IgnorePointer(
              child: ValueListenableBuilder<String?>(
                valueListenable: _edgeChapterHintNotifier,
                builder: (context, hint, _) {
                  if (hint == null) return const SizedBox.shrink();
                  return Center(
                    child: Container(
                      key: const ValueKey('reader_edge_chapter_hint'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xE614161B),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      child: Text(
                        hint,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

          // 4. Top Immersive Toolbar
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              offset: _showOverlay ? Offset.zero : const Offset(0, -1),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: _showOverlay ? 1.0 : 0.0,
                child: IgnorePointer(
                  ignoring: !_showOverlay,
                  child: _buildTopBar(settings, settingsProvider),
                ),
              ),
            ),
          ),

          // 4.5 Floating Page Thumbnail Preview while dragging the page slider
          if (_showOverlay && _pages.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 168,
              child: IgnorePointer(
                child: SafeArea(
                  top: false,
                  child: ValueListenableBuilder<int?>(
                    valueListenable: _sliderPreviewPageNotifier,
                    builder: (context, previewIdx, _) {
                      if (previewIdx == null) return const SizedBox.shrink();
                      return Center(
                        child: ReaderPagePreviewCard(
                          pages: _pages,
                          pageIndex: previewIdx,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),

          // 5. Bottom Immersive Toolbar
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              offset: _showOverlay ? Offset.zero : const Offset(0, 1),
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 180),
                opacity: _showOverlay ? 1.0 : 0.0,
                child: IgnorePointer(
                  ignoring: !_showOverlay,
                  child: _buildBottomBar(settings, settingsProvider),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildReaderContent(ReaderSettings settings) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, color: Colors.white70, size: 42),
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(color: Colors.white70),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              FilledButton.tonal(
                onPressed: () => _loadChapter(_chapterIndex),
                child: const Text('重試'),
              ),
            ],
          ),
        ),
      );
    }

    if (_pages.isEmpty) {
      return const Center(
        child: Text('本章節尚無圖片', style: TextStyle(color: Colors.white70)),
      );
    }

    if (_effectiveReadingMode(settings) == ReadingMode.webtoon) {
      return _buildWebtoonView(settings);
    }
    return _buildMangaPageView(settings);
  }

  /// 條漫模式：垂直無縫捲動（支援 4:3 / 9:16 / 自訂畫面寬度比例 ＋ 雙指縮放與雙擊放大）
  Widget _buildWebtoonView(ReaderSettings settings) {
    final viewport = MediaQuery.of(context).size;
    final columnWidth = ReaderScreen.resolveWebtoonWidth(viewport, settings);

    return Stack(
      children: [
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onDoubleTapDown: settings.enableDoubleTapZoom
              ? (d) => _webtoonDoubleTapDetails = d
              : null,
          onDoubleTap: settings.enableDoubleTapZoom
              ? () => _handleWebtoonDoubleTap(settings.doubleTapZoomScale)
              : null,
          child: NoWheelZoomInteractiveViewer(
            key: const ValueKey('webtoon_interactive_viewer'),
            transformationController: _webtoonTransformController,
            minScale: 1.0,
            maxScale: 4.0,
            panEnabled: _isWebtoonZoomed,
            onMultiTouchChanged: (multi) {
              if (mounted && multi != _isWebtoonMultiTouch) {
                setState(() => _isWebtoonMultiTouch = multi);
              }
            },
            onMouseWheelScroll: (scroll) {
              if (_isWebtoonZoomed) {
                final m = _webtoonTransformController.value.clone()
                  ..translateByDouble(0.0, -scroll.scrollDelta.dy, 0.0, 1.0);
                _webtoonTransformController.value = m;
                return;
              }
              if (!_webtoonScrollController.hasClients) return;
              final pos = _webtoonScrollController.position;
              final target = (pos.pixels + scroll.scrollDelta.dy)
                  .clamp(0.0, pos.maxScrollExtent);
              _webtoonScrollController.jumpTo(target);
            },
            child: Center(
                child: SizedBox(
                  width: columnWidth,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notification) =>
                        _handleEdgeChapterScrollNotification(
                      notification,
                      isWebtoon: true,
                      doublePageThreshold: 80.0,
                    ),
                    child: ListView.builder(
                  key: ValueKey('webtoon_list_${_currentChapter.id}'),
                  controller: _webtoonScrollController,
                  physics: (_isWebtoonZoomed || _isWebtoonMultiTouch)
                      ? const NeverScrollableScrollPhysics()
                      : null,
                  // On throttled shared-proxy chapters (e.g. Manhuagui via EU Edge),
                  // avoid mounting 10+ offscreen images at once; let the sequential
                  // prefetcher (concurrency=1) warm upcoming pages gently instead.
                  cacheExtent: _isThrottledProxyChapter ? 360 : 2400,
                  padding: EdgeInsets.zero,
                  itemCount: _pages.length + 1,
                  itemBuilder: (context, index) {
                    if (index == _pages.length) {
                      return _buildChapterEndFooter();
                    }
                    final page = _pages[index];
                    if (page.isLocalFile) {
                      return buildLocalFileImage(
                        page.localFilePath!,
                        fit: BoxFit.fitWidth,
                        width: double.infinity,
                        errorBuilder: (context, _, __) => SizedBox(
                          height: 240,
                          child: Center(
                            child: Text(
                              '第 ${index + 1} 頁離線圖片讀取失敗',
                              style: const TextStyle(color: Colors.white60),
                            ),
                          ),
                        ),
                      );
                    }
                    return MangaPageImage(
                      imageUrl: page.imageUrl,
                      headers: page.headers,
                      fit: BoxFit.fitWidth,
                      width: double.infinity,
                      placeholder: (context, _) => SizedBox(
                        height: 460,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white70,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                '第 ${index + 1} 頁載入中...',
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      errorWidget: (context, _, __) => SizedBox(
                        height: 240,
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.broken_image_outlined,
                                color: Colors.white54,
                                size: 36,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '第 ${index + 1} 頁載入失敗',
                                style: const TextStyle(color: Colors.white60),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                  ),
              ),
            ),
          ),
        ),
        if (_isWebtoonZoomed)
          Positioned(
            right: 14,
            bottom: 24,
            child: SafeArea(
              child: FilledButton.tonalIcon(
                key: const ValueKey('webtoon_reset_zoom_btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.72),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                ),
                onPressed: _resetWebtoonZoom,
                icon: const Icon(Icons.zoom_out_map_rounded, size: 16),
                label: Text('${_webtoonScale.toStringAsFixed(1)}x 還原'),
              ),
            ),
          ),
      ],
    );
  }

  /// 日漫模式：支援單頁翻頁、大螢幕雙頁跨頁模式、靠左右側點擊直接揭頁（含雙指縮放）
  Widget _buildMangaPageView(ReaderSettings settings) {
    final doublePage = settings.doublePageSpread;
    final totalSlots = _spreadCount(doublePage);
    final viewport = MediaQuery.of(context).size;
    final isWideDesktop = viewport.width >= 840;

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) => _handleEdgeChapterScrollNotification(
        notification,
        isWebtoon: false,
        doublePageThreshold: 48.0,
      ),
      child: Stack(
        children: [
          PageView.builder(
            key: ValueKey('manga_page_view_${_currentChapter.id}'),
            controller: _pageController,
            reverse: settings.rightToLeft,
            allowImplicitScrolling: true,
            physics: (_isCurrentPageZoomed || _isMangaMultiTouch)
                ? const NeverScrollableScrollPhysics()
                : const BouncingScrollPhysics(),
            itemCount: totalSlots,
            onPageChanged: (slot) => _onSlotChanged(slot, doublePage),
            itemBuilder: (context, slot) {
              if (!doublePage) {
                final page = _pages[slot];
                return ReaderZoomablePage(
                  key: ValueKey('${_currentChapter.id}_$slot'),
                  imageUrl: page.imageUrl,
                  headers: page.headers,
                  localFilePath: page.localFilePath,
                  pageNumber: slot + 1,
                  enableDoubleTapZoom: settings.enableDoubleTapZoom,
                  doubleTapZoomScale: settings.doubleTapZoomScale,
                  onZoomChanged: (zoomed) {
                    if (mounted && zoomed != _isCurrentPageZoomed) {
                      setState(() => _isCurrentPageZoomed = zoomed);
                    }
                  },
                  onMultiTouchChanged: (multi) {
                    if (mounted && multi != _isMangaMultiTouch) {
                      setState(() => _isMangaMultiTouch = multi);
                    }
                  },
                  onWheelStep: (step) => _stepSlot(step, false),
                );
              }

              final firstIdx = slot * 2;
              final secondIdx = firstIdx + 1;
              final firstPage = _pages[firstIdx];
              final secondPage =
                  secondIdx < _pages.length ? _pages[secondIdx] : null;

              // In RTL manga reading, the earlier page sits on the RIGHT and next page on the LEFT.
              final leftPage = settings.rightToLeft ? secondPage : firstPage;
              final rightPage = settings.rightToLeft ? firstPage : secondPage;

              return _ZoomableSpreadPage(
                key: ValueKey('${_currentChapter.id}_spread_$slot'),
                enableDoubleTapZoom: settings.enableDoubleTapZoom,
                doubleTapZoomScale: settings.doubleTapZoomScale,
                onZoomChanged: (zoomed) {
                  if (mounted && zoomed != _isCurrentPageZoomed) {
                    setState(() => _isCurrentPageZoomed = zoomed);
                  }
                },
                onMultiTouchChanged: (multi) {
                  if (mounted && multi != _isMangaMultiTouch) {
                    setState(() => _isMangaMultiTouch = multi);
                  }
                },
                onMouseWheelScroll: (scroll) {
                  _stepSlot(scroll.scrollDelta.dy < 0 ? -1 : 1, true);
                },
                child: Row(
                  children: [
                    Expanded(
                      child: leftPage != null
                          ? _buildSpreadImage(leftPage, alignRight: true)
                          : const SizedBox.shrink(),
                    ),
                    Expanded(
                      child: rightPage != null
                          ? _buildSpreadImage(rightPage, alignRight: false)
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              );
            },
          ),
          // Show compact floating arrow buttons on wide desktop only; never overlay
          // full-height edge zones over PageView so touch swiping works across 100% of the screen.
          if (!_isCurrentPageZoomed && isWideDesktop && !_showOverlay) ...[
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Center(
                child: _MangaEdgeTurnZone(
                  key: const ValueKey('manga_turn_left_zone'),
                  isLeft: true,
                  showDesktopHint: true,
                  label: settings.rightToLeft ? '下一頁' : '上一頁',
                  onTap: () {
                    final delta = settings.rightToLeft ? 1 : -1;
                    _stepSlot(delta, doublePage);
                  },
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              child: Center(
                child: _MangaEdgeTurnZone(
                  key: const ValueKey('manga_turn_right_zone'),
                  isLeft: false,
                  showDesktopHint: true,
                  label: settings.rightToLeft ? '上一頁' : '下一頁',
                  onTap: () {
                    final delta = settings.rightToLeft ? -1 : 1;
                    _stepSlot(delta, doublePage);
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSpreadImage(MangaPage page, {required bool alignRight}) {
    final align = alignRight ? Alignment.centerRight : Alignment.centerLeft;
    if (page.isLocalFile) {
      return buildLocalFileImage(
        page.localFilePath!,
        fit: BoxFit.contain,
        alignment: align,
      );
    }
    return Align(
      alignment: align,
      child: MangaPageImage(
        imageUrl: page.imageUrl,
        headers: page.headers,
        fit: BoxFit.contain,
        placeholder: (context, _) => const Center(
          child:
              CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
        ),
        errorWidget: (context, _, __) => const Center(
          child: Icon(Icons.broken_image_outlined, color: Colors.white54),
        ),
      ),
    );
  }

  Widget _buildChapterEndFooter() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      color: const Color(0xFF101114),
      child: Column(
        children: [
          Text(
            _hasNextChapter
                ? '已閱讀完畢：${_currentChapter.title}\n（繼續上拉或點擊切換下一話）'
                : '已到達最後一話的最後一頁（${_currentChapter.title}）',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_hasPrevChapter)
                OutlinedButton(
                  onPressed: () => _loadChapter(_chapterIndex - 1),
                  child: const Text('上一話'),
                ),
              if (_hasPrevChapter) const SizedBox(width: 12),
              if (_hasNextChapter)
                FilledButton(
                  onPressed: () => _loadChapter(_chapterIndex + 1),
                  child: const Text('閱讀下一話'),
                )
              else
                FilledButton.tonal(
                  onPressed: () => Navigator.of(context).maybePop(),
                  child: const Text('返回詳情'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(
    ReaderSettings settings,
    SettingsProvider settingsProvider,
  ) {
    final activeMode = _effectiveReadingMode(settings);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: Container(
        color: const Color(0xDF121318),
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.arrow_back_rounded,
                        color: Colors.white,
                      ),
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
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            _isOfflineChapter
                                ? '${_currentChapter.title} · 離線快取'
                                : _currentChapter.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (activeMode == ReadingMode.webtoon)
                      TextButton.icon(
                        onPressed: _openDisplaySettingsSheet,
                        icon: const Icon(
                          Icons.aspect_ratio_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                        label: Text(
                          aspectModeShortLabel(settings),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    if (activeMode == ReadingMode.manga)
                      TextButton.icon(
                        onPressed: _toggleDoublePageSpread,
                        icon: Icon(
                          settings.doublePageSpread
                              ? Icons.auto_stories_rounded
                              : Icons.crop_portrait_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                        label: Text(
                          settings.doublePageSpread ? '雙頁' : '單頁',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    TextButton.icon(
                      onPressed: () {
                        final nextMode = activeMode == ReadingMode.webtoon
                            ? ReadingMode.manga
                            : ReadingMode.webtoon;
                        _switchReadingMode(nextMode);
                      },
                      icon: Icon(
                        activeMode == ReadingMode.webtoon
                            ? Icons.view_day_outlined
                            : Icons.menu_book_outlined,
                        color: Colors.white,
                        size: 18,
                      ),
                      label: Text(
                        activeMode == ReadingMode.webtoon ? '條漫' : '日漫',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (activeMode == ReadingMode.manga)
                      IconButton(
                        tooltip: settings.rightToLeft
                            ? '目前：右至左翻頁'
                            : '目前：左至右翻頁',
                        icon: Icon(
                          settings.rightToLeft
                              ? Icons.format_textdirection_r_to_l_rounded
                              : Icons.format_textdirection_l_to_r_rounded,
                          color: Colors.white,
                        ),
                        onPressed: () => settingsProvider
                            .setRightToLeft(!settings.rightToLeft),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBarTogglePill({
    required IconData icon,
    required String label,
    required bool active,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    final accent = Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: active ? accent.withAlpha(60) : Colors.white.withAlpha(20),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: active ? accent.withAlpha(190) : Colors.white24,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 15,
                  color: active ? Colors.white : Colors.white70,
                ),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    color: active ? Colors.white : Colors.white70,
                    fontSize: 11,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(
    ReaderSettings settings,
    SettingsProvider settingsProvider,
  ) {
    final maxPageIndex = (_pages.length - 1).clamp(0, 999999);
    final brightnessPercent = (settings.brightness * 100).round();
    final pageCountSummary = _pages.isEmpty
        ? '頁數條'
        : '頁數 ${_currentPageIndex.clamp(0, maxPageIndex) + 1}/${_pages.length}';

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {},
      child: Container(
        color: const Color(0xDF121318),
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 980),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                // 1. Brightness Row (with independent toggles for both bars)
                if (settings.showBrightnessBar)
                  Row(
                    children: [
                      Tooltip(
                        message: '隱藏光暗度條',
                        child: Material(
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withAlpha(60),
                          borderRadius: BorderRadius.circular(16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () =>
                                settingsProvider.setShowBrightnessBar(false),
                            child: const Padding(
                              padding: EdgeInsets.all(6),
                              child: Icon(
                                Icons.brightness_6_rounded,
                                color: Colors.white,
                                size: 17,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Slider(
                          value: settings.brightness,
                          min: 0.25,
                          max: 1.0,
                          onChanged: settingsProvider.setBrightness,
                        ),
                      ),
                      SizedBox(
                        width: 38,
                        child: Text(
                          '$brightnessPercent%',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _buildBarTogglePill(
                        icon: settings.showPageBar
                            ? Icons.visibility_rounded
                            : Icons.visibility_off_outlined,
                        label: '頁數',
                        active: settings.showPageBar,
                        tooltip: settings.showPageBar ? '隱藏頁數條' : '顯示頁數條',
                        onTap: () => settingsProvider
                            .setShowPageBar(!settings.showPageBar),
                      ),
                    ],
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        _buildBarTogglePill(
                          icon: Icons.brightness_6_outlined,
                          label: '光暗 $brightnessPercent%',
                          active: false,
                          tooltip: '顯示光暗度條',
                          onTap: () =>
                              settingsProvider.setShowBrightnessBar(true),
                        ),
                        const Spacer(),
                        _buildBarTogglePill(
                          icon: settings.showPageBar
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_outlined,
                          label: pageCountSummary,
                          active: settings.showPageBar,
                          tooltip: settings.showPageBar ? '隱藏頁數條' : '顯示頁數條',
                          onTap: () => settingsProvider
                              .setShowPageBar(!settings.showPageBar),
                        ),
                      ],
                    ),
                  ),

                // 2. Page Progress Slider (placed BELOW brightness, toggleable;
                // dragging shows thumbnail preview with zero reader rebuilds and jumps on release)
                if (settings.showPageBar)
                  ValueListenableBuilder<int?>(
                    valueListenable: _sliderPreviewPageNotifier,
                    builder: (context, previewIdx, _) {
                      final activeIndex =
                          (previewIdx ?? _currentPageIndex).clamp(0, maxPageIndex);
                      return Row(
                        children: [
                          SizedBox(
                            width: 44,
                            child: Text(
                              _pages.isEmpty ? '0' : '${activeIndex + 1}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Slider(
                              key: const ValueKey('reader_page_slider'),
                              value: activeIndex.toDouble(),
                              min: 0,
                              max: maxPageIndex > 0
                                  ? maxPageIndex.toDouble()
                                  : 1,
                              divisions:
                                  maxPageIndex > 0 ? maxPageIndex : null,
                              onChangeStart: _pages.length <= 1
                                  ? null
                                  : (val) {
                                      _sliderPreviewPageNotifier.value =
                                          val.round();
                                    },
                              onChanged: _pages.length <= 1
                                  ? null
                                  : (val) {
                                      _sliderPreviewPageNotifier.value =
                                          val.round();
                                    },
                              onChangeEnd: _pages.length <= 1
                                  ? null
                                  : (val) {
                                      final target = val.round();
                                      _sliderPreviewPageNotifier.value = null;
                                      _jumpToPage(target);
                                    },
                            ),
                          ),
                          SizedBox(
                            width: 44,
                            child: Text(
                              '${_pages.length}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                // 3. Chapter & Webtoon Quick Controls
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: _hasPrevChapter
                          ? () => _loadChapter(_chapterIndex - 1)
                          : null,
                      icon: const Icon(Icons.skip_previous_rounded),
                      label: const Text('上一話'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        disabledForegroundColor: Colors.white30,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _openChapterSheet,
                      icon: const Icon(Icons.list_rounded),
                      label: const Text('目錄'),
                      style: TextButton.styleFrom(foregroundColor: Colors.white),
                    ),
                    if (_effectiveReadingMode(settings) == ReadingMode.webtoon)
                      TextButton.icon(
                        onPressed: _openDisplaySettingsSheet,
                        icon: const Icon(Icons.aspect_ratio_rounded, size: 18),
                        label: const Text('比例/捲動'),
                        style:
                            TextButton.styleFrom(foregroundColor: Colors.white),
                      ),
                    TextButton.icon(
                      onPressed: _hasNextChapter
                          ? () => _loadChapter(_chapterIndex + 1)
                          : null,
                      icon: const Icon(Icons.skip_next_rounded),
                      label: const Text('下一話'),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        disabledForegroundColor: Colors.white30,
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
      ),
    );
  }
}

class _MangaEdgeTurnZone extends StatefulWidget {
  const _MangaEdgeTurnZone({
    super.key,
    required this.isLeft,
    required this.showDesktopHint,
    required this.label,
    required this.onTap,
  });

  final bool isLeft;
  final bool showDesktopHint;
  final String label;
  final VoidCallback onTap;

  @override
  State<_MangaEdgeTurnZone> createState() => _MangaEdgeTurnZoneState();
}

class _MangaEdgeTurnZoneState extends State<_MangaEdgeTurnZone> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: widget.onTap,
        child: widget.showDesktopHint
            ? AnimatedOpacity(
                duration: const Duration(milliseconds: 140),
                opacity: _hovered ? 0.92 : 0.25,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 12),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        widget.isLeft
                            ? Icons.chevron_left_rounded
                            : Icons.chevron_right_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                      Text(
                        widget.label,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : const SizedBox.shrink(),
      ),
    );
  }
}

/// Full-viewport zoomable wrapper for Double-Page Spread mode.
/// Keeps 1-finger 1.0x swipes passing straight to [PageView] across the entire
/// screen (including black margins) while enabling pinch-to-zoom, double-tap zoom,
/// and desktop mouse-wheel page turning without accidental zoom.
class _ZoomableSpreadPage extends StatefulWidget {
  const _ZoomableSpreadPage({
    super.key,
    required this.child,
    this.enableDoubleTapZoom = true,
    this.doubleTapZoomScale = 2.0,
    this.onZoomChanged,
    this.onMultiTouchChanged,
    this.onMouseWheelScroll,
  });

  final Widget child;
  final bool enableDoubleTapZoom;
  final double doubleTapZoomScale;
  final ValueChanged<bool>? onZoomChanged;
  final ValueChanged<bool>? onMultiTouchChanged;
  final ValueChanged<PointerScrollEvent>? onMouseWheelScroll;

  @override
  State<_ZoomableSpreadPage> createState() => _ZoomableSpreadPageState();
}

class _ZoomableSpreadPageState extends State<_ZoomableSpreadPage> {
  final TransformationController _controller = TransformationController();
  TapDownDetails? _doubleTapDetails;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onTransformChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onTransformChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onTransformChanged() {
    final zoomed = _controller.value.getMaxScaleOnAxis() > 1.02;
    if (zoomed != _isZoomed) {
      setState(() => _isZoomed = zoomed);
      widget.onZoomChanged?.call(_isZoomed);
    }
  }

  void _handleDoubleTap() {
    if (!widget.enableDoubleTapZoom) return;
    if (_isZoomed) {
      _controller.value = Matrix4.identity();
      return;
    }
    final pos = _doubleTapDetails?.localPosition ?? Offset.zero;
    final targetScale = widget.doubleTapZoomScale.clamp(1.25, 4.0);
    _controller.value = Matrix4.identity()
      ..translate(-pos.dx * (targetScale - 1), -pos.dy * (targetScale - 1))
      ..scale(targetScale);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: ColoredBox(
        color: Colors.transparent,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onDoubleTapDown: widget.enableDoubleTapZoom
              ? (d) => _doubleTapDetails = d
              : null,
          onDoubleTap: widget.enableDoubleTapZoom ? _handleDoubleTap : null,
          child: NoWheelZoomInteractiveViewer(
            transformationController: _controller,
            minScale: 1.0,
            maxScale: 4.0,
            panEnabled: _isZoomed,
            onMultiTouchChanged: widget.onMultiTouchChanged,
            onMouseWheelScroll: widget.onMouseWheelScroll,
            child: SizedBox.expand(child: widget.child),
          ),
        ),
      ),
    );
  }
}
