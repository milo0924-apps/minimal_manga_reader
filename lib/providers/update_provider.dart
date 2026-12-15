import 'package:flutter/foundation.dart';

import '../services/github_update_service.dart';

/// Manages GitHub version checks, startup update notifications, and latest release info.
class UpdateProvider extends ChangeNotifier {
  UpdateProvider({GitHubUpdateService? service})
      : _service = service ?? GitHubUpdateService();

  final GitHubUpdateService _service;

  bool _isChecking = false;
  AppUpdateInfo? _latestInfo;
  String? _errorMessage;
  bool _requiresToken = false;
  bool _hasCheckedOnStartup = false;

  bool get isChecking => _isChecking;
  AppUpdateInfo? get latestInfo => _latestInfo;
  String? get errorMessage => _errorMessage;
  bool get requiresToken => _requiresToken;
  bool get hasUpdate => _latestInfo?.hasUpdate ?? false;
  bool get hasCheckedOnStartup => _hasCheckedOnStartup;

  Future<AppUpdateInfo?> checkForUpdates({
    required String repoSlug,
    String token = '',
    bool isStartup = false,
  }) async {
    if (_isChecking) return _latestInfo;
    if (isStartup) {
      if (_hasCheckedOnStartup) return _latestInfo;
      _hasCheckedOnStartup = true;
    }

    _isChecking = true;
    _errorMessage = null;
    _requiresToken = false;
    notifyListeners();

    try {
      final info = await _service.checkLatestVersion(
        repoSlug: repoSlug,
        token: token,
      );
      _latestInfo = info;
      return info;
    } on GitHubUpdateException catch (e) {
      _errorMessage = e.message;
      _requiresToken = e.requiresToken;
      return null;
    } catch (e) {
      _errorMessage = '檢查更新失敗：$e';
      return null;
    } finally {
      _isChecking = false;
      notifyListeners();
    }
  }
}
