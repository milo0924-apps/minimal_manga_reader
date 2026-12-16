import 'package:flutter/painting.dart';

/// A single screen-fitted page inside Light Novel paged (翻頁 / 擷頁) mode.
class NovelPageSlice {
  const NovelPageSlice({
    required this.pageIndex,
    required this.text,
    this.isFirstPageOfSection = false,
    this.imageUrl,
  });

  final int pageIndex;
  final String text;
  final bool isFirstPageOfSection;
  final String? imageUrl;

  bool get isImagePage => imageUrl != null && imageUrl!.isNotEmpty;
}

/// Paginates Light Novel section text into exact screen-fitted pages using
/// Flutter's [TextPainter] so horizontal page-turning never clips or overflows.
class NovelPaginator {
  NovelPaginator._();

  /// Splits [bodyText] (or an illustration [imageUrl]) into screen-sized
  /// [NovelPageSlice] entries for the given [maxWidth], [maxHeight], and [textStyle].
  static List<NovelPageSlice> paginate({
    required String bodyText,
    required TextStyle textStyle,
    required double maxWidth,
    required double maxHeight,
    String? imageUrl,
    double firstPageHeaderReserve = 76.0,
  }) {
    if (imageUrl != null && imageUrl.trim().isNotEmpty) {
      return [
        NovelPageSlice(
          pageIndex: 0,
          text: '',
          isFirstPageOfSection: true,
          imageUrl: imageUrl.trim(),
        ),
      ];
    }

    final normalized = bodyText.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) {
      return const [
        NovelPageSlice(
          pageIndex: 0,
          text: '',
          isFirstPageOfSection: true,
        ),
      ];
    }

    final safeWidth = maxWidth.clamp(160.0, 900.0);
    final safeHeight = maxHeight.clamp(140.0, 2400.0);

    final pages = <NovelPageSlice>[];
    var remaining = normalized;
    var pageIdx = 0;

    while (remaining.isNotEmpty) {
      final isFirst = pageIdx == 0;
      final availableHeight = isFirst
          ? (safeHeight - firstPageHeaderReserve).clamp(110.0, safeHeight)
          : safeHeight;

      final cut = _findPageBreakOffset(
        text: remaining,
        style: textStyle,
        maxWidth: safeWidth,
        maxHeight: availableHeight,
      );

      final chunk = remaining.substring(0, cut).trimRight();
      if (chunk.isNotEmpty || isFirst) {
        pages.add(
          NovelPageSlice(
            pageIndex: pageIdx,
            text: chunk,
            isFirstPageOfSection: isFirst,
          ),
        );
        pageIdx++;
      }

      final nextRemaining = remaining.substring(cut).trimLeft();
      if (nextRemaining.length >= remaining.length) {
        // Safety guard: guarantee forward progress even on extreme font sizes.
        final forcedEnd = remaining.length > 1 ? 1 : remaining.length;
        if (chunk.isEmpty) {
          pages.add(
            NovelPageSlice(
              pageIndex: pageIdx,
              text: remaining.substring(0, forcedEnd),
              isFirstPageOfSection: isFirst,
            ),
          );
          pageIdx++;
        }
        remaining = remaining.substring(forcedEnd).trimLeft();
      } else {
        remaining = nextRemaining;
      }
    }

    return pages.isEmpty
        ? const [
            NovelPageSlice(
              pageIndex: 0,
              text: '',
              isFirstPageOfSection: true,
            ),
          ]
        : pages;
  }

  static int _findPageBreakOffset({
    required String text,
    required TextStyle style,
    required double maxWidth,
    required double maxHeight,
  }) {
    // Fast check: does the whole remaining text already fit on this page?
    if (_measureHeight(text, style, maxWidth) <= maxHeight) {
      return text.length;
    }

    // Binary search for the largest prefix length that fits within maxHeight.
    var lo = 1;
    var hi = text.length;
    var best = 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final h = _measureHeight(text.substring(0, mid), style, maxWidth);
      if (h <= maxHeight) {
        best = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }

    // Prefer snapping slightly back to a natural newline or sentence end when
    // one exists near the end of the page (avoiding awkward mid-word splits).
    if (best < text.length && best > 24) {
      final lookbackStart = (best - 48).clamp(1, best);
      final newlineIdx = text.lastIndexOf('\n', best);
      if (newlineIdx >= lookbackStart) {
        return newlineIdx + 1;
      }
    }
    return best;
  }

  static double _measureHeight(String text, TextStyle style, double maxWidth) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: maxWidth);
    final height = tp.height;
    tp.dispose();
    return height;
  }

  /// Extracts a concise volume/episode badge (e.g. `第1卷`, `第12話`, `序章`, `番外`)
  /// from an ultra-long Light Novel title so users immediately know which installment it is.
  static String? extractEpisodeBadge(String rawTitle) {
    final title = rawTitle.trim();
    if (title.isEmpty) return null;

    final patterns = [
      RegExp(r'第\s*[0-9零一二三四五六七八九十百千]+(?:\.\d+)?\s*[卷冊册部季]'),
      RegExp(r'第\s*[0-9零一二三四五六七八九十百千]+(?:\.\d+)?\s*[話话章回節节集篇]'),
      RegExp(r'(?:Vol\.?|Volume|Part|Ch\.?|Chapter|Ep\.?)\s*\d+(?:\.\d+)?', caseSensitive: false),
      RegExp(r'(?:序章|終章|终章|尾聲|尾声|後記|后记|番外(?:篇)?|特典|短篇|幕間|幕间|插圖|插图)'),
      RegExp(r'[上中下]\s*[卷冊册篇]'),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(title);
      if (m != null) {
        return m.group(0)!.replaceAll(RegExp(r'\s+'), '');
      }
    }
    return null;
  }
}
