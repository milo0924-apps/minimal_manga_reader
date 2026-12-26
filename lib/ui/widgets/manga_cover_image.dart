import 'dart:collection';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/web_proxy.dart';

/// Cached cover image widget supporting custom HTTP headers (User-Agent / Referer),
/// plus an automatic multi-strategy [Dio] byte-fetch fallback (normal headers,
/// desktop UA, no-Referer, thumbnail suffix stripping, and CopyManga CDN host
/// normalization) and concise inline error diagnostics with tap-to-retry.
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

  /// Rewrites legacy/broken CopyManga CDN hosts (e.g. `hi77-overseas.mangafunb.fun`)
  /// to the active `s<letter>.mangafunb.fun` host based on the URL path prefix.
  static String? rewriteCopyMangaFallbackUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return null;
    final hostLower = uri.host.toLowerCase();
    final isCopyHost = hostLower.contains('mangafunb') ||
        hostLower.contains('mangacopy') ||
        hostLower.contains('copy-manga') ||
        hostLower.contains('hi77');
    if (!isCopyHost) return null;

    final segments = uri.pathSegments;
    if (segments.isEmpty) return null;
    final first = segments.first.toLowerCase();
    String? targetHost;
    if (first == 'book' || first == 'topic' || first == 'recommend') {
      targetHost = 's3.mangafunb.fun';
    } else if (first.length == 1 && RegExp(r'^[a-z]$').hasMatch(first)) {
      targetHost = 's$first.mangafunb.fun';
    }
    if (targetHost == null || targetHost == hostLower) return null;
    return uri.replace(scheme: 'https', host: targetHost).toString();
  }

  /// Strips `.328x422.jpg` / `.328x422.webp` thumbnail suffixes to try original cover.
  static String? stripThumbnailSuffix(String url) {
    final stripped = url.replaceFirst(
      RegExp(r'\.\d+x\d+\.(?:jpg|jpeg|png|webp)$', caseSensitive: false),
      '',
    );
    return stripped != url ? stripped : null;
  }

  @override
  State<MangaCoverImage> createState() => _MangaCoverImageState();
}

class _MangaCoverImageState extends State<MangaCoverImage> {
  static const String _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/128.0.0.0 Safari/537.36';
  static const String _safeAccept =
      'image/jpeg,image/png,image/webp,image/*,*/*;q=0.8';

