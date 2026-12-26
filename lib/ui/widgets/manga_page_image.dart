import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/crypto/jmcomic_descrambler.dart';
import '../../core/network/web_proxy.dart';

/// Displays a manga page or thumbnail image, automatically performing:
/// 1. Automatic exponential-backoff reload when a page image fails to load
///    (evicting failed cache entries so a fresh network request is issued), plus
///    a one-tap manual reload button if all automatic retries fail.
/// 2. GPU strip-descrambling via `Canvas.drawImageRect` for JMComic (18comic) images.
class MangaPageImage extends StatefulWidget {
  const MangaPageImage({
    super.key,
    required this.imageUrl,
    required this.headers,
    this.fit = BoxFit.fitWidth,
    this.width,
    this.height,
    this.placeholder,
    this.errorWidget,
    this.filterQuality = FilterQuality.medium,
    this.memCacheWidth,
    this.maxAutoRetries = 3,
    this.retryDelays = const [
      Duration(milliseconds: 1200),
      Duration(milliseconds: 2500),
      Duration(milliseconds: 4500),
    ],
  });

  final String imageUrl;
  final Map<String, String> headers;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget Function(BuildContext context, String url)? placeholder;
  final Widget Function(BuildContext context, String url, Object error)?
      errorWidget;

  /// Filtering quality used when scaling images. Defaults to [FilterQuality.medium]
  /// (bilinear + mipmaps) to eliminate screentone Moiré / checkerboard artifacts
  /// when high-resolution B&W manga pages are displayed as small thumbnails.
  final FilterQuality filterQuality;

  /// Optional in-memory decode width hint for thumbnail grids (non-Web).
  /// Disk cache retains the original full-resolution image for ReaderScreen.
  final int? memCacheWidth;

  /// Maximum number of automatic reload attempts after an image load error.
  final int maxAutoRetries;

  /// Backoff delays before each automatic retry.
  final List<Duration> retryDelays;

  @override
  State<MangaPageImage> createState() => _MangaPageImageState();
}

class _MangaPageImageState extends State<MangaPageImage> {
  int _retryGeneration = 0;
  int _autoRetryCount = 0;
  bool _isSchedulingRetry = false;
  Timer? _retryTimer;

