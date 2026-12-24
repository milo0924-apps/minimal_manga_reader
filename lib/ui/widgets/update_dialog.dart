import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/platform/apk_installer.dart';
import '../../providers/settings_provider.dart';
import '../../providers/update_provider.dart';
import '../../services/github_update_service.dart';

/// Displays an interactive update dialog supporting direct in-app APK download &
/// Android system installation (with live progress bar) plus browser fallback.
Future<void> showInAppUpdateDialog({
  required BuildContext context,
  required AppUpdateInfo info,
  required Future<void> Function(String url) onFallbackOpenUrl,
  bool showIgnoreOption = true,
}) async {
  context.read<UpdateProvider>().clearInstallFeedback();
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _InAppUpdateAlertDialog(
      info: info,
      onFallbackOpenUrl: onFallbackOpenUrl,
      showIgnoreOption: showIgnoreOption,
    ),
  );
}

class _InAppUpdateAlertDialog extends StatelessWidget {
  const _InAppUpdateAlertDialog({
    required this.info,
    required this.onFallbackOpenUrl,
    required this.showIgnoreOption,
  });

  final AppUpdateInfo info;
  final Future<void> Function(String url) onFallbackOpenUrl;
  final bool showIgnoreOption;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final updateProvider = context.watch<UpdateProvider>();
    final settings = context.read<SettingsProvider>().settings;

    final isWindowsNative = defaultTargetPlatform == TargetPlatform.windows;
    final platformDownloadUrl =
        info.bestDownloadUrlForPlatform(defaultTargetPlatform);
    final canDirectInstall = ApkInstaller.isSupported &&
        info.apkDownloadUrl != null &&
        info.apkDownloadUrl!.isNotEmpty;
    final isDownloading = updateProvider.isDownloading;
    final isDownloaded = updateProvider.hasDownloadedFor(info);

    return PopScope(
      canPop: !isDownloading,
      child: AlertDialog(
        icon: Icon(
          Icons.system_update_rounded,
          color: colorScheme.primary,
          size: 32,
        ),
        title: const Text('發現新版本'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '目前版本：${info.currentVersion}',
                style: TextStyle(
                  fontSize: 13,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Flexible(
                    child: Text(
                      '最新版本：${info.latestVersion}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.primary,
                      ),
                    ),
                  ),
                  if (info.publishedDate != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      info.publishedDate!,
                      style: TextStyle(
                        fontSize: 11,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
              const Divider(height: 20),
              Text(
                info.releaseTitle,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                info.releaseNotes,
                style: const TextStyle(fontSize: 13, height: 1.45),
              ),
              if (isDownloading) ...[
                const SizedBox(height: 14),
                LinearProgressIndicator(
                  value: updateProvider.downloadProgress > 0
                      ? updateProvider.downloadProgress
                      : null,
                  borderRadius: BorderRadius.circular(6),
                ),
                const SizedBox(height: 6),
                Text(
                  '正在 App 內下載新版 APK... ${(updateProvider.downloadProgress * 100).round()}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.primary,
                  ),
                ),
              ],
              if (updateProvider.needsInstallPermissionHint) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'APK 已下載完成！請先於系統設定開啟「允許安裝未知應用程式」，返回後點擊下方「立即安裝」即可原地升級。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              ],
              if (updateProvider.installErrorMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  updateProvider.installErrorMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (showIgnoreOption && !isDownloading)
            TextButton(
              onPressed: () {
                context
                    .read<SettingsProvider>()
                    .setIgnoredUpdateVersion(info.latestVersion);
                Navigator.of(context).pop();
              },
              child: const Text('略過此版本'),
            ),
          if (!isDownloading)
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('稍後提醒'),
            ),
          if (canDirectInstall && !isDownloading)
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                onFallbackOpenUrl(info.bestDownloadUrl);
              },
              child: const Text('改用瀏覽器'),
            ),
          FilledButton.icon(
            onPressed: isDownloading
                ? null
                : () async {
                    if (canDirectInstall) {
                      await context
                          .read<UpdateProvider>()
                          .downloadAndInstallUpdate(
                            info: info,
                            token: settings.githubToken,
                          );
                    } else {
                      Navigator.of(context).pop();
                      await onFallbackOpenUrl(platformDownloadUrl);
                    }
                  },
            icon: Icon(
              isDownloading
                  ? Icons.downloading_rounded
                  : isDownloaded
                      ? Icons.install_mobile_rounded
                      : Icons.download_rounded,
              size: 18,
            ),
            label: Text(
              !canDirectInstall
                  ? (isWindowsNative ? '下載新版 Windows (.exe)' : '前往下載')
                  : isDownloading
                      ? '下載中...'
                      : isDownloaded
                          ? '立即安裝'
                          : '下載並安裝',
            ),
          ),
        ],
      ),
    );
  }
}
