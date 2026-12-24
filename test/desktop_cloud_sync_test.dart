import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/models/reading_progress.dart';
import 'package:minimal_manga_reader/services/cloud_sync_service.dart';
import 'package:minimal_manga_reader/services/desktop_cloud_sync_service_io.dart';
import 'package:minimal_manga_reader/services/firestore_rest_codec.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';

class _MockFirestoreAdapter implements HttpClientAdapter {
  _MockFirestoreAdapter({required this.handler});

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) =>
      handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  group('FirestoreRestCodec & DesktopCloudSyncService', () {
    test('FirestoreRestCodec round-trips full CloudSyncSnapshot losslessly', () {
      final snapshot = CloudSyncSnapshot(
        entries: [
          ReadingProgress(
            manga: const Manga(
              id: '12345',
              sourceId: 'manhuagui',
              title: '一拳超人',
              url: 'https://www.manhuagui.com/comic/12345/',
              coverUrl: 'https://cf.hamreus.com/cpic/b/12345.jpg',
              author: '村田雄介',
              tags: ['熱血', '搞笑'],
              lastUpdatedAt: '2026-12-20',
            ),
            isFavorite: true,
            lastChapterId: 'ch_256',
            lastChapterTitle: '第256話',
            lastChapterUrl: 'https://www.manhuagui.com/comic/12345/256.html',
            lastPageIndex: 8,
            totalPages: 24,
            knownChapterCount: 256,
            hasNewChapters: true,
            newChapterIds: const ['ch_256'],
            updatedAt: DateTime.utc(2026, 12, 24, 10, 0, 0),
          ),
        ],
        deletedAtByKey: {
          'manhuaren::old1': DateTime.utc(2026, 12, 20, 5, 30, 0),
        },
        settings: const ReaderSettings(
          prefetchAheadCount: 15,
          enableDoubleTapZoom: false,
          doubleTapZoomScale: 2.5,
        ),
        settingsUpdatedAt: DateTime.utc(2026, 12, 24, 9, 0, 0),
        updatedAt: DateTime.utc(2026, 12, 24, 10, 0, 0),
      );

      final fields = FirestoreRestCodec.toFirestoreFields(snapshot.toJson());
      final decoded = FirestoreRestCodec.fromFirestoreFields(fields);
      final restored = CloudSyncSnapshot.fromJson(decoded);

      expect(restored.entries.length, 1);
      final item = restored.entries.first;
      expect(item.manga.id, '12345');
      expect(item.manga.sourceId, 'manhuagui');
      expect(item.manga.title, '一拳超人');
      expect(item.manga.tags, ['熱血', '搞笑']);
      expect(item.lastPageIndex, 8);
      expect(item.totalPages, 24);
      expect(item.hasNewChapters, isTrue);
      expect(item.newChapterIds, ['ch_256']);
      expect(restored.deletedAtByKey.containsKey('manhuaren::old1'), isTrue);
      expect(restored.settings, isNotNull);
    });

    test(
        'DesktopCloudSyncService completes loopback OAuth callback, rejects wrong state, and persists session',
        () async {
      final storage = MemoryLocalStorageService();
      late String openedAuthUrl;

      final service = DesktopCloudSyncService(
        storage: storage,
        openExternalUrl: (url) async {
          openedAuthUrl = url;
          final uri = Uri.parse(url);
          final port = int.parse(uri.queryParameters['port']!);
          final state = uri.queryParameters['state']!;

          // Simulate browser posting back asynchronously.
          unawaited(Future<void>(() async {
            final client = HttpClient();
            try {
              // 1. Wrong state must be rejected (400).
              final badReq = await client.postUrl(
                Uri.parse('http://127.0.0.1:$port/callback'),
              );
              badReq.headers.contentType = ContentType(
                'application',
                'x-www-form-urlencoded',
                charset: 'utf-8',
              );
              badReq.write('state=WRONG&idToken=abc&refreshToken=ref&uid=u1');
              final badResp = await badReq.close();
              expect(badResp.statusCode, HttpStatus.badRequest);
              await badResp.drain<void>();

              // 2. Valid state + Firebase tokens succeeds (200).
              final req = await client.postUrl(
                Uri.parse('http://127.0.0.1:$port/callback'),
              );
              req.headers.contentType = ContentType(
                'application',
                'x-www-form-urlencoded',
                charset: 'utf-8',
              );
              req.write(
                'state=${Uri.encodeQueryComponent(state)}'
                '&idToken=id_tok_initial'
                '&refreshToken=ref_tok_123'
                '&uid=uid_win_001'
                '&email=${Uri.encodeQueryComponent('reader@example.com')}'
                '&displayName=${Uri.encodeQueryComponent('Windows Reader')}',
              );
              final resp = await req.close();
              expect(resp.statusCode, HttpStatus.ok);
              await resp.drain<void>();
            } finally {
              client.close(force: true);
            }
          }));
          return true;
        },
      );

      expect(service.isAvailable, isTrue);
      expect(service.currentUser, isNull);

      final user = await service.signInWithGoogle();
      expect(openedAuthUrl, contains('/desktop-auth.html?port='));
      expect(user, isNotNull);
      expect(user!.uid, 'uid_win_001');
      expect(user.email, 'reader@example.com');
      expect(user.displayName, 'Windows Reader');

      // Verify a fresh service instance restores the saved session automatically.
      final restarted = DesktopCloudSyncService(storage: storage);
      expect(restarted.currentUser?.uid, 'uid_win_001');
      expect(restarted.currentUser?.email, 'reader@example.com');

      // Sign out clears persisted session cleanly.
      await restarted.signOut();
      expect(restarted.currentUser, isNull);
      final afterSignOut = DesktopCloudSyncService(storage: storage);
      expect(afterSignOut.currentUser, isNull);
    });

    test(
        'DesktopCloudSyncService refreshes ID token and uploads/fetches Firestore snapshot over REST',
        () async {
      final storage = MemoryLocalStorageService();
      await storage.writeDeviceLocalValue(
        'desktop_cloud_auth_v1',
        jsonEncode({
          'uid': 'uid_sync_99',
          'email': 'sync@example.com',
          'displayName': 'Sync Tester',
          'photoUrl': '',
          'refreshToken': 'saved_refresh_tok',
        }),
      );

      Map<String, dynamic>? storedFirestoreDoc;
      var refreshCalls = 0;

      final dio = Dio();
      dio.httpClientAdapter = _MockFirestoreAdapter(
        handler: (options) async {
          final url = options.uri.toString();
          if (url.contains('securetoken.googleapis.com/v1/token')) {
            refreshCalls++;
            return ResponseBody.fromString(
              jsonEncode({
                'id_token': 'fresh_id_tok_$refreshCalls',
                'refresh_token': 'rotated_refresh_tok',
                'expires_in': '3600',
              }),
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          }

          if (url.contains('firestore.googleapis.com/v1/projects/')) {
            expect(
              options.headers['Authorization'],
              'Bearer fresh_id_tok_$refreshCalls',
            );
            if (options.method == 'PATCH') {
              storedFirestoreDoc =
                  jsonDecode(options.data as String) as Map<String, dynamic>;
              return ResponseBody.fromString(
                jsonEncode(storedFirestoreDoc),
                200,
                headers: {
                  Headers.contentTypeHeader: ['application/json'],
                },
              );
            }
            if (options.method == 'GET') {
              if (storedFirestoreDoc == null) {
                return ResponseBody.fromString('{}', 404);
              }
              return ResponseBody.fromString(
                jsonEncode(storedFirestoreDoc),
                200,
                headers: {
                  Headers.contentTypeHeader: ['application/json'],
                },
              );
            }
          }

          return ResponseBody.fromString('Not Found', 404);
        },
      );

      final service = DesktopCloudSyncService(storage: storage, dio: dio);
      expect(service.currentUser?.uid, 'uid_sync_99');

      // Initial fetch returns null on 404.
      expect(await service.fetchSnapshot('uid_sync_99'), isNull);
      expect(refreshCalls, 1);

      // Upload snapshot then fetch it back.
      final snap = CloudSyncSnapshot(
        entries: [
          ReadingProgress(
            manga: const Manga(
              id: 'm_99',
              sourceId: 'manhuagui',
              title: '測試同步漫畫',
              url: 'https://www.manhuagui.com/comic/99/',
              coverUrl: '',
            ),
            isFavorite: true,
            lastPageIndex: 5,
            totalPages: 18,
            updatedAt: DateTime.utc(2026, 12, 24, 12, 0, 0),
          ),
        ],
        deletedAtByKey: const {},
        updatedAt: DateTime.utc(2026, 12, 24, 12, 0, 0),
      );
      await service.uploadSnapshot('uid_sync_99', snap);

      final fetched = await service.fetchSnapshot('uid_sync_99');
      expect(fetched, isNotNull);
      expect(fetched!.entries.length, 1);
      expect(fetched.entries.first.manga.title, '測試同步漫畫');
      expect(fetched.entries.first.lastPageIndex, 5);
    });
  });
}
