import 'package:flutter/foundation.dart';

import '../core/platform/apk_installer.dart';
import '../services/github_update_service.dart';

/// Manages GitHub version checks, startup update notifications, latest release info,
/// and Android in-app APK downloading & installation.
class UpdateProvider extends ChangeNotifier {
  UpdateProvider({GitHubUpdateService? service})
      : _service = service ?? GitHubUpdateService();

  final GitHubUpdateService _service;

  bool _isChecking = false;
  AppUpdateInfo? _latestInfo;
  String? _errorMessage;
  bool _requiresToken = false;
  bool _hasCheckedOnStartup = false;

  // In-app APK download & install state (Android)
  bool _isDownloading = false;
  double _downloadProgress = 0.0;
  String? _downloadedApkPath;
  String? _downloadedForVersion;
  bool _needsInstallPermissionHint = false;
  String? _installErrorMessage;

  bool get isChecking => _isChecking;
  AppUpdateInfo? get latestInfo => _latestInfo;
  String? get errorMessage => _errorMessage;
  bool get requiresToken => _requiresToken;
  bool get hasUpdate => _latestInfo?.hasUpdate ?? false;
  bool get hasCheckedOnStartup => _hasCheckedOnStartup;

  bool get isDownloading => _isDownloading;
  double get downloadProgress => _downloadProgress;
  String? get downloadedApkPath => _downloadedApkPath;
  bool get needsInstallPermissionHint => _needsInstallPermissionHint;
  String? get installErrorMessage => _installErrorMessage;

  bool hasDownloadedFor(AppUpdateInfo info) =>
      _downloadedApkPath != null && _downloadedForVersion == info.latestVersion;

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

  Future<ApkInstallStatus> downloadAndInstallUpdate({
    required AppUpdateInfo info,
    String token = '',
  }) async {
    if (_isDownloading) return ApkInstallStatus.unsupported;
    final apkUrl = info.apkDownloadUrl;
    if (!ApkInstaller.isSupported || apkUrl == null || apkUrl.isEmpty) {
      return ApkInstallStatus.unsupported;
    }

    _installErrorMessage = null;

    // If APK for this exact version is already downloaded, launch installer directly
    if (_downloadedApkPath != null &&
        _downloadedForVersion == info.latestVersion &&
        await ApkInstaller.fileExists(_downloadedApkPath)) {
      final status = await ApkInstaller.installApk(_downloadedApkPath!);
      _needsInstallPermissionHint = status == ApkInstallStatus.needsPermission;
      if (status == ApkInstallStatus.failed) {
        _installErrorMessage = '無法啟動系統安裝器，請改用瀏覽器下載安裝。';
      }
      notifyListeners();
      return status;
    }

    _isDownloading = true;
    _downloadProgress = 0.0;
    _needsInstallPermissionHint = false;
    notifyListeners();

    try {
      final savedPath = await ApkInstaller.downloadApk(
        url: apkUrl,
        versionTag: info.latestVersion,
        token: token,
        onProgress: (p) {
          if ((p - _downloadProgress).abs() >= 0.01 || p >= 1.0) {
            _downloadProgress = p;
            notifyListeners();
          }
        },
      );
      _downloadedApkPath = savedPath;
      _downloadedForVersion = info.latestVersion;
      _downloadProgress = 1.0;
      _isDownloading = false;

      final status = await ApkInstaller.installApk(savedPath);
      _needsInstallPermissionHint = status == ApkInstallStatus.needsPermission;
      if (status == ApkInstallStatus.failed) {
        _installErrorMessage = 'APK 已下載完成，但無法啟動安裝器，請點擊下方改用瀏覽器下載。';
      }
      notifyListeners();
      return status;
    } catch (e) {
      _isDownloading = false;
      _downloadProgress = 0.0;
      _installErrorMessage = '下載更新失敗：$e';
      notifyListeners();
      return ApkInstallStatus.failed;
    }
  }

  void clearInstallFeedback() {
    _installErrorMessage = null;
    _needsInstallPermissionHint = false;
    notifyListeners();
  }
}
