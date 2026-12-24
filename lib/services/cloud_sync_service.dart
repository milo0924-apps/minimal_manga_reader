import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../core/chapters/chapter_classifier.dart';
import '../models/reader_settings.dart';
import '../models/reading_progress.dart';
import 'local_storage_service.dart';

/// Authenticated cloud user profile.
class CloudSyncUser {
  const CloudSyncUser({
    required this.uid,
    required this.email,
    this.displayName,
    this.photoUrl,
  });

  final String uid;
  final String email;
  final String? displayName;
  final String? photoUrl;
}

/// Portable snapshot persisted to Cloud Firestore at `users/{uid}/sync/snapshot`.
class CloudSyncSnapshot {
  const CloudSyncSnapshot({
    required this.entries,
    required this.deletedAtByKey,
    this.settings,
    this.settingsUpdatedAt,
    required this.updatedAt,
  });

  final List<ReadingProgress> entries;
  final Map<String, DateTime> deletedAtByKey;
  final ReaderSettings? settings;
  final DateTime? settingsUpdatedAt;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() {
    final entryMap = <String, dynamic>{};
    for (final e in entries) {
      final key = HiveLocalStorageService.storageKey(
        e.manga.sourceId,
        e.manga.id,
      );
      entryMap[key] = e.toJson();
    }
    return {
      'schemaVersion': 1,
      'updatedAt': updatedAt.toUtc().toIso8601String(),
      'device': kIsWeb
          ? 'web'
          : (defaultTargetPlatform == TargetPlatform.windows
              ? 'windows'
              : 'android'),
      'entries': entryMap,
      'deletedAtByKey': deletedAtByKey.map(
        (k, v) => MapEntry(k, v.toUtc().toIso8601String()),
      ),
      if (settings != null) 'settings': settings!.toCloudSyncJson(),
      if (settingsUpdatedAt != null)
        'settingsUpdatedAt': settingsUpdatedAt!.toUtc().toIso8601String(),
    };
  }

  factory CloudSyncSnapshot.fromJson(Map<String, dynamic> json) {
    final entries = <ReadingProgress>[];
    final rawEntries = json['entries'];
    if (rawEntries is Map) {
      for (final val in rawEntries.values) {
        if (val is Map) {
          try {
            entries.add(
              ReadingProgress.fromJson(Map<String, dynamic>.from(val)),
            );
          } catch (_) {}
        }
      }
    } else if (rawEntries is List) {
      for (final val in rawEntries) {
        if (val is Map) {
          try {
            entries.add(
              ReadingProgress.fromJson(Map<String, dynamic>.from(val)),
            );
          } catch (_) {}
        }
      }
    }

    final deleted = <String, DateTime>{};
    final rawDeleted = json['deletedAtByKey'];
    if (rawDeleted is Map) {
      for (final item in rawDeleted.entries) {
        final dt = DateTime.tryParse('${item.value ?? ''}');
        if (dt != null) deleted[item.key.toString()] = dt.toLocal();
      }
    }

    ReaderSettings? parsedSettings;
    if (json['settings'] is Map) {
      try {
        parsedSettings = ReaderSettings.fromJson(
          Map<String, dynamic>.from(json['settings'] as Map),
        );
      } catch (_) {}
    }

    final settingsUpdatedAt = json['settingsUpdatedAt'] is String
        ? DateTime.tryParse(json['settingsUpdatedAt'] as String)?.toLocal()
        : null;
    final updatedAt = DateTime.tryParse('${json['updatedAt'] ?? ''}')?.toLocal() ??
        DateTime.now();

    return CloudSyncSnapshot(
      entries: entries,
      deletedAtByKey: deleted,
      settings: parsedSettings,
      settingsUpdatedAt: settingsUpdatedAt,
      updatedAt: updatedAt,
    );
  }
}

/// Abstract cloud sync service so production uses Firebase Auth + Firestore
/// while offline tests use [NoOpCloudSyncService] or in-memory fakes.
abstract class CloudSyncService {
  bool get isAvailable;
  CloudSyncUser? get currentUser;
  Stream<CloudSyncUser?> get authStateChanges;

