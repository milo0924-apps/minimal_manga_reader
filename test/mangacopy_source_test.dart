import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/core/crypto/aes_cbc_helper.dart';
import 'package:minimal_manga_reader/sources/mangacopy_source.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

void main() {
  group('MangaCopySource & AesCbcHelper', () {
    test('resolveApiBaseUrl converts www.* to api.* and preserves api hosts', () {
      expect(
        MangaCopySource.resolveApiBaseUrl('https://www.mangacopy.com'),
        'https://api.mangacopy.com',
      );
      expect(
        MangaCopySource.resolveApiBaseUrl('https://www.mangacopy.com/'),
        'https://api.mangacopy.com',
      );
      expect(
        MangaCopySource.resolveApiBaseUrl('https://api.copy4000.com'),
        'https://api.copy4000.com',
      );
    });

    test('imageHeaders include Mobile User-Agent and dynamic Referer', () {
      final source = MangaCopySource(baseUrl: 'https://www.mangacopy.com');
      expect(source.imageHeaders['User-Agent'], contains('Mobile'));
      expect(source.imageHeaders['Referer'], 'https://www.mangacopy.com/');

      source.baseUrl = 'https://www.mirror-copy.example';
      expect(source.imageHeaders['Referer'], 'https://www.mirror-copy.example/');
      expect(source.apiBaseUrl, 'https://api.mirror-copy.example');
    });

    test('reorderChapterImages applies words permutation correctly', () {
      final contents = [
        {'url': 'https://cdn.example/p3.webp'},
        {'url': 'https://cdn.example/p1.webp'},
        {'url': 'https://cdn.example/p2.webp'},
      ];
      final words = [2, 0, 1];

      final ordered = MangaCopySource.reorderChapterImages(
        contents: contents,
        words: words,
      );

      expect(ordered, [
        'https://cdn.example/p1.webp',
        'https://cdn.example/p2.webp',
        'https://cdn.example/p3.webp',
      ]);
    });

    test('AesCbcHelper decrypts real MangaCopy AES-128-CBC payload', () {
      // Complete real ciphertext captured from /comicdetail/woduzishenji/chapters
      // using live server key `0p0zzpvv.nmn.oop` and IV prefix `iNdFEWSRm7JHBb26`.
      const key = '0p0zzpvv.nmn.oop';
      const encryptedSample =
          'iNdFEWSRm7JHBb26'
          '727f713003340080881616593a8f2598f7ae8defbd5f41f7537145e98eaa84da'
          '6e7ac239a2bf3c0c8a4a15ec63882e8728e4267bf208ef17307bcfb7b3e2813f'
          '5e7af18a40c1f9ccf8203441d65f91c676679101de42db4d40b86ff98b25f4a3'
          '9232bb253445bbbdaa08a2aa88854198b724352931d0de2ed8df77066f306912'
          '8e2978c58333176d13021cd87bf04b9eeaa9ee974169a3c1e64765eaae34f131'
          '42b3d17b7c25700a9941334ef993da21c5ebd745a630fce43299440fbf0a88ee'
          '72b4af6cd03315c29c54b1ad69f8ea6123930243cd4290e18a93fede4a322d0f'
          '256fe1bb3b91a31c0e17d7c85169f9e688064b26252e13ea0cf7bc46c03ab0ad';

      final plainText =
          AesCbcHelper.decryptMangaCopyPayload(encryptedSample, key);
      final decoded = jsonDecode(plainText) as Map<String, dynamic>;

      expect((decoded['build'] as Map)['path_word'], 'woduzishenji');
      expect(
        ((decoded['groups'] as Map)['default'] as Map)['name'],
        '默認',
      );
      expect(
        () => AesCbcHelper.decryptMangaCopyPayload('short', key),
        throwsFormatException,
      );
    });

    test('SourceRegistry defaults to manhuaren -> manhuagui -> mangacopy and coexists with mock', () {
      final registry = SourceRegistry();
      expect(registry.activeSourceId, 'manhuaren');
      expect(
        registry.mangaSources.take(3).map((s) => s.id).toList(),
        ['manhuaren', 'manhuagui', 'mangacopy'],
      );
      expect(registry.getById('mangacopy'), isNotNull);
      expect(registry.getById('mock'), isNotNull);

      registry.setActiveSource('mangacopy');
      expect(registry.activeSourceId, 'mangacopy');

      registry.setActiveSource('mock');
      expect(registry.activeSourceId, 'mock');
    });
  });
}