  static final Dio _fallbackDio = WebProxy.createDio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 15),
      followRedirects: true,
      responseType: ResponseType.bytes,
      validateStatus: (status) => status != null && status < 600,
    ),
  );

  // In-memory LRU cache for fallback-recovered cover bytes so scrolling is instant.
  static final LinkedHashMap<String, Uint8List> _memoryFallbackCache =
      LinkedHashMap<String, Uint8List>();
  static const int _maxFallbackCacheEntries = 100;

  Uint8List? _fallbackBytes;
  bool _fallbackAttempted = false;
  bool _isFallbackLoading = false;
  String? _shortErrorTag;
  String? _fullErrorDetail;
  int _retryGeneration = 0;

  String get _normalizedUrl {
    final trimmed = widget.imageUrl.trim();
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    return trimmed;
  }

  Map<String, String> get _effectiveHeaders {
    final map = Map<String, String>.from(widget.headers);
    // Avoid requesting image/avif since Flutter Android does not decode AVIF natively.
    final accept = map['Accept'] ?? map['accept'];
    if (accept == null || accept.contains('avif')) {
      map.remove('accept');
      map['Accept'] = _safeAccept;
    }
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
      _shortErrorTag = null;
      _fullErrorDetail = null;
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

  static String _summarizeError(Object error) {
    if (error is DioException) {
      final code = error.response?.statusCode;
      if (code != null) return 'HTTP $code';
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return '連線逾時';
      }
      final innerStr = error.error?.toString() ?? '';
      if (innerStr.contains('HandshakeException') ||
          innerStr.contains('TlsException')) {
        return 'SSL 錯誤';
      }
      if (innerStr.contains('SocketException')) {
        final msg = innerStr.toLowerCase();
        if (msg.contains('failed host lookup') || msg.contains('no address')) {
          return 'DNS 失敗';
        }
        return '連線中斷';
      }
      return '網路錯誤';
    }
    final s = error.toString();
    final httpMatch = RegExp(r'statusCode[:\s]+(\d{3})').firstMatch(s);
    if (httpMatch != null) return 'HTTP ${httpMatch.group(1)}';
    if (s.contains('HandshakeException') || s.contains('TlsException')) {
      return 'SSL 錯誤';
    }
    if (s.contains('Failed host lookup')) return 'DNS 失敗';
    if (s.contains('SocketException')) return '連線失敗';
    return '載入失敗';
  }

  void _triggerFallbackOnce(Object initialError) {
    if (_fallbackAttempted || _isFallbackLoading) return;
    final url = _normalizedUrl;
    if (url.isEmpty ||
        !(url.startsWith('http://') || url.startsWith('https://'))) {
      return;
    }
    _fallbackAttempted = true;
    _shortErrorTag = _summarizeError(initialError);
    _fullErrorDetail = '$initialError';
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

    final candidateUrls = <String>[
      url,
      if (MangaCoverImage.rewriteCopyMangaFallbackUrl(url) != null)
        MangaCoverImage.rewriteCopyMangaFallbackUrl(url)!,
      if (MangaCoverImage.stripThumbnailSuffix(url) != null)
        MangaCoverImage.stripThumbnailSuffix(url)!,
    ];

    final headerVariants = <Map<String, String>>[
      _effectiveHeaders,
      {
        'User-Agent': _desktopUa,
        if (_effectiveHeaders.containsKey('Referer'))
          'Referer': _effectiveHeaders['Referer']!,
        'Accept': _safeAccept,
        'Connection': 'close',
      },
      {
        'User-Agent': _desktopUa,
        'Accept': _safeAccept,
        'Connection': 'close',
      },
    ];

    Uint8List? recovered;
    String? lastTag = _shortErrorTag;
    String? lastDetail = _fullErrorDetail;

    outer:
    for (final candidate in candidateUrls) {
      for (final hdrs in headerVariants) {
        try {
          final response = await _fallbackDio.get<List<int>>(
            candidate,
            options: Options(
              headers: hdrs,
              responseType: ResponseType.bytes,
            ),
          );
          final status = response.statusCode ?? 0;
          if (status == 200 && response.data != null) {
            final bytes = Uint8List.fromList(response.data!);
            if (_looksLikeImageBytes(bytes)) {
              recovered = bytes;
              break outer;
            } else {
              lastTag = '非圖片(${bytes.length}B)';
              lastDetail =
                  'HTTP 200 但非支援圖片格式 (ct=${response.headers.value('content-type')}, len=${bytes.length})';
            }
          } else {
            lastTag = 'HTTP $status';
            lastDetail = 'HTTP $status on $candidate';
          }
        } catch (e) {
          lastTag = _summarizeError(e);
          lastDetail = '$e';
        }
      }
    }

    // Native fallback: if direct cover fetch failed for edge-proxied CDNs
    // (e.g. cf.mhgui.com / i.hamreus.com on blocked Wi-Fi / mobile networks),
    // try the optimal edge proxy (EU Edge for origin hosts, CF Worker for cf.*).
    if (recovered == null && !kIsWeb) {
      final edgeFallbackUrl = WebProxy.buildNativeEdgeFallbackUrl(
        url,
        headers: _effectiveHeaders,
      );
      if (edgeFallbackUrl != null) {
        try {
          final response = await _fallbackDio.get<List<int>>(
            edgeFallbackUrl,
            options: Options(
              headers: const {'Accept': _safeAccept},
              responseType: ResponseType.bytes,
            ),
          );
          if ((response.statusCode ?? 0) == 200 && response.data != null) {
            final bytes = Uint8List.fromList(response.data!);
            if (_looksLikeImageBytes(bytes)) {
              recovered = bytes;
              WebProxy.markCloudflarePreferredFor(url);
            }
          }
        } catch (e) {
          lastTag = _summarizeError(e);
          lastDetail = '$e';
        }
      }
    }

    if (!mounted) return;
    if (recovered != null) {
      _cachePut(url, recovered);
      setState(() {
        _fallbackBytes = recovered;
        _isFallbackLoading = false;
        _shortErrorTag = null;
        _fullErrorDetail = null;
      });
    } else {
      setState(() {
        _isFallbackLoading = false;
        _shortErrorTag = lastTag ?? '載入失敗';
        _fullErrorDetail = lastDetail;
      });
    }
  }

  void _manualRetry() {
    setState(() {
      _fallbackBytes = null;
      _fallbackAttempted = false;
      _isFallbackLoading = false;
      _shortErrorTag = null;
      _fullErrorDetail = null;
      _retryGeneration++;
    });
  }

  void _showErrorDetails(BuildContext context) {
    final detail = 'URL: $_normalizedUrl\n錯誤: ${_fullErrorDetail ?? _shortErrorTag ?? '未知'}';
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('封面載入診斷'),
        content: SelectableText(
          detail,
          style: const TextStyle(fontSize: 12),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: detail));
              Navigator.of(ctx).pop();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已複製封面診斷資訊')),
              );
            },
            child: const Text('複製'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _manualRetry();
            },
            child: const Text('重新載入'),
          ),
        ],
      ),
    );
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
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => _buildErrorBox(context, colorScheme),
        ),
      );
    }

    final displayUrl = WebProxy.proxyImageUrl(url, _effectiveHeaders);

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: CachedNetworkImage(
        key: ValueKey('${displayUrl}_$_retryGeneration'),
        imageUrl: displayUrl,
        httpHeaders: kIsWeb ? null : _effectiveHeaders,
        fit: widget.fit,
        filterQuality: FilterQuality.medium,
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
        errorWidget: (context, _, error) {
          _triggerFallbackOnce(error);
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
          return _buildErrorBox(context, colorScheme);
        },
      ),
    );
  }

  Widget _buildErrorBox(BuildContext context, ColorScheme colorScheme) {
    final host = Uri.tryParse(_normalizedUrl)?.host ?? '';
    return GestureDetector(
      onTap: _manualRetry,
      onLongPress: () => _showErrorDetails(context),
      child: Container(
        padding: const EdgeInsets.all(4),
        color: colorScheme.surfaceContainerHighest,
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.broken_image_outlined,
              size: 20,
              color: colorScheme.onSurfaceVariant,
            ),
            if (_shortErrorTag != null) ...[
              const SizedBox(height: 3),
              Text(
                _shortErrorTag!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 8.5,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (host.isNotEmpty)
              Text(
                host.split('.').first,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 8,
                  color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