  Future<CloudSyncUser?> signInWithGoogle();
  Future<void> signOut();
  Future<CloudSyncSnapshot?> fetchSnapshot(String uid);
  Future<void> uploadSnapshot(String uid, CloudSyncSnapshot snapshot);

  /// Pure deterministic bidirectional merge of [local] and [remote] snapshots.
  ///
  /// Rules:
  /// - Entries deleted more recently than the other device's `updatedAt` stay deleted.
  /// - Entries existing on both devices merge:
  ///   - `isFavorite` / chapter counts / NEW badges follow the newer `updatedAt`.
  ///   - Reading position (`lastChapterId`/`lastPageIndex`) follows the newer `lastReadAt`
  ///     (unless explicitly cleared on the newer record).
  ///   - `latestChapterDate` takes `ChapterClassifier.maxDate(...)`.
  /// - Sensitive local `githubToken` is ALWAYS preserved and never overwritten by cloud.
  static CloudSyncSnapshot mergeSnapshots({
    required CloudSyncSnapshot local,
    required CloudSyncSnapshot? remote,
  }) {
    if (remote == null) {
      return CloudSyncSnapshot(
        entries: local.entries,
        deletedAtByKey: local.deletedAtByKey,
        settings: local.settings,
        settingsUpdatedAt: local.settings != null
            ? (local.settingsUpdatedAt ?? local.updatedAt)
            : null,
        updatedAt: local.updatedAt,
      );
    }

    final now = DateTime.now();
    final cutoff = now.subtract(const Duration(days: 30));

    // Merge deletion tombstones (keep newest deletion timestamp, prune >30d old).
    final mergedDeleted = <String, DateTime>{};
    for (final map in [local.deletedAtByKey, remote.deletedAtByKey]) {
      for (final e in map.entries) {
        if (e.value.isBefore(cutoff)) continue;
        final existing = mergedDeleted[e.key];
        if (existing == null || e.value.isAfter(existing)) {
          mergedDeleted[e.key] = e.value;
        }
      }
    }

    final localByKey = <String, ReadingProgress>{
      for (final e in local.entries)
        HiveLocalStorageService.storageKey(e.manga.sourceId, e.manga.id): e,
    };
    final remoteByKey = <String, ReadingProgress>{
      for (final e in remote.entries)
        HiveLocalStorageService.storageKey(e.manga.sourceId, e.manga.id): e,
    };

    final allKeys = <String>{...localByKey.keys, ...remoteByKey.keys};
    final mergedEntries = <ReadingProgress>[];

    for (final key in allKeys) {
      final l = localByKey[key];
      final r = remoteByKey[key];
      final deletedAt = mergedDeleted[key];

      ReadingProgress? candidate;
      if (l != null && r == null) {
        candidate = l;
      } else if (r != null && l == null) {
        candidate = r;
      } else if (l != null && r != null) {
        candidate = _mergeEntry(l, r);
      }

      if (candidate == null) continue;
      if (deletedAt != null && !candidate.updatedAt.isAfter(deletedAt)) {
        // Deleted more recently than the entry was updated -> stay deleted.
        continue;
      }
      // Entry was updated after deletion -> remove stale tombstone.
      if (deletedAt != null && candidate.updatedAt.isAfter(deletedAt)) {
        mergedDeleted.remove(key);
      }
      mergedEntries.add(candidate);
    }

    // Merge account/source settings while ALWAYS preserving this device's
    // reading experience, display layout, appearance theme, and githubToken.
    ReaderSettings? mergedSettings = local.settings;
    DateTime? mergedSettingsUpdatedAt = local.settingsUpdatedAt;
    if (remote.settings != null) {
      final useRemote = local.settings == null ||
          (remote.settingsUpdatedAt != null &&
              (local.settingsUpdatedAt == null ||
                  remote.settingsUpdatedAt!.isAfter(local.settingsUpdatedAt!)));
      if (useRemote) {
        mergedSettings = local.settings != null
            ? local.settings!.mergeAccountPreferencesFrom(remote.settings!)
            : ReaderSettings(
                sourceBaseUrls: remote.settings!.sourceBaseUrls,
                sourceOrderByMode: remote.settings!.sourceOrderByMode,
                acceptedDarkMangaWarning:
                    remote.settings!.acceptedDarkMangaWarning,
                bookshelfSortOrder: remote.settings!.bookshelfSortOrder,
                contentMode: remote.settings!.contentMode,
                activeSourceId: remote.settings!.activeSourceId,
                activeNovelSourceId: remote.settings!.activeNovelSourceId,
                activeAnimeSourceId: remote.settings!.activeAnimeSourceId,
                activeDarkMangaSourceId:
                    remote.settings!.activeDarkMangaSourceId,
                showMockSources: remote.settings!.showMockSources,
                githubRepo: remote.settings!.githubRepo,
                autoCheckUpdateOnStartup:
                    remote.settings!.autoCheckUpdateOnStartup,
              );
        mergedSettingsUpdatedAt = remote.settingsUpdatedAt ?? remote.updatedAt;
      }
    }

    return CloudSyncSnapshot(
      entries: mergedEntries,
      deletedAtByKey: mergedDeleted,
      settings: mergedSettings,
      settingsUpdatedAt: mergedSettingsUpdatedAt,
      updatedAt: now,
    );
  }

