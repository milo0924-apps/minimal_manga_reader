import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/network/web_proxy.dart';
import 'local_file_image.dart';

/// Pinch-to-zoom & double-tap zoomable manga page widget for Manga (horizontal) mode.
/// Supports both network URLs (with custom headers) and local offline files.
/// Notifies parent via [onZoomChanged] so [PageView] locks horizontal swiping while zoomed in.
class ReaderZoomablePage extends StatefulWidget {
  const ReaderZoomablePage({
    super.key,
    required this.imageUrl,
    required this.headers,
    required this.pageNumber,
    this.localFilePath,
    this.onZoomChanged,
  });

  final String imageUrl;
  final Map<String, String> headers;
  final int pageNumber;
  final String? localFilePath;
  final ValueChanged<bool>? onZoomChanged;

  @override
  State<ReaderZoomablePage> createState() => _ReaderZoomablePageState();
}

class _ReaderZoomablePageState extends State<ReaderZoomablePage> {
  final TransformationController _controller = TransformationController();
  TapDownDetails? _doubleTapDetails;
  bool _isZoomed = false;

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
      _isZoomed = zoomed;
      widget.onZoomChanged?.call(_isZoomed);
    }
  }

  void _handleDoubleTap() {
    if (_isZoomed) {
      _controller.value = Matrix4.identity();
      return;
    }

    final position = _doubleTapDetails?.localPosition ?? Offset.zero;
    const targetScale = 2.4;
    _controller.value = Matrix4.identity()
      ..translate(-position.dx * (targetScale - 1), -position.dy * (targetScale - 1))
      ..scale(targetScale);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: (details) => _doubleTapDetails = details,
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _controller,
        minScale: 1.0,
        maxScale: 4.0,
        panEnabled: _isZoomed,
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
              : CachedNetworkImage(
                  imageUrl: WebProxy.proxyImageUrl(
                    widget.imageUrl,
                    widget.headers,
                  ),
                  httpHeaders:
                      (kIsWeb || widget.headers.isEmpty) ? null : widget.headers,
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
    );
  }
}
