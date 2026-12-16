import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../constants/app_constants.dart';

enum ApkInstallStatus {
  launched,
  needsPermission,
  unsupported,
  failed,
}

/// Android native in-app APK downloader & installer via `FileProvider` + `REQUEST_INSTALL_PACKAGES`.
class ApkInstaller {
  ApkInstaller._();

  static const MethodChannel _channel =
      MethodChannel('minimal_manga_reader/external_url');

  static bool get isSupported => Platform.isAndroid;

  static Future<String> downloadApk({
    required String url,
    required String versionTag,
    String token = '',
    void Function(double progress)? onProgress,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('僅支援於 Android 裝置上直接下載安裝 APK');
    }

    final cacheDir = await getTemporaryDirectory();
    final updatesDir = Directory('${cacheDir.path}/updates');
    if (!updatesDir.existsSync()) {
      await updatesDir.create(recursive: true);
    } else {
      for (final entity in updatesDir.listSync()) {
        if (entity is File && entity.path.endsWith('.apk')) {
          try {
            entity.deleteSync();
          } catch (_) {}
        }
      }
    }

    final safeTag = versionTag.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final savePath = '${updatesDir.path}/minimal_manga_reader_$safeTag.apk';

    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(minutes: 5),
        followRedirects: true,
        maxRedirects: 8,
      ),
    );

    final trimmedToken = token.trim();
    final headers = <String, String>{
      'User-Agent': 'MinimalMangaReader/${AppConstants.appVersion}',
      if (trimmedToken.isNotEmpty) 'Authorization': 'Bearer $trimmedToken',
    };

    await dio.download(
      url,
      savePath,
      options: Options(headers: headers),
      onReceiveProgress: (received, total) {
        if (total > 0 && onProgress != null) {
          onProgress((received / total).clamp(0.0, 1.0));
        }
      },
    );

    final file = File(savePath);
    if (!file.existsSync() || file.lengthSync() < 1024) {
      if (file.existsSync()) file.deleteSync();
      throw Exception('下載的 APK 檔案不完整，請重試');
    }

    // Verify valid ZIP/APK magic header ("PK")
    final raf = file.openSync(mode: FileMode.read);
    try {
      final magic = raf.readSync(2);
      if (magic.length < 2 || magic[0] != 0x50 || magic[1] != 0x4B) {
        file.deleteSync();
        throw Exception('下載檔案不是有效的 APK 安裝檔');
      }
    } finally {
      raf.closeSync();
    }

    onProgress?.call(1.0);
    return savePath;
  }

  static Future<bool> fileExists(String? path) async {
    if (path == null || path.isEmpty) return false;
    return File(path).existsSync();
  }

  static Future<ApkInstallStatus> installApk(String filePath) async {
    if (!isSupported) return ApkInstallStatus.unsupported;
    try {
      final status = await _channel.invokeMethod<String>(
        'installApk',
        {'path': filePath},
      );
      switch (status) {
        case 'launched':
          return ApkInstallStatus.launched;
        case 'needs_permission':
          return ApkInstallStatus.needsPermission;
        default:
          return ApkInstallStatus.failed;
      }
    } catch (_) {
      return ApkInstallStatus.failed;
    }
  }
}