  static ReadingProgress _mergeEntry(ReadingProgress a, ReadingProgress b) {
    final newer = !a.updatedAt.isBefore(b.updatedAt) ? a : b;
    final older = identical(newer, a) ? b : a;

    // Pick the most recent reading progress timestamp.
    ReadingProgress readSource = newer;
    if (older.lastReadAt != null &&
        (newer.lastReadAt == null || older.lastReadAt!.isAfter(newer.lastReadAt!))) {
      // Only adopt older's read progress if newer didn't explicitly clear history
      // after older was read.
      if (!newer.updatedAt.isAfter(older.lastReadAt!) ||
          newer.lastChapterId != null) {
        readSource = older;
      }
    }

    // Prefer the newer record's date when it already covers at least as many
    // chapters (so healed release dates overwrite older polluted cloud dates);
    // otherwise take the newest known date across both devices.
    final preferNewerDate = newer.knownChapterCount > 0 &&
        older.knownChapterCount > 0 &&
        newer.knownChapterCount >= older.knownChapterCount &&
        newer.effectiveLastUpdatedDate != null;
    final bestDate = preferNewerDate
        ? newer.effectiveLastUpdatedDate
        : ChapterClassifier.maxDate([
            a.effectiveLastUpdatedDate,
            b.effectiveLastUpdatedDate,
          ]);

    DateTime? earliestAdded;
    if (newer.isFavorite) {
      if (a.addedAt != null && b.addedAt != null) {
        earliestAdded = a.addedAt!.isBefore(b.addedAt!) ? a.addedAt : b.addedAt;
      } else {
        earliestAdded = newer.addedAt ?? older.addedAt;
      }
    }

    return ReadingProgress(
      manga: bestDate != null && newer.manga.normalizedUpdatedDate != bestDate
          ? newer.manga.copyWith(lastUpdatedAt: bestDate)
          : newer.manga,
      isFavorite: newer.isFavorite,
      lastChapterId: readSource.lastChapterId,
      lastChapterTitle: readSource.lastChapterTitle,
      lastChapterUrl: readSource.lastChapterUrl,
      lastPageIndex: readSource.lastPageIndex,
      totalPages: readSource.totalPages,
      knownChapterCount: newer.knownChapterCount >= older.knownChapterCount
          ? newer.knownChapterCount
          : older.knownChapterCount,
      latestChapterTitle: newer.latestChapterTitle ?? older.latestChapterTitle,
      latestChapterDate: bestDate,
      hasNewChapters: newer.hasNewChapters,
      newChapterIds: newer.newChapterIds,
      readLatestChapterId: readSource.readLatestChapterId,
      readLatestUpdatedDate: readSource.readLatestUpdatedDate,
      addedAt: earliestAdded,
      lastReadAt: readSource.lastReadAt,
      updatedAt: newer.updatedAt,
    );
  }
}

