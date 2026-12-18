import 'package:flutter/material.dart';

import 'local_file_image.dart';
import 'manga_page_image.dart';
import 'no_wheel_zoom_interactive_viewer.dart';

/// Pinch-to-zoom & double-tap zoomable manga page widget for Manga (horizontal) mode.
///
/// Key UX guarantees:
/// - Wraps the full viewport in `SizedBox.expand` + transparent `ColoredBox` so
///   1-finger horizontal swipes work across 100% of the screen (top, bottom,
///   left/right margins, and corners).
/// - Uses [NoWheelZoomInteractiveViewer] so desktop mouse wheel scrolls pages
///   instead of accidentally zooming, while 2-finger pinch & double-tap zoom
///   work smoothly without competing with 1-finger `PageView` swipes.
class ReaderZoomablePage extends StatefulWidget {
  const ReaderZoomablePage({
    super.key,
    required this.imageUrl,
    required this.headers,
    required this.pageNumber,
    this.localFilePath,
    this.enableDoubleTapZoom = true,
    this.doubleTapZoomScale = 2.0,
    this.onZoomChanged,
    this.onMultiTouchChanged,
    this.onWheelStep,
  });

  final String imageUrl;
  final Map<String, String> headers;
  final int pageNumber;
  final String? localFilePath;
  final bool enableDoubleTapZoom;
  final double doubleTapZoomScale;
  final ValueChanged<bool>? onZoomChanged;
  final ValueChanged<bool>? onMultiTouchChanged;
  final ValueChanged<int>? onWheelStep;

  @override
  State<ReaderZoomablePage> createState() => _ReaderZoomablePageState();
}

class _ReaderZoomablePageState extends State<ReaderZoomablePage> {
  final TransformationController _controller = TransformationController();
  TapDownDetails? _doubleTapDetails;
  bool _isZoomed = false;
  DateTime _lastWheelStepAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleTransformChange);
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTransformChange);
    _controller.dispose();
    super.dispose();
  }

  void _handleTransformChange() {
    final scale = _controller.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.02;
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

    final position = _doubleTapDetails?.localPosition ?? Offset.zero;
    final targetScale = widget.doubleTapZoomScale.clamp(1.25, 4.0);
    _controller.value = Matrix4.identity()
      ..translate(
        -position.dx * (targetScale - 1),
        -position.dy * (targetScale - 1),
      )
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
              ? (details) => _doubleTapDetails = details
              : null,
          onDoubleTap: widget.enableDoubleTapZoom ? _handleDoubleTap : null,
          child: NoWheelZoomInteractiveViewer(
            transformationController: _controller,
            minScale: 1.0,
            maxScale: 4.0,
            panEnabled: _isZoomed,
            onMultiTouchChanged: widget.onMultiTouchChanged,
            onMouseWheelScroll: (scroll) {
              if (_isZoomed) {
                final m = _controller.value.clone()
                  ..translateByDouble(0.0, -scroll.scrollDelta.dy, 0.0, 1.0);
                _controller.value = m;
                return;
              }
              final step = scroll.scrollDelta.dy < 0 ? -1 : 1;
              final now = DateTime.now();
              if (now.difference(_lastWheelStepAt).inMilliseconds >= 140) {
                _lastWheelStepAt = now;
                widget.onWheelStep?.call(step);
              }
            },
            child: SizedBox.expand(
              child: Center(
                child: (widget.localFilePath != null &&
                        widget.localFilePath!.isNotEmpty)
                    ? buildLocalFileImage(
                        widget.localFilePath!,
                        fit: BoxFit.contain,
                        errorBuilder: (context, _, __) => Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.broken_image_outlined,
                              color: Colors.white54,
                              size: 42,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '第 ${widget.pageNumber} 頁離線圖片讀取失敗',
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      )
                    : MangaPageImage(
                        imageUrl: widget.imageUrl,
                        headers: widget.headers,
                        fit: BoxFit.contain,
                        placeholder: (context, _) => SizedBox(
                          height: 260,
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const CircularProgressIndicator(strokeWidth: 2),
                                const SizedBox(height: 12),
                                Text(
                                  '第 ${widget.pageNumber} 頁載入中...',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        errorWidget: (context, _, __) => Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.broken_image_outlined,
                              color: Colors.white54,
                              size: 42,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '第 ${widget.pageNumber} 頁載入失敗',
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
