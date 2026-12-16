enum ApkInstallStatus {
  launched,
  needsPermission,
  unsupported,
  failed,
}

/// Web stub (PWA updates automatically via Vercel deployments; APK install is Android-only).
class ApkInstaller {
  ApkInstaller._();

  static bool get isSupported => false;

  static Future<String> downloadApk({
    required String url,
    required String versionTag,
    String token = '',
    void Function(double progress)? onProgress,
  }) async {
    throw UnsupportedError('網頁版無需下載 APK，重新整理即可使用最新版本');
  }

  static Future<bool> fileExists(String? path) async => false;

  static Future<ApkInstallStatus> installApk(String filePath) async {
    return ApkInstallStatus.unsupported;
  }
}
