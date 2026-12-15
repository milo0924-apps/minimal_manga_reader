import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/crypto/jmcomic_descrambler.dart';
import '../../core/network/web_proxy.dart';

/// Displays a manga page or thumbnail image, automatically performing GPU
/// strip-descrambling via `Canvas.drawImageRect` for JMComic (18comic) images.
class MangaPageImage extends StatelessWidget {
  const MangaPageImage({
    super.key,
    required this.imageUrl,
    required this.headers,
    this.fit = BoxFit.fitWidth,
    this.width,
    this.height,
    this.placeholder,
    this.errorWidget,
  });

  final String imageUrl;
  final Map<String, String> headers;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Widget Function(BuildContext context, String url)? placeholder;
  final Widget Function(BuildContext context, String url, Object error)?
      errorWidget;

  @override
  Widget build(BuildContext context) {
    final slices = JmComicDescrambler.sliceCountFromUrl(imageUrl);
    final effectiveUrl = WebProxy.proxyImageUrl(imageUrl, headers);
    final effectiveHeaders = (kIsWeb || headers.isEmpty) ? null : headers;

    if (slices <= 1) {
      return CachedNetworkImage(
        imageUrl: effectiveUrl,
        httpHeaders: effectiveHeaders,
        fit: fit,
        width: width,
        height: height,
        placeholder: placeholder,
        errorWidget: errorWidget,
      );
    }

    return _DescrambledNetworkImage(
      imageUrl: effectiveUrl,
      headers: effectiveHeaders,
      slices: slices,
      fit: fit,
      width: width,
      height: height,
      placeholder: placeholder != null
          ? placeholder!(context, effectiveUrl)
          : const SizedBox(
              height: 360,
              child: Center(
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
      errorBuilder: (ctx, err) => errorWidget != null
          ? errorWidget!(ctx, effectiveUrl, err)
          : const SizedBox(
              height: 200,
              child: Center(
                child: Icon(Icons.broken_image_outlined, size: 32),
              ),
            ),
    );
  }
}

class _DescrambledNetworkImage extends StatefulWidget {
  const _DescrambledNetworkImage({
    required this.imageUrl,
    required this.headers,
    required this.slices,
    required this.fit,
    this.width,
    this.height,
    required this.placeholder,
    required this.errorBuilder,
  });

  final String imageUrl;
  final Map<String, String>? headers;
  final int slices;
  final BoxFit fit;
  final double? width;
  final double? height;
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
    if (oldWidget.imageUrl != widget.imageUrl) {
      _detach();
      _image = null;
      _error = null;
      _resolve();
    }
  }

  void _resolve() {
    final provider = CachedNetworkImageProvider(
      widget.imageUrl,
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
  });

  final ui.Image image;
  final int slices;
  final BoxFit fit;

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

    final paint = Paint()..filterQuality = FilterQuality.medium;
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
        oldDelegate.fit != fit;
  }
}
