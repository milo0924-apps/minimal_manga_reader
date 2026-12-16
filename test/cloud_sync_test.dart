import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:minimal_manga_reader/app.dart';
import 'package:minimal_manga_reader/models/manga.dart';
import 'package:minimal_manga_reader/models/reader_settings.dart';
import 'package:minimal_manga_reader/models/reading_progress.dart';
import 'package:minimal_manga_reader/providers/bookshelf_provider.dart';
import 'package:minimal_manga_reader/providers/settings_provider.dart';
import 'package:minimal_manga_reader/providers/sync_provider.dart';
import 'package:minimal_manga_reader/services/cloud_sync_service.dart';
import 'package:minimal_manga_reader/services/local_storage_service.dart';
import 'package:minimal_manga_reader/sources/source_registry.dart';

class _FakeCloudSyncService implements CloudSyncService {
  _FakeCloudSyncService({this.storedSnapshot});

  CloudSyncSnapshot? storedSnapshot;
  CloudSyncUser? signedInUser;
  final _authController = StreamController<CloudSyncUser?>.broadcast();
  int uploadCount = 0;

  @override
  bool get isAvailable => true;

  @override
  CloudSyncUser? get currentUser => signedInUser;

  @override
  Stream<CloudSyncUser?> get authStateChanges => _authController.stream;

  @override
  Future<CloudSyncUser?> signInWithGoogle() async {
    signedInUser = const CloudSyncUser(
      uid: 'uid-milo',
      email: 'milo@example.com',
      displayName: 'Milo',
    );
    _authController.add(signedInUser);
    return signedInUser;
  }

  @override
  Future<void> signOut() async {
    signedInUser = null;
    _authController.add(null);
  }

  @override
  Future<CloudSyncSnapshot?> fetchSnapshot(String uid) async => storedSnapshot;

  @override
  Future<void> uploadSnapshot(String uid, CloudSyncSnapshot snapshot) async {
    uploadCount++;
    storedSnapshot = snapshot;
  }

  void dispose() {
    _authController.close();
  }
}

Manga _sampleManga(String id, {String sourceId = 'mangacopy', String? date}) {
  return Manga(
    id: id,
    sourceId: sourceId,
    title: 'Manga $id',
    coverUrl: 'https://example.com/$id.jpg',
    url: 'https://example.com/comic/$id',
    lastUpdatedAt: date,
  );
}

