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
  /// `2026年12月15日`, year-less `12月03号`/`12月03日`, and Chinese relative dates
  /// like `13分钟前更新`/`今天 15:11`/`昨天`/`前天`/`2天前`) into `YYYY-MM-DD`,
  /// or returns null if unrecognized.
  static String? normalizeDate(String? raw, {DateTime? now}) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    String fmt(DateTime dt) =>
        '${dt.year.toString().padLeft(4, '0')}-'
        '${dt.month.toString().padLeft(2, '0')}-'
        '${dt.day.toString().padLeft(2, '0')}';

    final ref = now ?? DateTime.now();
    final today = DateTime(ref.year, ref.month, ref.day);

    // 1. Explicit YYYY-MM-DD / YYYY年MM月DD日 / YYYY/MM/DD / YYYY.MM.DD
    final ymd = RegExp(
      r'(20\d{2})\s*[-/年.]\s*(\d{1,2})\s*[-/月.]\s*(\d{1,2})',
    ).firstMatch(trimmed);
    if (ymd != null) {
      final y = int.tryParse(ymd.group(1)!);
      final m = int.tryParse(ymd.group(2)!);
      final d = int.tryParse(ymd.group(3)!);
      if (y != null &&
          m != null &&
          d != null &&
          m >= 1 &&
          m <= 12 &&
          d >= 1 &&
          d <= 31) {
        return '${y.toString().padLeft(4, '0')}-'
            '${m.toString().padLeft(2, '0')}-'
            '${d.toString().padLeft(2, '0')}';
      }
    }

    // 2. Chinese relative dates (common on Manhuaren, e.g. `13分钟前更新`, `今天 15:11`, `昨天`, `2天前`).
    if (RegExp(r'刚刚|剛剛|今天|今日|\d+\s*(?:秒|分钟|分鐘|小时|小時)前')
        .hasMatch(trimmed)) {
      return fmt(today);
    }
    if (trimmed.contains('昨天') || trimmed.contains('昨日')) {
      return fmt(today.subtract(const Duration(days: 1)));
    }
    if (trimmed.contains('前天')) {
      return fmt(today.subtract(const Duration(days: 2)));
    }
    final daysAgo = RegExp(r'(\d+)\s*天前').firstMatch(trimmed);
    if (daysAgo != null) {
      final n = int.tryParse(daysAgo.group(1)!) ?? 0;
      return fmt(today.subtract(Duration(days: n)));
    }
    final weeksAgo = RegExp(r'(\d+)\s*(?:周|週|星期)前').firstMatch(trimmed);
    if (weeksAgo != null) {
      final n = int.tryParse(weeksAgo.group(1)!) ?? 0;
      return fmt(today.subtract(Duration(days: n * 7)));
    }

    // 3. Year-less Month/Day (e.g. Manhuaren `12月03号`, `12月04日`, or `12-03`).
    final md = RegExp(r'(\d{1,2})\s*月\s*(\d{1,2})\s*[日号號]').firstMatch(trimmed) ??
        RegExp(r'^(\d{1,2})[-/](\d{1,2})$').firstMatch(trimmed);
    if (md != null) {
      final m = int.tryParse(md.group(1)!);
      final d = int.tryParse(md.group(2)!);
      if (m != null && d != null && m >= 1 && m <= 12 && d >= 1 && d <= 31) {
        var year = today.year;
        final candidate = DateTime(year, m, d);
        // If month/day is more than 2 days ahead of today (e.g. Jan seeing Dec 28), use previous year.
        if (candidate.difference(today).inDays > 2) {
          year -= 1;
        }
        return '${year.toString().padLeft(4, '0')}-'
            '${m.toString().padLeft(2, '0')}-'
            '${d.toString().padLeft(2, '0')}';
      }
    }

    // 4. Generic ISO-8601 fallback.
    final parsed = DateTime.tryParse(trimmed);
    if (parsed != null) {
      return fmt(parsed.toLocal());
    }
    return null;
  }

  /// Returns the newest normalized `YYYY-MM-DD` date among [candidates], or null if none valid.
  static String? maxDate(Iterable<String?> candidates, {DateTime? now}) {
    String? best;
    for (final raw in candidates) {
      final normalized = normalizeDate(raw, now: now);
      if (normalized != null &&
          (best == null || normalized.compareTo(best) > 0)) {
        best = normalized;
      }
    }
    return best;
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
