import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';

import '../core/constants/app_constants.dart';
import '../core/platform/external_url_launcher.dart';
import '../firebase_options.dart';
import 'cloud_sync_service.dart';
import 'firestore_rest_codec.dart';
import 'local_storage_service.dart';

/// Factory picking [DesktopCloudSyncService] on Windows/macOS/Linux desktop and
/// [FirebaseCloudSyncService] on Android/iOS mobile.
CloudSyncService createPlatformCloudSyncService({
  required LocalStorageService storage,
}) {
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    return DesktopCloudSyncService(storage: storage);
  }
  return FirebaseCloudSyncService();
}

/// Google Account + Cloud Firestore sync for Windows / macOS / Linux desktop.
///
/// How it works (100% compatible with Android APK & Web/iOS Safari accounts):
/// 1. Starts a short-lived local loopback server (`http://127.0.0.1:<port>/callback`)
///    with a random cryptographic `state` nonce.
/// 2. Opens the user's browser to `https://minimalmangareader.vercel.app/desktop-auth.html`
///    which completes standard Firebase Google Sign-In (`signInWithPopup`) and
///    POSTs the resulting Firebase `uid`, `idToken`, and `refreshToken` back to
///    `127.0.0.1:<port>/callback`.
/// 3. Persists the refresh token + user profile locally in Hive and syncs the
///    exact same `users/{uid}/sync/snapshot` document via official Firebase
///    Secure Token & Cloud Firestore REST APIs.
class DesktopCloudSyncService implements CloudSyncService {
  DesktopCloudSyncService({
    required LocalStorageService storage,
    Dio? dio,
    String? authBridgeBaseUrl,
    Future<bool> Function(String url)? openExternalUrl,
  })  : _storage = storage,
        _authBridgeBaseUrl = authBridgeBaseUrl ?? AppConstants.webAppUrl,
        _openExternalUrl = openExternalUrl ?? ExternalUrlLauncher.openUrl,
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 15),
                receiveTimeout: const Duration(seconds: 20),
                validateStatus: (status) => status != null && status < 600,
              ),
            ) {
    _restoreSession();
  }

  static const String _sessionStorageKey = 'desktop_cloud_auth_v1';

  final LocalStorageService _storage;
  final Dio _dio;
  final String _authBridgeBaseUrl;
  final Future<bool> Function(String url) _openExternalUrl;

  final StreamController<CloudSyncUser?> _authController =
      StreamController<CloudSyncUser?>.broadcast();

  CloudSyncUser? _user;
  String? _refreshToken;
  String? _idToken;
  DateTime? _idTokenExpiresAt;
  HttpServer? _activeAuthServer;

  String get _webApiKey => DefaultFirebaseOptions.web.apiKey;
  String get _projectId => DefaultFirebaseOptions.web.projectId;

  @override
  bool get isAvailable => _webApiKey.isNotEmpty && _projectId.isNotEmpty;

  @override
  CloudSyncUser? get currentUser => _user;

  @override
  Stream<CloudSyncUser?> get authStateChanges => _authController.stream;

  void _restoreSession() {
    final raw = _storage.readDeviceLocalValue(_sessionStorageKey);
    if (raw == null || raw.trim().isEmpty) return;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final uid = map['uid']?.toString().trim() ?? '';
      final refresh = map['refreshToken']?.toString().trim() ?? '';
      if (uid.isEmpty || refresh.isEmpty) return;
      _refreshToken = refresh;
      _user = CloudSyncUser(
        uid: uid,
        email: map['email']?.toString() ?? '',
        displayName: (map['displayName']?.toString().isNotEmpty ?? false)
            ? map['displayName'].toString()
            : null,
        photoUrl: (map['photoUrl']?.toString().isNotEmpty ?? false)
            ? map['photoUrl'].toString()
            : null,
      );
    } catch (_) {
      // Ignore corrupted local session; user can sign in again cleanly.
    }
  }

  Future<void> _persistSession() async {
    final user = _user;
    final refresh = _refreshToken;
    if (user == null || refresh == null || refresh.isEmpty) {
      await _storage.writeDeviceLocalValue(_sessionStorageKey, null);
      return;
    }
    await _storage.writeDeviceLocalValue(
      _sessionStorageKey,
      jsonEncode({
        'uid': user.uid,
        'email': user.email,
        'displayName': user.displayName ?? '',
        'photoUrl': user.photoUrl ?? '',
        'refreshToken': refresh,
      }),
    );
  }

  static String _generateNonce() {
    final rng = Random.secure();
    final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  @override
  Future<CloudSyncUser?> signInWithGoogle() async {
    await _closeActiveAuthServer();

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _activeAuthServer = server;
    final state = _generateNonce();
    final completer = Completer<CloudSyncUser?>();

    final timeoutTimer = Timer(const Duration(minutes: 4), () {
      if (!completer.isCompleted) {
        completer.completeError(
          TimeoutException('等待 Google 瀏覽器授權逾時，請再試一次'),
        );
      }
    });

    server.listen(
      (HttpRequest req) async {
        try {
          if (req.uri.path != '/callback') {
            req.response
              ..statusCode = HttpStatus.notFound
              ..write('Not Found');
            await req.response.close();
            return;
          }

          Map<String, String> params;
          if (req.method.toUpperCase() == 'POST') {
            final body = await utf8.decoder.bind(req).join();
            params = Uri.splitQueryString(body);
          } else {
            params = req.uri.queryParameters;
          }

          final receivedState = params['state']?.trim() ?? '';
          final idToken = params['idToken']?.trim() ?? '';
          final refreshToken = params['refreshToken']?.trim() ?? '';
          final uid = params['uid']?.trim() ?? '';
          final email = params['email']?.trim() ?? '';
          final displayName = params['displayName']?.trim() ?? '';
          final photoUrl = params['photoUrl']?.trim() ?? '';

          if (receivedState != state ||
              idToken.isEmpty ||
              refreshToken.isEmpty ||
              uid.isEmpty) {
            req.response
              ..statusCode = HttpStatus.badRequest
              ..headers.contentType = ContentType.html
              ..write(_buildResultHtml(
                success: false,
                message: '授權驗證失敗，請回到極簡漫畫 Windows 版重新點擊登入。',
              ));
            await req.response.close();
            return;
          }

          _user = CloudSyncUser(
            uid: uid,
            email: email,
            displayName: displayName.isNotEmpty ? displayName : null,
            photoUrl: photoUrl.isNotEmpty ? photoUrl : null,
          );
          _idToken = idToken;
          _refreshToken = refreshToken;
          _idTokenExpiresAt = DateTime.now().add(const Duration(minutes: 50));
          await _persistSession();
          _authController.add(_user);

          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write(_buildResultHtml(
              success: true,
              message: '已成功連結 Google 帳號（$email）！您可以關閉此瀏覽器分頁，回到極簡漫畫 Windows 版。',
            ));
          await req.response.close();

          if (!completer.isCompleted) {
            completer.complete(_user);
          }
        } catch (e) {
          try {
            req.response
              ..statusCode = HttpStatus.internalServerError
              ..write('Auth callback error');
            await req.response.close();
          } catch (_) {}
          if (!completer.isCompleted) {
            completer.completeError(e);
          }
        }
      },
      onError: (Object err) {
        if (!completer.isCompleted) {
          completer.completeError(err);
        }
      },
    );

    final base = _authBridgeBaseUrl.replaceAll(RegExp(r'/+$'), '');
    final authUrl =
        '$base/desktop-auth.html?port=${server.port}&state=${Uri.encodeQueryComponent(state)}';

    final launched = await _openExternalUrl(authUrl);
    if (!launched) {
      timeoutTimer.cancel();
      await _closeActiveAuthServer();
      throw StateError('無法自動開啟系統瀏覽器進行 Google 登入，請手動開啟：$authUrl');
    }

    try {
      return await completer.future;
    } finally {
      timeoutTimer.cancel();
      await _closeActiveAuthServer();
    }
  }

  Future<void> _closeActiveAuthServer() async {
    final s = _activeAuthServer;
    _activeAuthServer = null;
    if (s != null) {
      try {
        await s.close(force: true);
      } catch (_) {}
    }
  }

  static String _buildResultHtml({
    required bool success,
    required String message,
  }) {
    final color = success ? '#81c784' : '#ef9a9a';
    final title = success ? '✅ Google 帳號授權成功' : '⚠️ 授權未完成';
    return '''
<!DOCTYPE html>
<html lang="zh-Hant">
<head>
  <meta charset="UTF-8" />
  <title>極簡漫畫 Windows 版</title>
  <style>
    body {
      margin: 0; min-height: 100vh; display: flex; align-items: center;
      justify-content: center; background: #101216; color: #e8eaed;
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", "Microsoft JhengHei", sans-serif;
    }
    .box {
      max-width: 420px; padding: 28px 24px; border-radius: 14px;
      background: #171a21; border: 1px solid rgba(255,255,255,0.12);
      text-align: center;
    }
    h2 { margin: 0 0 10px; color: $color; font-size: 19px; }
    p { margin: 0; font-size: 14px; line-height: 1.6; color: #b7c0ce; }
  </style>
</head>
<body>
  <div class="box">
    <h2>$title</h2>
    <p>$message</p>
  </div>
</body>
</html>
''';
  }

  @override
  Future<void> signOut() async {
    await _closeActiveAuthServer();
    _user = null;
    _idToken = null;
    _refreshToken = null;
    _idTokenExpiresAt = null;
    await _persistSession();
    _authController.add(null);
  }

  Future<String> _ensureValidIdToken({bool forceRefresh = false}) async {
    final now = DateTime.now();
    if (!forceRefresh &&
        _idToken != null &&
        _idToken!.isNotEmpty &&
        _idTokenExpiresAt != null &&
        now.isBefore(_idTokenExpiresAt!)) {
      return _idToken!;
    }

    final refresh = _refreshToken;
    if (refresh == null || refresh.isEmpty) {
      throw StateError('尚未登入 Google 帳號，請重新登入後再同步');
    }

    final resp = await _dio.post<dynamic>(
      'https://securetoken.googleapis.com/v1/token?key=$_webApiKey',
      data: 'grant_type=refresh_token&refresh_token=${Uri.encodeQueryComponent(refresh)}',
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        validateStatus: (status) => status != null && status < 600,
      ),
    );
    final status = resp.statusCode ?? 0;
    if (status == 200) {
      final map = _asMap(resp.data);
      final newIdToken = map?['id_token']?.toString().trim() ?? '';
      final newRefresh = map?['refresh_token']?.toString().trim() ?? '';
      final expiresIn = int.tryParse(map?['expires_in']?.toString() ?? '') ?? 3600;
      if (newIdToken.isEmpty) {
        throw StateError('更新 Google 登入憑證失敗，請重新登入');
      }
      _idToken = newIdToken;
      _idTokenExpiresAt =
          now.add(Duration(seconds: (expiresIn - 120).clamp(300, 3500)));
      if (newRefresh.isNotEmpty && newRefresh != _refreshToken) {
        _refreshToken = newRefresh;
        await _persistSession();
      }
      return newIdToken;
    }

    if (status == 400 || status == 401 || status == 403) {
      await signOut();
      throw StateError('Google 登入憑證已過期，請重新登入 Google 帳號');
    }
    throw StateError('更新雲端登入憑證失敗（HTTP $status）');
  }

  String _snapshotDocUrl(String uid) =>
      'https://firestore.googleapis.com/v1/projects/$_projectId/databases/(default)/documents/users/$uid/sync/snapshot';

  @override
  Future<CloudSyncSnapshot?> fetchSnapshot(String uid) async {
    return _withAuthRetry((token) async {
      final resp = await _dio.get<dynamic>(
        _snapshotDocUrl(uid),
        options: Options(
          headers: {'Authorization': 'Bearer $token'},
          validateStatus: (status) => status != null && status < 600,
        ),
      );
      final status = resp.statusCode ?? 0;
      if (status == 404) return null;
      if (status == 401) throw const _UnauthorizedError();
      if (status != 200) {
        throw StateError('讀取雲端同步資料失敗（HTTP $status）');
      }
      final map = _asMap(resp.data);
      final rawFields = map?['fields'];
      if (rawFields is! Map) return null;
      final decoded = FirestoreRestCodec.fromFirestoreFields(
        Map<String, dynamic>.from(rawFields),
      );
      return CloudSyncSnapshot.fromJson(decoded);
    });
  }

  @override
  Future<void> uploadSnapshot(String uid, CloudSyncSnapshot snapshot) async {
    final fields = FirestoreRestCodec.toFirestoreFields(snapshot.toJson());
    await _withAuthRetry<void>((token) async {
      final resp = await _dio.patch<dynamic>(
        _snapshotDocUrl(uid),
        data: jsonEncode({'fields': fields}),
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {'Authorization': 'Bearer $token'},
          validateStatus: (status) => status != null && status < 600,
        ),
      );
      final status = resp.statusCode ?? 0;
      if (status == 401) throw const _UnauthorizedError();
      if (status < 200 || status >= 300) {
        throw StateError('上傳雲端同步資料失敗（HTTP $status）');
      }
    });
  }

  Future<T> _withAuthRetry<T>(Future<T> Function(String token) action) async {
    final token = await _ensureValidIdToken();
    try {
      return await action(token);
    } on _UnauthorizedError {
      final refreshed = await _ensureValidIdToken(forceRefresh: true);
      return await action(refreshed);
    }
  }

  static Map<String, dynamic>? _asMap(dynamic raw) {
    if (raw is Map<String, dynamic>) return raw;
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    return null;
  }
}

class _UnauthorizedError implements Exception {
  const _UnauthorizedError();
}