/// Production Firebase Auth + Cloud Firestore sync implementation working
/// across Android (Chrome Custom Tab OAuth) and Web (iPad/iPhone Safari).
class FirebaseCloudSyncService implements CloudSyncService {
  FirebaseCloudSyncService() : _available = Firebase.apps.isNotEmpty;

  final bool _available;

  @override
  bool get isAvailable => _available;

  CloudSyncUser? _mapUser(User? user) {
    if (user == null) return null;
    return CloudSyncUser(
      uid: user.uid,
      email: user.email ?? '',
      displayName: user.displayName,
      photoUrl: user.photoURL,
    );
  }

  @override
  CloudSyncUser? get currentUser =>
      _available ? _mapUser(FirebaseAuth.instance.currentUser) : null;

  @override
  Stream<CloudSyncUser?> get authStateChanges => _available
      ? FirebaseAuth.instance.authStateChanges().map(_mapUser)
      : const Stream<CloudSyncUser?>.empty();

  /// Resolves pending Web redirect login (used automatically on iOS Safari PWA).
  Future<CloudSyncUser?> checkPendingRedirectSignIn() async {
    if (!_available || !kIsWeb) return null;
    try {
      final result = await FirebaseAuth.instance.getRedirectResult();
      return _mapUser(result.user);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<CloudSyncUser?> signInWithGoogle() async {
    if (!_available) {
      throw StateError('目前平台尚未啟用 Firebase 雲端同步');
    }
    final provider = GoogleAuthProvider()
      ..addScope('email')
      ..addScope('profile')
      ..setCustomParameters({'prompt': 'select_account'});

    if (kIsWeb) {
      try {
        await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
      } catch (_) {}
      try {
        final cred = await FirebaseAuth.instance.signInWithPopup(provider);
        return _mapUser(cred.user ?? FirebaseAuth.instance.currentUser);
      } on FirebaseAuthException catch (e) {
        if (e.code == 'popup-blocked') {
          throw StateError(
            '瀏覽器封鎖了 Google 登入視窗，請在網址列允許此網站開啟「彈出式視窗」後再點擊登入一次。',
          );
        }
        if (e.code == 'popup-closed-by-user' ||
            e.code == 'cancelled-popup-request') {
          return _mapUser(FirebaseAuth.instance.currentUser);
        }
        // Only fall back to redirect when environment explicitly disallows popups (e.g. iOS standalone PWA).
        if (e.code == 'operation-not-supported-in-this-environment') {
          await FirebaseAuth.instance.signInWithRedirect(provider);
          return null;
        }
        rethrow;
      }
    }

    // Android native: uses Firebase Auth built-in Chrome Custom Tab OAuth flow.
    final cred = await FirebaseAuth.instance.signInWithProvider(provider);
    return _mapUser(cred.user);
  }

  @override
  Future<void> signOut() async {
    if (!_available) return;
    await FirebaseAuth.instance.signOut();
  }

  DocumentReference<Map<String, dynamic>> _snapshotDoc(String uid) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('sync')
        .doc('snapshot');
  }

  @override
  Future<CloudSyncSnapshot?> fetchSnapshot(String uid) async {
    if (!_available) return null;
    final snap = await _snapshotDoc(uid).get();
    if (!snap.exists || snap.data() == null) return null;
    return CloudSyncSnapshot.fromJson(snap.data()!);
  }

  @override
  Future<void> uploadSnapshot(String uid, CloudSyncSnapshot snapshot) async {
    if (!_available) return;
    await _snapshotDoc(uid).set(snapshot.toJson());
  }
}

/// Safe offline no-op implementation used in unit & widget tests.
class NoOpCloudSyncService implements CloudSyncService {
  const NoOpCloudSyncService();

  @override
  bool get isAvailable => false;

  @override
  CloudSyncUser? get currentUser => null;

  @override
  Stream<CloudSyncUser?> get authStateChanges =>
      const Stream<CloudSyncUser?>.empty();

  @override
  Future<CloudSyncUser?> signInWithGoogle() async => null;

  @override
  Future<void> signOut() async {}

  @override
  Future<CloudSyncSnapshot?> fetchSnapshot(String uid) async => null;

  @override
  Future<void> uploadSnapshot(String uid, CloudSyncSnapshot snapshot) async {}
}