  @override
  void didUpdateWidget(covariant MangaPageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _retryTimer?.cancel();
      _retryGeneration = 0;
      _autoRetryCount = 0;
      _isSchedulingRetry = false;
    }
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    super.dispose();
  }

  Duration _delayForAttempt(int attemptIndex) {
    if (widget.retryDelays.isEmpty) return const Duration(seconds: 2);
    final idx = attemptIndex.clamp(0, widget.retryDelays.length - 1);
    return widget.retryDelays[idx];
  }

  int _effectiveMaxRetries(String effectiveUrl) {
    final isThrottledEu = effectiveUrl.startsWith(WebProxy.euProxyEndpoint) ||
        effectiveUrl.startsWith(WebProxy.euProxyAbsoluteEndpoint);
    return isThrottledEu && widget.maxAutoRetries < 4
        ? 4
        : widget.maxAutoRetries;
  }

  void _scheduleAutoRetry(String effectiveUrl) {
    final maxRetries = _effectiveMaxRetries(effectiveUrl);
    if (_isSchedulingRetry || _autoRetryCount >= maxRetries) return;
    _isSchedulingRetry = true;
    final delay = _delayForAttempt(_autoRetryCount);
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () async {
      if (!mounted) return;
      await _evictAndBump(effectiveUrl, incrementAuto: true);
    });
  }

  Future<void> _manualRetry(String effectiveUrl) async {
    _retryTimer?.cancel();
    _isSchedulingRetry = false;
    _autoRetryCount = 0;
    await _evictAndBump(effectiveUrl, incrementAuto: false);
  }

  Future<void> _evictAndBump(
    String effectiveUrl, {
    required bool incrementAuto,
  }) async {
    try {
      await CachedNetworkImage.evictFromCache(effectiveUrl);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _isSchedulingRetry = false;
      if (incrementAuto) _autoRetryCount++;
      _retryGeneration++;
    });
  }

  Widget _buildRetryingPlaceholder(BuildContext context, String effectiveUrl) {
    final maxRetries = _effectiveMaxRetries(effectiveUrl);
    final nextAttempt = (_autoRetryCount + 1).clamp(1, maxRetries);
    return SizedBox(
      height: widget.height ?? 260,
      width: widget.width,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '圖片載入失敗，自動重新載入中 ($nextAttempt/$maxRetries)...',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white60,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFinalError(
    BuildContext context,
    String effectiveUrl,
    Object error,
  ) {
    final inner = widget.errorWidget != null
        ? widget.errorWidget!(context, effectiveUrl, error)
        : const SizedBox(
            height: 200,
            child: Center(
              child: Icon(Icons.broken_image_outlined, size: 32),
            ),
          );

    return GestureDetector(
      key: const ValueKey('manga_page_manual_retry'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _manualRetry(effectiveUrl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          inner,
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => _manualRetry(effectiveUrl),
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: const Text('重新載入圖片'),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white70,
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slices = JmComicDescrambler.sliceCountFromUrl(widget.imageUrl);
    final resolved =
        WebProxy.resolveImageRequest(widget.imageUrl, widget.headers);
    final nativeEdgeFallback = (!kIsWeb && !resolved.isProxied && _autoRetryCount >= 1)
        ? WebProxy.buildNativeEdgeFallbackUrl(
            widget.imageUrl,
            headers: widget.headers,
          )
        : null;
    final effectiveUrl = nativeEdgeFallback ?? resolved.url;
    final effectiveHeaders =
        nativeEdgeFallback != null ? null : resolved.headers;
    final cacheKey = '${effectiveUrl}_g$_retryGeneration';

    if (slices <= 1) {
      return CachedNetworkImage(
        key: ValueKey(cacheKey),
        imageUrl: effectiveUrl,
        cacheKey: _retryGeneration == 0 ? null : cacheKey,
        httpHeaders: effectiveHeaders,
        fit: widget.fit,
        width: widget.width,
        height: widget.height,
        filterQuality: widget.filterQuality,
        memCacheWidth: widget.memCacheWidth,
        fadeInDuration: const Duration(milliseconds: 90),
        fadeOutDuration: const Duration(milliseconds: 60),
        imageBuilder: nativeEdgeFallback != null
            ? (ctx, provider) {
                WebProxy.markCloudflarePreferredFor(widget.imageUrl);
                return Image(
                  image: provider,
                  fit: widget.fit,
                  width: widget.width,
                  height: widget.height,
                  filterQuality: widget.filterQuality,
                );
              }
            : null,
        placeholder: widget.placeholder,
        errorWidget: (ctx, url, err) {
          if (_autoRetryCount < _effectiveMaxRetries(effectiveUrl)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _scheduleAutoRetry(effectiveUrl);
            });
            return _buildRetryingPlaceholder(ctx, effectiveUrl);
          }
          return _buildFinalError(ctx, effectiveUrl, err);
        },
      );
    }

    return _DescrambledNetworkImage(
      key: ValueKey(cacheKey),
      imageUrl: effectiveUrl,
      cacheKey: _retryGeneration == 0 ? null : cacheKey,
      headers: effectiveHeaders,
      slices: slices,
      fit: widget.fit,
      width: widget.width,
      height: widget.height,
      filterQuality: widget.filterQuality,
      placeholder: widget.placeholder != null
          ? widget.placeholder!(context, effectiveUrl)
          : const SizedBox(
              height: 360,
              child: Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
      errorBuilder: (ctx, err) {
        if (_autoRetryCount < widget.maxAutoRetries) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _scheduleAutoRetry(effectiveUrl);
          });
          return _buildRetryingPlaceholder(ctx, effectiveUrl);
        }
        return _buildFinalError(ctx, effectiveUrl, err);
      },
    );
  }
}

