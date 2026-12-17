import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/manga_page.dart';
import 'local_file_image.dart';
import 'manga_page_image.dart';

/// Floating thumbnail preview card shown above the Reader page slider while
/// scrubbing. Page numbers update immediately at 60 FPS, while remote thumbnail
/// loading is lightly debounced so fast scrubbing across hundreds of pages
/// never floods the network or stutters the main reader view.
class ReaderPagePreviewCard extends StatefulWidget {
  const ReaderPagePreviewCard({
    super.key,
    required this.pages,
    required this.pageIndex,
    this.imageDebounce = const Duration(milliseconds: 90),
  });

  final List<MangaPage> pages;
  final int pageIndex;
  final Duration imageDebounce;

  @override
  State<ReaderPagePreviewCard> createState() => _ReaderPagePreviewCardState();
}

class _ReaderPagePreviewCardState extends State<ReaderPagePreviewCard> {
  late int _displayedImageIndex;
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _displayedImageIndex = _clampIndex(widget.pageIndex);
  }

  @override
  void didUpdateWidget(covariant ReaderPagePreviewCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextIdx = _clampIndex(widget.pageIndex);
    if (nextIdx == _displayedImageIndex) return;

    _debounceTimer?.cancel();
    final nextPage =
        widget.pages.isNotEmpty ? widget.pages[nextIdx] : null;
    if (nextPage != null && nextPage.isLocalFile) {
      _displayedImageIndex = nextIdx;
      return;
    }

    _debounceTimer = Timer(widget.imageDebounce, () {
      if (!mounted) return;
      setState(() => _displayedImageIndex = nextIdx);
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }

  int _clampIndex(int raw) {
    if (widget.pages.isEmpty) return 0;
    return raw.clamp(0, widget.pages.length - 1);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pages.isEmpty) return const SizedBox.shrink();
    final safeTarget = _clampIndex(widget.pageIndex);
    final safeImageIdx = _clampIndex(_displayedImageIndex);
    final page = widget.pages[safeImageIdx];

    return Material(
      key: const ValueKey('reader_slider_preview_card'),
      color: Colors.transparent,
      child: Container(
        width: 156,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xEB14151C),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x88000000),
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: 140,
                height: 196,
                color: Colors.black,
                child: page.isLocalFile
                    ? buildLocalFileImage(
                        page.localFilePath!,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => const Center(
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white38,
                            size: 28,
                          ),
                        ),
                      )
                    : MangaPageImage(
                        key: ValueKey('slider_thumb_${page.imageUrl}'),
                        imageUrl: page.imageUrl,
                        headers: page.headers,
                        fit: BoxFit.contain,
                        maxAutoRetries: 1,
                        placeholder: (_, __) => const Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white54,
                            ),
                          ),
                        ),
                        errorWidget: (_, __, ___) => const Center(
                          child: Icon(
                            Icons.image_not_supported_outlined,
                            color: Colors.white38,
                            size: 26,
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '第 ${safeTarget + 1} / ${widget.pages.length} 頁',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              '放開手指跳轉至此頁',
              style: TextStyle(
                color: Colors.white60,
                fontSize: 10.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Floating preview card shown above the Light Novel page slider while scrubbing.
class NovelPagePreviewCard extends StatelessWidget {
  const NovelPagePreviewCard({
    super.key,
    required this.pageNumber,
    required this.totalPages,
    required this.isVolumeMode,
    required this.sectionTitle,
    required this.snippet,
  });

  final int pageNumber;
  final int totalPages;
  final bool isVolumeMode;
  final String sectionTitle;
  final String snippet;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('novel_slider_preview_card'),
      color: Colors.transparent,
      child: Container(
        width: 248,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xEB14151C),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x88000000),
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  isVolumeMode
                      ? '整卷 第 $pageNumber / $totalPages 頁'
                      : '第 $pageNumber / $totalPages 頁',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                const Text(
                  '放開跳轉',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                ),
              ],
            ),
            if (sectionTitle.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                sectionTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (snippet.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                snippet,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11.5,
                  height: 1.45,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
