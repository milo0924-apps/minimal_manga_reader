import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Cached cover image widget supporting custom HTTP headers (User-Agent / Referer).
class MangaCoverImage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: CachedNetworkImage(
        imageUrl: imageUrl,
        httpHeaders: headers.isEmpty ? null : headers,
        fit: fit,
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
        errorWidget: (context, _, __) => Container(
          color: colorScheme.surfaceContainerHighest,
          alignment: Alignment.center,
          child: Icon(
            Icons.broken_image_outlined,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