class _DescrambledNetworkImage extends StatefulWidget {
  const _DescrambledNetworkImage({
    super.key,
    required this.imageUrl,
    this.cacheKey,
    required this.headers,
    required this.slices,
    required this.fit,
    this.width,
    this.height,
    this.filterQuality = FilterQuality.medium,
    required this.placeholder,
    required this.errorBuilder,
  });

  final String imageUrl;
  final String? cacheKey;
  final Map<String, String>? headers;
  final int slices;
  final BoxFit fit;
  final double? width;
  final double? height;
  final FilterQuality filterQuality;
  final Widget placeholder;
  final Widget Function(BuildContext, Object) errorBuilder;

  @override
  State<_DescrambledNetworkImage> createState() =>
      _DescrambledNetworkImageState();
}

class _DescrambledNetworkImageState extends State<_DescrambledNetworkImage> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ui.Image? _image;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant _DescrambledNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.cacheKey != widget.cacheKey) {
      _detach();
      _image = null;
      _error = null;
      _resolve();
    }
  }

  void _resolve() {
    final provider = CachedNetworkImageProvider(
      widget.imageUrl,
      cacheKey: widget.cacheKey,
      headers: widget.headers,
    );
    final stream = provider.resolve(const ImageConfiguration());
    final listener = ImageStreamListener(
      (info, _) {
        if (!mounted) return;
        setState(() {
          _image = info.image;
          _error = null;
        });
      },
      onError: (err, _) {
        if (!mounted) return;
        setState(() {
          _error = err;
        });
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _detach() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return widget.errorBuilder(context, _error!);
    }
    final img = _image;
    if (img == null) {
      return widget.placeholder;
    }

    final aspectRatio = img.width / img.height;
    final painter = _JmDescramblePainter(
      image: img,
      slices: widget.slices,
      fit: widget.fit,
      filterQuality: widget.filterQuality,
    );

    if (widget.width != null && widget.height != null) {
      return SizedBox(
        width: widget.width,
        height: widget.height,
        child: ClipRect(
          child: CustomPaint(painter: painter),
        ),
      );
    }

    if (widget.fit == BoxFit.cover) {
      return ClipRect(
        child: CustomPaint(
          painter: painter,
          size: Size.infinite,
        ),
      );
    }

    return AspectRatio(
      aspectRatio: aspectRatio,
      child: CustomPaint(
        painter: painter,
        size: Size.infinite,
      ),
    );
  }
}

class _JmDescramblePainter extends CustomPainter {
  _JmDescramblePainter({
    required this.image,
    required this.slices,
    required this.fit,
    this.filterQuality = FilterQuality.medium,
  });

  final ui.Image image;
  final int slices;
  final BoxFit fit;
  final FilterQuality filterQuality;

  @override
  void paint(Canvas canvas, Size size) {
    final imgW = image.width.toDouble();
    final imgH = image.height.toDouble();
    final fitted = applyBoxFit(fit, Size(imgW, imgH), size);
    final dstRect = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );

    // Map source coordinates proportionally onto the inscribed destination rect.
    final scaleX = dstRect.width / imgW;
    final scaleY = dstRect.height / imgH;

    final paint = Paint()
      ..filterQuality = filterQuality
      ..isAntiAlias = false;
    final totalH = image.height;
    final numSlices = slices;
    final rem = totalH % numSlices;
    final baseH = totalH ~/ numSlices;

    for (var m = 0; m < numSlices; m++) {
      var sliceH = baseH;
      var dstY = baseH * m;
      final srcY = totalH - baseH * (m + 1) - rem;
      if (m == 0) {
        sliceH += rem;
      } else {
        dstY += rem;
      }

      final src = Rect.fromLTWH(0, srcY.toDouble(), imgW, sliceH.toDouble());
      final dst = Rect.fromLTWH(
        dstRect.left,
        dstRect.top + dstY * scaleY,
        imgW * scaleX,
        sliceH * scaleY,
      );
      canvas.drawImageRect(image, src, dst, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _JmDescramblePainter oldDelegate) {
    return oldDelegate.image != image ||
        oldDelegate.slices != slices ||
        oldDelegate.fit != fit ||
        oldDelegate.filterQuality != filterQuality;
  }
}
