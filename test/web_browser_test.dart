import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/web/web_image_extractor.dart';
import 'package:minimal_manga_reader/providers/web_bookmark_provider.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';

void main() {
  group('WebImageExtractor', () {
    final samplePayload = {
      'title': '海賊王 第 1 話 - 包子漫畫',
      'url': 'https://www.baozimh.com/comic/chapter/op/0_1.html',
      'userAgent': 'Mozilla/5.0 (Linux; Android 14) Chrome/128.0.0.0 Mobile',
      'cookie': 'session=abc123; theme=dark',
      'images': [
        // Should be filtered: tiny UI icon
        {
          'url': 'https://www.baozimh.com/static/icon_home.png',
          'width': 32,
          'height': 32,
        },
        // Should be filtered: ad banner URL
        {
          'url': 'https://cdn.example/ads/banner_top.jpg',
          'width': 728,
          'height': 200,
        },
        // Should be filtered: SVG logo
        {
          'url': 'https://www.baozimh.com/images/brand.svg',
          'width': 400,
          'height': 200,
        },
        // Valid rendered manga page 1
        {
          'url': 'https://s1.baozicdn.com/scomic/op/0_1/1.jpg',
          'width': 800,
          'height': 1200,
        },
        // Duplicate of page 1 -> should be deduplicated
        {
          'url': 'https://s1.baozicdn.com/scomic/op/0_1/1.jpg',
          'width': 800,
          'height': 1200,
        },
        // Valid unloaded lazy data-src page 2 (0x0 dimensions)
        {
          'url': 'https://s1.baozicdn.com/scomic/op/0_1/2.jpg',
          'width': 0,
          'height': 0,
        },
      ],
    };

    test('parses direct JSON string, filters ads/icons, deduplicates, and attaches headers', () {
      final result = WebImageExtractor.parseExtractionResult(
        jsonEncode(samplePayload),
      );

      expect(result.title, '海賊王 第 1 話 - 包子漫畫');
      expect(result.pages.length, 2);
      expect(result.pages[0].imageUrl, 'https://s1.baozicdn.com/scomic/op/0_1/1.jpg');
      expect(result.pages[1].imageUrl, 'https://s1.baozicdn.com/scomic/op/0_1/2.jpg');

      final headers = result.pages.first.headers;
      expect(headers['User-Agent'], contains('Android 14'));
      expect(headers['Referer'], 'https://www.baozimh.com/comic/chapter/op/0_1.html');
      expect(headers['Cookie'], 'session=abc123; theme=dark');
    });

    test('handles Android WebView double-encoded JSON string transparently', () {
      final doubleEncoded = jsonEncode(jsonEncode(samplePayload));
      final result = WebImageExtractor.parseExtractionResult(doubleEncoded);

      expect(result.pages.length, 2);
      expect(result.pages.first.imageUrl, 'https://s1.baozicdn.com/scomic/op/0_1/1.jpg');
    });
  });

  group('WebBookmarkProvider', () {
    test('provides default Baozimh shortcut and toggles/persists custom bookmarks', () async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final provider = WebBookmarkProvider(storage: storage);

      expect(provider.bookmarks.length, 3);
      expect(provider.isBookmarked('https://www.baozimh.com'), isTrue);
      expect(provider.isBookmarked('https://www.bilinovel.com'), isTrue);
      expect(provider.isBookmarked('https://www.esjzone.cc'), isTrue);

      final added = await provider.toggleBookmark(
        title: '自訂漫畫站',
        url: 'https://comic.example.org/book/42/',
      );
      expect(added, isTrue);
      expect(provider.isBookmarked('https://comic.example.org/book/42'), isTrue);
      expect(storage.loadWebBookmarks().length, 4);

      // Toggling same URL again removes it
      final removed = await provider.toggleBookmark(
        title: '自訂漫畫站',
        url: 'https://comic.example.org/book/42',
      );
      expect(removed, isFalse);
      expect(provider.isBookmarked('https://comic.example.org/book/42'), isFalse);
    });
  });
}
