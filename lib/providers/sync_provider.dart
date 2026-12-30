import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../services/cloud_sync_service.dart';
import '../services/local_storage_service.dart';
import 'bookshelf_provider.dart';
import 'settings_provider.dart';

/// Coordinates Google Account sign-in and bidirectional cloud sync between
/// local Hive storage ([BookshelfProvider] / [SettingsProvider]) and Cloud Firestore.
class SyncProvider extends ChangeNotifier {
  SyncProvider({
    required CloudSyncService syncService,
    required LocalStorageService storage,
    required BookshelfProvider bookshelfProvider,
    required SettingsProvider settingsProvider,
  })  : _syncService = syncService,
        _storage = storage,
        _bookshelf = bookshelfProvider,
        _settings = settingsProvider {
    _user = _syncService.currentUser;
    _authSub = _syncService.authStateChanges.listen(_onAuthChanged);
    _bookshelf.addListener(_onBookshelfChanged);
    _settings.addListener(_onSettingsChanged);
    _lastCloudSettingsHash = jsonEncode(_settings.settings.toCloudSyncJson());

    if (_syncService is FirebaseCloudSyncService) {
      unawaited(_handleInitialWebRedirect());
    }
    if (_user != null) {
      unawaited(syncNow(silent: true));
    }
  }

  final CloudSyncService _syncService;
  final LocalStorageService _storage;
  final BookshelfProvider _bookshelf;
  final SettingsProvider _settings;

  StreamSubscription<CloudSyncUser?>? _authSub;
  Timer? _debounceTimer;
  Future<bool>? _activeSyncFuture;

  CloudSyncUser? _user;
  bool _isSigningIn = false;
  bool _isSyncing = false;
  bool _applyingRemote = false;
  DateTime? _lastSyncedAt;
  DateTime? _localSettingsUpdatedAt;
  String _lastCloudSettingsHash = '';
  String? _errorMessage;
  String? _statusMessage;

  bool get isAvailable => _syncService.isAvailable;
  CloudSyncUser? get user => _user;
  bool get isSignedIn => _user != null;
  bool get isSigningIn => _isSigningIn;
  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncedAt => _lastSyncedAt;
  String? get errorMessage => _errorMessage;
  String? get statusMessage => _statusMessage;

  Future<void> _handleInitialWebRedirect() async {
    final service = _syncService;
    if (service is! FirebaseCloudSyncService) return;
    final redirectedUser = await service.checkPendingRedirectSignIn();
    if (redirectedUser != null) {
      _user = redirectedUser;
      notifyListeners();
      await syncNow(silent: true);
    }
  }

  void _onAuthChanged(CloudSyncUser? nextUser) {
    final prevUid = _user?.uid;
    _user = nextUser;
    if (nextUser == null) {
      _lastSyncedAt = null;
      _statusMessage = null;
    } else if (nextUser.uid != prevUid && !_isSigningIn) {
      unawaited(syncNow(silent: true));
    }
    notifyListeners();
  }

  void _onBookshelfChanged() {
    if (_applyingRemote || !isSignedIn || _bookshelf.isCheckingUpdates) return;
    _scheduleDebouncedSync();
  }

  void _onSettingsChanged() {
    if (_applyingRemote || !isSignedIn) return;
    final nextHash = jsonEncode(_settings.settings.toCloudSyncJson());
    if (nextHash == _lastCloudSettingsHash) {
      // Only per-device reading/display/theme settings changed; skip cloud upload.
      return;
    }
    _lastCloudSettingsHash = nextHash;
    _localSettingsUpdatedAt = DateTime.now();
    _scheduleDebouncedSync();
  }

  void _scheduleDebouncedSync() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(seconds: 3), () {
      unawaited(syncNow(silent: true));
    });
  }

  Future<bool> signInWithGoogle() async {
    if (_isSigningIn) return false;
    _isSigningIn = true;
    _errorMessage = null;
    _statusMessage = null;
    notifyListeners();

    try {
      final signedIn = await _syncService.signInWithGoogle();
      if (signedIn != null) {
        _user = signedIn;
        _isSigningIn = false;
        notifyListeners();
        await syncNow(silent: false);
        return true;
      }
      return false;
    } catch (e) {
      _errorMessage = 'Google 登入失敗：$e';
      return false;
    } finally {
      _isSigningIn = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    _debounceTimer?.cancel();
    _errorMessage = null;
    _statusMessage = null;
    await _syncService.signOut();
    _user = null;
    _lastSyncedAt = null;
    notifyListeners();
  }

  /// Performs a full bidirectional merge with Cloud Firestore.
  Future<bool> syncNow({bool silent = false}) {
    if (_activeSyncFuture != null) return _activeSyncFuture!;
    final future = _performSync(silent: silent);
    _activeSyncFuture = future;
    future.whenComplete(() {
      if (identical(_activeSyncFuture, future)) {
        _activeSyncFuture = null;
      }
    });
    return future;
  }

  Future<bool> _performSync({required bool silent}) async {
    final current = _user;
    if (current == null) return false;

    _isSyncing = true;
    if (!silent) {
      _errorMessage = null;
      _statusMessage = '正在與 Google 雲端同步...';
    }
    notifyListeners();

    try {
      final localEntries = _storage.loadAllProgress();
      final localSnapshot = CloudSyncSnapshot(
        entries: localEntries,
        deletedAtByKey: _bookshelf.deletedAtByKey,
        settings: _settings.settings,
        settingsUpdatedAt: _localSettingsUpdatedAt,
        updatedAt: DateTime.now(),
      );

      final remoteSnapshot = await _syncService.fetchSnapshot(current.uid);
      final merged = CloudSyncService.mergeSnapshots(
        local: localSnapshot,
        remote: remoteSnapshot,
      );

      // Apply merged state locally without re-triggering debounce upload loop.
      _applyingRemote = true;
      try {
        await _bookshelf.applySyncedEntries(
          entries: merged.entries,
          deletedAtByKey: merged.deletedAtByKey,
        );
        if (merged.settings != null) {
          await _settings.restoreSettings(
            _settings.settings.mergeAccountPreferencesFrom(merged.settings!),
          );
          _lastCloudSettingsHash =
              jsonEncode(_settings.settings.toCloudSyncJson());
          _localSettingsUpdatedAt = merged.settingsUpdatedAt;
        }
      } finally {
        _applyingRemote = false;
      }

      // Upload merged state back to Firestore so other devices receive local changes.
      await _syncService.uploadSnapshot(current.uid, merged);

      _lastSyncedAt = DateTime.now();
      _errorMessage = null;
      _statusMessage = '已完成雙向同步（共 ${merged.entries.length} 筆紀錄）';
      return true;
    } catch (e) {
      _errorMessage = '雲端同步失敗：$e';
      _statusMessage = null;
      return false;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _authSub?.cancel();
    _bookshelf.removeListener(_onBookshelfChanged);
    _settings.removeListener(_onSettingsChanged);
    super.dispose();
  }
}