void main() {
  group('CloudSyncService.mergeSnapshots', () {
    test('merges unique items and keeps newer reading progress across devices', () {
      final t1 = DateTime(2026, 12, 15, 10, 0);
      final t2 = DateTime(2026, 12, 15, 12, 0);
      final t3 = DateTime(2026, 12, 15, 14, 0);

      final sharedManga = _sampleManga('shared', date: '2026-12-10');
      final localOnly = _sampleManga('fold6-only');
      final remoteOnly = _sampleManga('ipad-only');

      final local = CloudSyncSnapshot(
        entries: [
          ReadingProgress(
            manga: sharedManga,
            isFavorite: true,
            lastChapterId: 'ch-10',
            lastChapterTitle: '第10話',
            lastPageIndex: 5,
            totalPages: 20,
            latestChapterDate: '2026-12-12',
            lastReadAt: t1,
            updatedAt: t3, // metadata refreshed later on Z Fold 6
          ),
          ReadingProgress(
            manga: localOnly,
            isFavorite: true,
            updatedAt: t2,
          ),
        ],
        deletedAtByKey: const {},
        settings: const ReaderSettings(
          githubToken: 'local-secret-token',
          chapterGridColumns: 2,
          themePreference: AppThemePreference.dark,
          readingMode: ReadingMode.webtoon,
          webtoonAspectMode: WebtoonAspectMode.ratio9x16,
          bookshelfSortOrder: BookshelfSortOrder.addedAt,
        ),
        settingsUpdatedAt: t1,
        updatedAt: t3,
      );

      final remote = CloudSyncSnapshot(
        entries: [
          ReadingProgress(
            manga: sharedManga,
            isFavorite: true,
            lastChapterId: 'ch-15',
            lastChapterTitle: '第15話',
            lastPageIndex: 12,
            totalPages: 24,
            latestChapterDate: '2026-12-14',
            lastReadAt: t2, // iPad read further ahead!
            updatedAt: t2,
          ),
          ReadingProgress(
            manga: remoteOnly,
            isFavorite: true,
            updatedAt: t2,
          ),
        ],
        deletedAtByKey: const {},
        settings: const ReaderSettings(
          githubToken: '',
          chapterGridColumns: 4,
          themePreference: AppThemePreference.light,
          readingMode: ReadingMode.manga,
          webtoonAspectMode: WebtoonAspectMode.fullWidth,
          bookshelfSortOrder: BookshelfSortOrder.latestUpdate,
        ),
        settingsUpdatedAt: t2,
        updatedAt: t2,
      );

      final merged = CloudSyncService.mergeSnapshots(
        local: local,
        remote: remote,
      );

      expect(merged.entries.length, 3);
      final shared = merged.entries.firstWhere((e) => e.manga.id == 'shared');
      expect(shared.lastChapterId, 'ch-15');
      expect(shared.lastPageIndex, 12);
      expect(shared.latestChapterDate, '2026-12-14');

      // Account-level sort/source preferences sync, while per-device reading
      // experience, display settings, theme, and githubToken stay local!
      expect(merged.settings?.bookshelfSortOrder, BookshelfSortOrder.latestUpdate);
      expect(merged.settings?.chapterGridColumns, 2);
      expect(merged.settings?.themePreference, AppThemePreference.dark);
      expect(merged.settings?.readingMode, ReadingMode.webtoon);
      expect(merged.settings?.webtoonAspectMode, WebtoonAspectMode.ratio9x16);
      expect(merged.settings?.githubToken, 'local-secret-token');
    });

    test('respects deletion tombstones and allows re-adding after deletion', () {
      final now = DateTime.now();
      final tOld = now.subtract(const Duration(hours: 3));
      final tDeleted = now.subtract(const Duration(hours: 2));
      final tReAdded = now.subtract(const Duration(hours: 1));

      final deletedManga = _sampleManga('removed');
      final reAddedManga = _sampleManga('readded');
      final deletedKey = HiveLocalStorageService.storageKey(
        deletedManga.sourceId,
        deletedManga.id,
      );
      final reAddedKey = HiveLocalStorageService.storageKey(
        reAddedManga.sourceId,
        reAddedManga.id,
      );

      final local = CloudSyncSnapshot(
        entries: [
          ReadingProgress(
            manga: reAddedManga,
            isFavorite: true,
            updatedAt: tReAdded,
          ),
        ],
        deletedAtByKey: {deletedKey: tDeleted},
        updatedAt: tReAdded,
      );

      final remote = CloudSyncSnapshot(
        entries: [
          ReadingProgress(
            manga: deletedManga,
            isFavorite: true,
            updatedAt: tOld,
          ),
        ],
        deletedAtByKey: {reAddedKey: tDeleted},
        updatedAt: tDeleted,
      );

      final merged = CloudSyncService.mergeSnapshots(
        local: local,
        remote: remote,
      );

      expect(merged.entries.map((e) => e.manga.id), ['readded']);
      expect(merged.deletedAtByKey.containsKey(deletedKey), isTrue);
      expect(merged.deletedAtByKey.containsKey(reAddedKey), isFalse);
    });
  });

  group('SyncProvider end-to-end', () {
    test('signInWithGoogle pulls remote items, merges local favorites, and uploads',
        () async {
      final storage = MemoryLocalStorageService();
      await storage.init();
      final registry = SourceRegistry(initialSourceId: 'mock');
      final settingsProvider = SettingsProvider(
        storage: storage,
        sourceRegistry: registry,
      );
      final bookshelfProvider = BookshelfProvider(
        storage: storage,
        sourceRegistry: registry,
      );

      // Local Z Fold 6 has 1 favorite
      await bookshelfProvider.toggleFavorite(_sampleManga('local-1'));

      // Remote cloud already has 1 favorite from iPad
      final fakeService = _FakeCloudSyncService(
        storedSnapshot: CloudSyncSnapshot(
          entries: [
            ReadingProgress(
              manga: _sampleManga('ipad-1'),
              isFavorite: true,
              updatedAt: DateTime.now().subtract(const Duration(minutes: 5)),
            ),
          ],
          deletedAtByKey: const {},
          updatedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
      );

      final syncProvider = SyncProvider(
        syncService: fakeService,
        storage: storage,
        bookshelfProvider: bookshelfProvider,
        settingsProvider: settingsProvider,
      );

      final ok = await syncProvider.signInWithGoogle();
      expect(ok, isTrue);
      expect(syncProvider.isSignedIn, isTrue);
      expect(fakeService.uploadCount, greaterThanOrEqualTo(1));
      expect(
        bookshelfProvider.favorites.map((e) => e.manga.id).toSet(),
        {'local-1', 'ipad-1'},
      );
      expect(
        fakeService.storedSnapshot?.entries.map((e) => e.manga.id).toSet(),
        {'local-1', 'ipad-1'},
      );

      // Removing a favorite locally & syncing deletes it from cloud too.
      await bookshelfProvider.toggleFavorite(_sampleManga('ipad-1'));
      await syncProvider.syncNow();
      expect(
        fakeService.storedSnapshot?.entries.map((e) => e.manga.id).toSet(),
        {'local-1'},
      );

      syncProvider.dispose();
      fakeService.dispose();
    });
  });

  testWidgets('SettingsScreen displays Google Cloud Sync sign-in and signed-in UI',
      (WidgetTester tester) async {
    final storage = MemoryLocalStorageService();
    await storage.init();
    await storage.saveSettings(const ReaderSettings(activeSourceId: 'mock'));
    final registry = SourceRegistry(initialSourceId: 'mock');
    final fakeService = _FakeCloudSyncService();

    await tester.pumpWidget(
      MangaReaderApp(
        storage: storage,
        sourceRegistry: registry,
        cloudSyncService: fakeService,
        seedDemoOnLaunch: false,
        checkUpdatesOnLaunch: false,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('設定'));
    await tester.pumpAndSettle();

    expect(find.text('跨裝置雲端同步（Google 帳號）'), findsOneWidget);
    expect(find.text('使用 Google 帳號登入並同步'), findsOneWidget);

    // Tap Sign In and confirm signed-in state renders cleanly.
    await tester.tap(find.text('使用 Google 帳號登入並同步'));
    await tester.pumpAndSettle();

    expect(find.text('Milo'), findsOneWidget);
    expect(find.text('milo@example.com'), findsOneWidget);
    expect(find.text('立即同步'), findsOneWidget);
    expect(find.text('登出帳號'), findsOneWidget);

    fakeService.dispose();
  });
}
