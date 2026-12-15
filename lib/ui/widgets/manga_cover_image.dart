import 'dart:collection';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

/// Cached cover image widget supporting custom HTTP headers (User-Agent / Referer),
/// plus an automatic resilient [Dio] byte-fetch fallback for CDNs that return
/// `Connection: close` or `Content-Type: binary/octet-stream` (e.g. MangaCopy's
/// `s*.mangafunb.fun`), with tap-to-retry when offline.
class MangaCoverImage extends StatefulWidget {
  const MangaCoverImage({
    super.key,
    required this.imageUrl,
    this.headers = const {},
    this.borderRadius = 10,
    this.fit = BoxFit.cover,
  });

  final String imageUrl;
  final Map<String, String> headers;
  final double borderRadius;
  final BoxFit fit;

  @override
  State<MangaCoverImage> createState() => _MangaCoverImageState();
}

class _MangaCoverImageState extends State<MangaCoverImage> {
  static final Dio _fallbackDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 15),
      followRedirects: true,
      responseType: ResponseType.bytes,
      validateStatus: (status) => status != null && status < 500,
    ),
  );

  // Small in-memory LRU cache for fallback-recovered cover bytes so scrolling is instant.
  static final LinkedHashMap<String, Uint8List> _memoryFallbackCache =
      LinkedHashMap<String, Uint8List>();
  static const int _maxFallbackCacheEntries = 80;

  Uint8List? _fallbackBytes;
  bool _fallbackAttempted = false;
  bool _isFallbackLoading = false;
  int _retryGeneration = 0;

  String get _normalizedUrl {
    final trimmed = widget.imageUrl.trim();
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    return trimmed;
  }

  Map<String, String> get _effectiveHeaders {
    final map = Map<String, String>.from(widget.headers);
    map.putIfAbsent(
      'Accept',
      () => 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
    );
    return map;
  }

  @override
  void initState() {
    super.initState();
    _fallbackBytes = _memoryFallbackCache[_normalizedUrl];
  }

  @override
  void didUpdateWidget(covariant MangaCoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _fallbackBytes = _memoryFallbackCache[_normalizedUrl];
      _fallbackAttempted = false;
      _isFallbackLoading = false;
      _retryGeneration = 0;
    }
  }

  static void _cachePut(String url, Uint8List bytes) {
    _memoryFallbackCache.remove(url);
    _memoryFallbackCache[url] = bytes;
    while (_memoryFallbackCache.length > _maxFallbackCacheEntries) {
      _memoryFallbackCache.remove(_memoryFallbackCache.keys.first);
    }
  }

  static bool _looksLikeImageBytes(Uint8List bytes) {
    if (bytes.length < 12) return false;
    // JPEG: FF D8 FF
    if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) return true;
    // PNG: 89 50 4E 47
    if (bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return true;
    }
    // GIF: 47 49 46 38
    if (bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x38) {
      return true;
    }
    // WEBP: RIFF....WEBP
    if (bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return true;
    }
    return false;
  }

  void _triggerFallbackOnce() {
    if (_fallbackAttempted || _isFallbackLoading) return;
    final url = _normalizedUrl;
    if (url.isEmpty || !(url.startsWith('http://') || url.startsWith('https://'))) {
      return;
    }
    _fallbackAttempted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _fetchViaDioFallback(url);
      }
    });
  }

  Future<void> _fetchViaDioFallback(String url) async {
    if (_isFallbackLoading) return;
    if (mounted) {
      setState(() => _isFallbackLoading = true);
    }

    // Attempt 1: full headers + Connection: close to avoid stale keep-alive sockets.
    // Attempt 2: retry without Referer in case a CDN node rejects Referer.
    final headerVariants = <Map<String, String>>[
      {
        ..._effectiveHeaders,
        'Connection': 'close',
      },
      {
        if (_effectiveHeaders.containsKey('User-Agent'))
          'User-Agent': _effectiveHeaders['User-Agent']!,
        'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
        'Connection': 'close',
      },
    ];

    Uint8List? recovered;
    for (final hdrs in headerVariants) {
      try {
        final response = await _fallbackDio.get<List<int>>(
          url,
          options: Options(
            headers: hdrs,
            responseType: ResponseType.bytes,
          ),
        );
        if (response.statusCode == 200 && response.data != null) {
          final bytes = Uint8List.fromList(response.data!);
          if (_looksLikeImageBytes(bytes)) {
            recovered = bytes;
            break;
          }
        }
      } catch (_) {
        // Try next header variant.
      }
    }

    if (!mounted) return;
    if (recovered != null) {
      _cachePut(url, recovered);
      setState(() {
        _fallbackBytes = recovered;
        _isFallbackLoading = false;
      });
    } else {
      setState(() => _isFallbackLoading = false);
    }
  }

  void _manualRetry() {
    setState(() {
      _fallbackBytes = null;
      _fallbackAttempted = false;
      _isFallbackLoading = false;
      _retryGeneration++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final url = _normalizedUrl;

    if (url.isEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: Container(
          color: colorScheme.surfaceContainerHighest,
          alignment: Alignment.center,
          child: Icon(
            Icons.menu_book_outlined,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    if (_fallbackBytes != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: Image.memory(
          _fallbackBytes!,
          fit: widget.fit,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _buildErrorBox(colorScheme),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: CachedNetworkImage(
        key: ValueKey('${url}_$_retryGeneration'),
        imageUrl: url,
        httpHeaders: _effectiveHeaders,
        fit: widget.fit,
        fadeInDuration: const Duration(milliseconds: 180),
        placeholder: (context, _) => Container(
          color: colorScheme.surfaceContainerHighest,
          alignment: Alignment.center,
          child: const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
        errorWidget: (context, _, __) {
          _triggerFallbackOnce();
          if (_isFallbackLoading) {
            return Container(
              color: colorScheme.surfaceContainerHighest,
              alignment: Alignment.center,
              child: const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          }
          return _buildErrorBox(colorScheme);
        },
      ),
    );
  }

  Widget _buildErrorBox(ColorScheme colorScheme) {
    return GestureDetector(
      onTap: _manualRetry,
      child: Container(
        color: colorScheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: Icon(
          Icons.broken_image_outlined,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
