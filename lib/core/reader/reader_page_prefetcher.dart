import 'dart:async';

import '../../models/manga_page.dart';

/// Priority-ordered, concurrency-limited manga page prefetcher.
///
/// Key guarantees:
/// 1. **Priority ordering**: Always downloads pages closest to the reader's
///    current anchor (`anchor + 1`, `anchor + 2`, ...) first, then warms the
///    immediately preceding page (`anchor - 1`) for instant back-flip, and
///    finally preloads the first few pages of the next chapter.
/// 2. **Dynamic re-prioritization**: When the user flips pages or jumps via the
///    page slider, the next free worker immediately switches to the new anchor
///    instead of draining obsolete pages first.
/// 3. **Bounded concurrency**: Caps simultaneous downloads (`maxConcurrency`,
///    default 3) so background prefetch never starves the visible page or
///    triggers CDN rate limits (503).
/// 4. **Generation safety**: Switching chapters or disposing bumps an internal
///    generation counter so stale in-flight completions are cleanly ignored.
class ReaderPagePrefetcher {
  ReaderPagePrefetcher({
    required this.loadImage,
    int maxConcurrency = 3,
    this.maxRetriesPerPage = 1,
    Duration interRequestDelay = Duration.zero,
  })  : assert(maxConcurrency > 0),
        _maxConcurrency = maxConcurrency,
        _interRequestDelay = interRequestDelay;

  final Future<void> Function(MangaPage page) loadImage;
  int _maxConcurrency;
  Duration _interRequestDelay;
  final int maxRetriesPerPage;

  int get maxConcurrency => _maxConcurrency;
  Duration get interRequestDelay => _interRequestDelay;

  /// Dynamically adjusts concurrency & pacing (e.g. drops to 1 + 220ms spacing
  /// when reading Manhuagui over the shared EU Edge Proxy to prevent CDN
  /// concurrency throttling, and restores 3 + 0ms on direct/fast sources).
  void setConcurrency(
    int maxConcurrency, {
    Duration interRequestDelay = Duration.zero,
  }) {
    assert(maxConcurrency > 0);
    _maxConcurrency = maxConcurrency;
    _interRequestDelay = interRequestDelay;
  }

  int _generation = 0;
  Timer? _paceTimer;
  List<MangaPage> _pages = const [];
  List<MangaPage> _nextChapterPages = const [];
  int _nextChapterPrefetchCount = 0;
  int _anchorIndex = 0;
  int _aheadCount = 0;

  int _inFlightCount = 0;
  final Set<String> _inFlightUrls = <String>{};
  final Set<String> _completedUrls = <String>{};
  final Map<String, int> _failureCounts = <String, int>{};
  bool _disposed = false;

  int get completedCount => _completedUrls.length;
  int get inFlightCount => _inFlightCount;
  bool isUrlCompleted(String url) => _completedUrls.contains(url);

  /// Resets the queue for a newly loaded chapter.
  void setChapter(List<MangaPage> pages) {
    if (_disposed) return;
    _paceTimer?.cancel();
    _paceTimer = null;
    _generation++;
    _pages = List<MangaPage>.unmodifiable(pages);
    _nextChapterPages = const [];
    _nextChapterPrefetchCount = 0;
    _anchorIndex = 0;
    _aheadCount = 0;
    _inFlightCount = 0;
    _inFlightUrls.clear();
    _completedUrls.clear();
    _failureCounts.clear();
  }

  /// Updates the current reading position and desired look-ahead window,
  /// immediately scheduling pending prefetches in strict distance order.
  void prefetchFrom({
    required int anchorIndex,
    required int aheadCount,
  }) {
    if (_disposed || _pages.isEmpty) return;
    _anchorIndex = anchorIndex.clamp(0, _pages.length - 1);
    _aheadCount = aheadCount.clamp(0, 30);
    if (_aheadCount <= 0) return;
    _pump();
  }

  /// Registers the upcoming chapter's page list so the first [count] pages
  /// warm up once the current chapter's priority window is satisfied.
  void setNextChapterPages(
    List<MangaPage> pages, {
    int count = 3,
  }) {
    if (_disposed) return;
    _nextChapterPages = List<MangaPage>.unmodifiable(pages);
    _nextChapterPrefetchCount = count.clamp(0, 6);
    if (_aheadCount > 0) {
      _pump();
    }
  }

  void dispose() {
    _disposed = true;
    _paceTimer?.cancel();
    _paceTimer = null;
    _generation++;
    _inFlightUrls.clear();
    _completedUrls.clear();
    _failureCounts.clear();
    _inFlightCount = 0;
  }

  bool _isEligible(MangaPage page) {
    if (page.isLocalFile || page.imageUrl.isEmpty) return false;
    final url = page.imageUrl;
    if (_completedUrls.contains(url) || _inFlightUrls.contains(url)) {
      return false;
    }
    final failures = _failureCounts[url] ?? 0;
    return failures <= maxRetriesPerPage;
  }

  MangaPage? _pickNextPendingPage() {
    if (_aheadCount <= 0 || _pages.isEmpty) return null;

    // 1. Highest priority: upcoming pages in current chapter (nearest first).
    final end = (_anchorIndex + _aheadCount).clamp(0, _pages.length - 1);
    for (var i = _anchorIndex + 1; i <= end; i++) {
      final candidate = _pages[i];
      if (_isEligible(candidate)) return candidate;
    }

    // 2. Secondary priority: immediately preceding page for instant back-flip.
    if (_anchorIndex > 0) {
      final prev = _pages[_anchorIndex - 1];
      if (_isEligible(prev)) return prev;
    }

    // 3. Tertiary priority: first few pages of the prefetched next chapter.
    if (_nextChapterPages.isNotEmpty && _nextChapterPrefetchCount > 0) {
      final nextEnd = (_nextChapterPrefetchCount - 1)
          .clamp(0, _nextChapterPages.length - 1);
      for (var i = 0; i <= nextEnd; i++) {
        final candidate = _nextChapterPages[i];
        if (_isEligible(candidate)) return candidate;
      }
    }

    return null;
  }

  void _pump() {
    if (_disposed || _paceTimer != null) return;
    while (!_disposed && _inFlightCount < _maxConcurrency) {
      final next = _pickNextPendingPage();
      if (next == null) break;
      _startLoad(next, _generation);
    }
  }

  void _scheduleNextPump(int gen) {
    if (_disposed || gen != _generation) return;
    if (_interRequestDelay <= Duration.zero) {
      _pump();
      return;
    }
    if (_paceTimer != null) return;
    _paceTimer = Timer(_interRequestDelay, () {
      _paceTimer = null;
      if (_disposed || gen != _generation) return;
      _pump();
    });
  }

  void _startLoad(MangaPage page, int gen) {
    final url = page.imageUrl;
    _inFlightCount++;
    _inFlightUrls.add(url);

    unawaited(
      Future<void>.sync(() => loadImage(page)).then(
        (_) {
          if (_disposed || gen != _generation) return;
          _completedUrls.add(url);
          _failureCounts.remove(url);
        },
        onError: (_) {
          if (_disposed || gen != _generation) return;
          _failureCounts[url] = (_failureCounts[url] ?? 0) + 1;
        },
      ).whenComplete(() {
        if (_disposed || gen != _generation) return;
        _inFlightUrls.remove(url);
        if (_inFlightCount > 0) _inFlightCount--;
        _scheduleNextPump(gen);
      }),
    );
  }
}
