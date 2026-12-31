import '../../models/reader_settings.dart';
import '../text/chinese_converter.dart';

/// Represents a single favorited work that gained one or more new chapters/episodes
/// during a bookshelf update check.
class BookshelfUpdateHit {
  const BookshelfUpdateHit({
    required this.mangaId,
    required this.mangaTitle,
    required this.sourceId,
    required this.contentMode,
    this.latestChapterTitle,
    this.newChapterCount = 1,
  });

  final String mangaId;
  final String mangaTitle;
  final String sourceId;
  final AppContentMode contentMode;
  final String? latestChapterTitle;
  final int newChapterCount;
}

class BookshelfUpdateNotificationPayload {
  const BookshelfUpdateNotificationPayload({
    required this.title,
    required this.body,
    required this.count,
  });

  final String title;
  final String body;
  final int count;
}

/// Formats one or more [BookshelfUpdateHit]s into a concise, human-friendly
/// notification title & body suitable for Android status bar notifications,
/// Windows Toast notifications, Web Notifications, and in-app banners.
class BookshelfUpdateNotificationFormatter {
  BookshelfUpdateNotificationFormatter._();

  static String _display(String raw, bool toTraditional) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return toTraditional ? ChineseConverter.toTraditional(trimmed) : trimmed;
  }

  static BookshelfUpdateNotificationPayload? format(
    List<BookshelfUpdateHit> hits, {
    bool preferTraditionalChinese = true,
  }) {
    if (hits.isEmpty) return null;

    if (hits.length == 1) {
      final hit = hits.first;
      final titleText = _display(hit.mangaTitle, preferTraditionalChinese);
      final chapterText =
          _display(hit.latestChapterTitle ?? '', preferTraditionalChinese);
      final body = chapterText.isNotEmpty
          ? '《$titleText》已更新：$chapterText'
          : '《$titleText》有新章節更新';
      return BookshelfUpdateNotificationPayload(
        title: '書架有 1 部作品更新',
        body: body,
        count: 1,
      );
    }

    final previewItems = hits.take(3).map((hit) {
      final t = _display(hit.mangaTitle, preferTraditionalChinese);
      final c = _display(hit.latestChapterTitle ?? '', preferTraditionalChinese);
      return c.isNotEmpty ? '《$t》（$c）' : '《$t》';
    }).join('、');

    final suffix = hits.length > 3 ? ' 等共 ${hits.length} 部作品' : '';
    return BookshelfUpdateNotificationPayload(
      title: '書架有 ${hits.length} 部作品更新',
      body: '$previewItems$suffix',
      count: hits.length,
    );
  }
}
