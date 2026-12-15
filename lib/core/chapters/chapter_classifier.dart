import '../../models/chapter.dart';

/// Categorizes chapters across all manga and light novel sources into
/// 話 (serialized main chapters), 卷 (collected volumes/tankobon), and
/// 番外 (extras/side stories/specials/illustrations), and normalizes dates.
class ChapterClassifier {
  ChapterClassifier._();

  static final RegExp _extraPattern = RegExp(
    r'番外|外傳|外传|特別篇|特别篇|特別回|特别回|特典|附錄|附录|小劇場|小剧场|'
    r'四格|短篇|前傳|前传|後日談|后日谈|後記|后记|插圖|插图|彩頁|彩页|'
    r'設定集|设定集|休刊|通知|公告|預告|预告|宣傳|宣传|人物介紹|人物介绍|'
    r'\b(?:SP|EX|OVA|OAD|Bonus|Extra|Special|Omake|Side\s*Story)\b',
    caseSensitive: false,
  );

  static final RegExp _volumeGroupPattern = RegExp(
    r'單行本|单行本|tankobon|單卷|单卷|全集|合集|^卷$|^vol',
    caseSensitive: false,
  );

  static final RegExp _volumeTitlePattern = RegExp(
    r'^\s*(?:\[(?:單行本|单行本|卷)\]\s*)?'
    r'(?:第?\s*[0-9零一二三四五六七八九十百千]+(?:\.\d+)?\s*[卷冊册]|'
    r'Vol\.?\s*\d+|'
    r'單行本|单行本|'
    r'全[一1][冊册卷]|'
    r'[上中下]\s*[卷冊册])',
    caseSensitive: false,
  );

  static final RegExp _serialIndicatorPattern = RegExp(
    r'第?\s*\d+(?:\.\d+)?\s*[話话回章節节]|'
    r'\b(?:Ch\.?|Chapter|Ep\.?|Episode|Life\.?)\s*\d+',
    caseSensitive: false,
  );

  /// Classifies a chapter into [ChapterCategory.serial] (話),
  /// [ChapterCategory.volume] (卷), or [ChapterCategory.extra] (番外).
  static ChapterCategory classify({
    required String title,
    String? group,
  }) {
    final cleanGroup = (group ?? '').trim();
    final cleanTitle = title.trim();

    // 1. Explicit extra group or extra keywords in title take top priority.
    if (cleanGroup.isNotEmpty && _extraPattern.hasMatch(cleanGroup)) {
      return ChapterCategory.extra;
    }
    if (_extraPattern.hasMatch(cleanTitle)) {
      return ChapterCategory.extra;
    }

    // 2. Explicit volume group (e.g. MangaCopy `tankobon` / Manhuagui `单行本` / Manhuaren `卷`).
    if (cleanGroup.isNotEmpty && _volumeGroupPattern.hasMatch(cleanGroup)) {
      return ChapterCategory.volume;
    }

    // 3. Title starts with bracketed volume label like `[恶魔高校 1] Life.0`:
    //    if it contains a sub-chapter indicator after the bracket, treat as serial (話).
    final bracketed = RegExp(r'^\[([^\]]+)\]\s*(.+)$').firstMatch(cleanTitle);
    if (bracketed != null) {
      final tag = bracketed.group(1)!.trim();
      final rest = bracketed.group(2)!.trim();
      if (_extraPattern.hasMatch(tag) || _extraPattern.hasMatch(rest)) {
        return ChapterCategory.extra;
      }
      if (_volumeGroupPattern.hasMatch(tag)) {
        return ChapterCategory.volume;
      }
      if (_serialIndicatorPattern.hasMatch(rest)) {
        return ChapterCategory.serial;
      }
    }

    // 4. Volume-only titles like `第01卷`, `第12卷 標題`, `Vol.3`.
    if (_volumeTitlePattern.hasMatch(cleanTitle) &&
        !_serialIndicatorPattern.hasMatch(cleanTitle)) {
      return ChapterCategory.volume;
    }

    return ChapterCategory.serial;
  }

  /// Normalizes common date strings (ISO 8601, `YYYY/MM/DD`, `YYYY-MM-DD HH:mm`,
  /// `2026年12月15日`) into `YYYY-MM-DD`, or returns null if unrecognized.
  static String? normalizeDate(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final ymd = RegExp(
      r'(20\d{2})\s*[-/年.]\s*(\d{1,2})\s*[-/月.]\s*(\d{1,2})',
    ).firstMatch(trimmed);
    if (ymd != null) {
      final y = int.tryParse(ymd.group(1)!);
      final m = int.tryParse(ymd.group(2)!);
      final d = int.tryParse(ymd.group(3)!);
      if (y != null && m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        return '${y.toString().padLeft(4, '0')}-'
            '${m.toString().padLeft(2, '0')}-'
            '${d.toString().padLeft(2, '0')}';
      }
    }

    final parsed = DateTime.tryParse(trimmed);
    if (parsed != null) {
      final local = parsed.toLocal();
      return '${local.year.toString().padLeft(4, '0')}-'
          '${local.month.toString().padLeft(2, '0')}-'
          '${local.day.toString().padLeft(2, '0')}';
    }
    return null;
  }

  /// Formats a normalized `YYYY-MM-DD` date compactly (`MM-DD` for current year,
  /// `YYYY-MM-DD` for earlier years).
  static String? formatShortDate(String? raw, {DateTime? now}) {
    final normalized = normalizeDate(raw);
    if (normalized == null) return null;
    final ref = now ?? DateTime.now();
    if (normalized.startsWith('${ref.year}-')) {
      return normalized.substring(5);
    }
    return normalized;
  }

  /// Returns true if [rawDate] is within the last [days] days relative to [now].
  static bool isWithinDays(String? rawDate, {int days = 7, DateTime? now}) {
    final normalized = normalizeDate(rawDate);
    if (normalized == null) return false;
    final dt = DateTime.tryParse(normalized);
    if (dt == null) return false;
    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);
    final diff = today.difference(DateTime(dt.year, dt.month, dt.day)).inDays;
    return diff >= -1 && diff <= days;
  }

  /// Scans chapters and returns the newest normalized `YYYY-MM-DD` from `publishedAt`.
  static String? extractLatestDate(List<Chapter> chapters) {
    String? latest;
    for (final ch in chapters) {
      final normalized = normalizeDate(ch.publishedAt);
      if (normalized != null && (latest == null || normalized.compareTo(latest) > 0)) {
        latest = normalized;
      }
    }
    return latest;
  }

  /// Picks the newest serialized (`話`) chapter if available, otherwise the last chapter.
  static Chapter? pickLatestPrimaryChapter(List<Chapter> chapters) {
    if (chapters.isEmpty) return null;
    for (var i = chapters.length - 1; i >= 0; i--) {
      if (chapters[i].effectiveCategory == ChapterCategory.serial) {
        return chapters[i];
      }
    }
    return chapters.last;
  }
}
