import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/mangadex_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

void main() {
  group('MangaDexSource parsing & chapter selection', () {
    test('pickLocalizedTitle prefers zh-hk > zh across title and altTitles', () {
      expect(
        MangaDexSource.pickLocalizedTitle({
          'title': {'ja-ro': 'One Punch-Man'},
          'altTitles': [
            {'zh': '一击男'},
            {'zh-hk': '一拳超人'},
          ],
        }),
        '一拳超人',
      );

      expect(
        MangaDexSource.pickLocalizedTitle({
          'title': {'en': 'Test Manga'},
          'altTitles': [
            {'zh': '测试漫画'},
          ],
        }),
        '测试漫画',
      );

      expect(
        MangaDexSource.pickLocalizedTitle({
          'title': {'en': 'Fallback English'},
          'altTitles': const [],
        }),
        'Fallback English',
      );
    });

    test('selectAndSortChapters deduplicates preferring zh-hk over zh and sorts numerically', () {
      final rawFeed = [
        {
          'id': 'ch-10-zh',
          'attributes': {
            'chapter': '10',
            'translatedLanguage': 'zh',
            'pages': 20,
            'title': '簡體版',
            'publishAt': '2026-01-10T00:00:00+00:00',
          },
        },
        {
          'id': 'ch-2-zh',
          'attributes': {
            'chapter': '2',
            'translatedLanguage': 'zh',
            'pages': 18,
            'title': '',
            'publishAt': '2026-01-02T00:00:00+00:00',
          },
        },
        {
          'id': 'ch-10-zhhk',
          'attributes': {
            'chapter': '10',
            'translatedLanguage': 'zh-hk',
            'pages': 20,
            'title': '繁體版',
            'publishAt': '2026-01-11T00:00:00+00:00',
          },
        },
        {
          'id': 'ch-external-skip',
          'attributes': {
            'chapter': '11',
            'translatedLanguage': 'zh-hk',
            'pages': 0,
            'externalUrl': 'https://mangaplus.shueisha.co.jp/viewer/123',
          },
        },
      ];

      final chapters = MangaDexSource.selectAndSortChapters(
        rawFeedItems: rawFeed,
        baseUrl: 'https://api.mangadex.org',
      );

      expect(chapters.length, 2);
      // Numeric sort: ch 2 comes before ch 10
      expect(chapters[0].id, 'ch-2-zh');
      expect(chapters[0].title, contains('[簡]'));
      // Dedup preference: zh-hk wins over zh for ch 10
      expect(chapters[1].id, 'ch-10-zhhk');
      expect(chapters[1].title, contains('繁體版'));
      expect(chapters[1].title, contains('[繁]'));
      expect(chapters[1].publishedAt, '2026-01-11');
    });

    test('buildCoverUrl and ID extractors parse valid URLs', () {
      const uuid = 'd8a959f7-648e-4c8d-8f23-f1f3f8e129f3';
      expect(
        MangaDexSource.extractMangaId('https://api.mangadex.org/manga/$uuid'),
        uuid,
      );
      expect(
        MangaDexSource.extractChapterId('https://api.mangadex.org/chapter/$uuid'),
        uuid,
      );
      expect(
        MangaDexSource.buildCoverUrl(uuid, 'cover.jpg'),
        'https://uploads.mangadex.org/covers/$uuid/cover.jpg.512.jpg',
      );
    });
  });

  group('Multi-source independent Base URLs & routing', () {
    test('SettingsProvider keeps independent Base URLs per sourceId without overwriting', () async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry();
      final settings = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      // Update mangacopy custom mirror URL
      await settings.setActiveSource('mangacopy');
      await settings.updateSourceBaseUrl('https://www.copy-mirror.example');
      expect(registry.getById('mangacopy')!.baseUrl, 'https://www.copy-mirror.example');

      // Switch to mangadex -> its default Base URL remains untouched!
      await settings.setActiveSource('mangadex');
      expect(settings.settings.sourceBaseUrl, 'https://api.mangadex.org');
      expect(registry.getById('mangadex')!.baseUrl, 'https://api.mangadex.org');

      // Update mangadex Base URL -> mangacopy Base URL remains untouched!
      await settings.updateSourceBaseUrl('https://proxy.mangadex.example');
      expect(registry.getById('mangadex')!.baseUrl, 'https://proxy.mangadex.example');
      expect(registry.getById('mangacopy')!.baseUrl, 'https://www.copy-mirror.example');

      // Resetting mangadex restores only mangadex default
      await settings.resetActiveSourceBaseUrl();
      expect(registry.getById('mangadex')!.baseUrl, 'https://api.mangadex.org');
      expect(registry.getById('mangacopy')!.baseUrl, 'https://www.copy-mirror.example');

      // Verify persistence round-trip via JSON
      final restored = ReaderSettings.fromJson(settings.settings.toJson());
      expect(restored.baseUrlFor('mangacopy'), 'https://www.copy-mirror.example');
      expect(restored.baseUrlFor('mangadex'), 'https://api.mangadex.org');
    });
  });
}
