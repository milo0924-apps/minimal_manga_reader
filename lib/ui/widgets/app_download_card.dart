import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/platform/external_url_launcher.dart';
import '../../providers/settings_provider.dart';
import '../../services/github_update_service.dart';

/// Reusable cross-platform download card exposing 1-click download & copyable
/// links for Windows Desktop (`.exe` installer & portable `.zip`) and Android
/// (`.apk`), highlighted for solving Web-only Manhuagui / Bilinovel limits.
class AppDownloadCard extends StatefulWidget {
  const AppDownloadCard({
    super.key,
    this.compact = false,
  });

  final bool compact;

  /// Resolves the best direct download URL for the requested release asset,
  /// querying GitHub Releases API first (to respect private tokens / renamed
  /// assets) and falling back cleanly to GitHub's permanent
  /// `/releases/latest/download/<asset>` link.
  static Future<String> resolveAssetUrl(
    BuildContext context, {
    required String assetName,
    required bool isWindowsExe,
    bool isWindowsZip = false,
  }) async {
    final settings = context.read<SettingsProvider>().settings;
    final repo = settings.githubRepo.trim().isNotEmpty
        ? GitHubUpdateService.normalizeRepoSlug(settings.githubRepo)
        : AppConstants.defaultGitHubRepo;

    final directFallback = AppConstants.latestReleaseAssetUrl(assetName, repo);
    try {
      final info = await GitHubUpdateService().checkLatestVersion(
        repoSlug: repo,
        token: settings.githubToken,
      );
      if (isWindowsExe &&
          info.windowsExeDownloadUrl != null &&
          info.windowsExeDownloadUrl!.isNotEmpty) {
        return info.windowsExeDownloadUrl!;
      }
      if (isWindowsZip &&
          info.windowsZipDownloadUrl != null &&
          info.windowsZipDownloadUrl!.isNotEmpty) {
        return info.windowsZipDownloadUrl!;
      }
      if (!isWindowsExe &&
          !isWindowsZip &&
          info.apkDownloadUrl != null &&
          info.apkDownloadUrl!.isNotEmpty) {
        return info.apkDownloadUrl!;
      }
    } catch (_) {
      // Fall back to permanent latest release asset URL.
    }
    return directFallback;
  }

  @override
  State<AppDownloadCard> createState() => _AppDownloadCardState();
}

class _AppDownloadCardState extends State<AppDownloadCard> {
  String? _loadingKey;

  String _repoSlug(BuildContext context) {
    final raw = context.read<SettingsProvider>().settings.githubRepo.trim();
    return raw.isNotEmpty
        ? GitHubUpdateService.normalizeRepoSlug(raw)
        : AppConstants.defaultGitHubRepo;
  }

  Future<void> _download({
    required String key,
    required String assetName,
    required bool isWindowsExe,
    bool isWindowsZip = false,
  }) async {
    if (_loadingKey != null) return;
    setState(() => _loadingKey = key);
    try {
      final url = await AppDownloadCard.resolveAssetUrl(
        context,
        assetName: assetName,
        isWindowsExe: isWindowsExe,
        isWindowsZip: isWindowsZip,
      );
      final opened = await ExternalUrlLauncher.openUrl(url);
      if (!mounted) return;
      if (!opened) {
        await Clipboard.setData(ClipboardData(text: url));
        if (!mounted) return;
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('已複製下載連結，請貼到瀏覽器開啟下載')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loadingKey = null);
      }
    }
  }

  Future<void> _copyWindowsLink() async {
    final repo = _repoSlug(context);
    final url = AppConstants.latestReleaseAssetUrl(
      AppConstants.windowsSetupExeAssetName,
      repo,
    );
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('已複製 Windows 專用版 (.exe) 下載連結，可直接分享給其他人！')),
    );
  }

  Future<void> _openReleasesPage() async {
    final repo = _repoSlug(context);
    final url = AppConstants.latestReleasesPageUrl(repo);
    final opened = await ExternalUrlLauncher.openUrl(url);
    if (!mounted || opened) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('已複製 GitHub Releases 頁面連結')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final repo = _repoSlug(context);
    final windowsDirectUrl = AppConstants.latestReleaseAssetUrl(
      AppConstants.windowsSetupExeAssetName,
      repo,
    );

    return Container(
      key: const ValueKey('app_download_card'),
      padding: EdgeInsets.all(widget.compact ? 12 : 14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: colorScheme.primaryContainer,
                child: Icon(
                  Icons.desktop_windows_rounded,
                  size: 19,
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Windows 電腦專用版（.exe）與跨平台下載',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '電腦原生直連，免瀏覽器代理限制，徹底解決「漫畫櫃」與「嗶哩輕小說」讀取問題',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.35,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const ValueKey('download_windows_exe_btn'),
                onPressed: _loadingKey != null
                    ? null
                    : () => _download(
                          key: 'win_exe',
                          assetName: AppConstants.windowsSetupExeAssetName,
                          isWindowsExe: true,
                        ),
                icon: _loadingKey == 'win_exe'
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_rounded, size: 17),
                label: Text(
                  _loadingKey == 'win_exe'
                      ? '準備下載...'
                      : '下載 Windows 安裝檔 (.exe)',
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey('download_windows_zip_btn'),
                onPressed: _loadingKey != null
                    ? null
                    : () => _download(
                          key: 'win_zip',
                          assetName: AppConstants.windowsPortableZipAssetName,
                          isWindowsExe: false,
                          isWindowsZip: true,
                        ),
                icon: _loadingKey == 'win_zip'
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.folder_zip_outlined, size: 16),
                label: const Text('免安裝版 (.zip)'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('download_android_apk_btn'),
                onPressed: _loadingKey != null
                    ? null
                    : () => _download(
                          key: 'apk',
                          assetName: AppConstants.androidArm64ApkAssetName,
                          isWindowsExe: false,
                        ),
                icon: const Icon(Icons.android_rounded, size: 16),
                label: const Text('Android 版 (.apk)'),
              ),
              TextButton.icon(
                key: const ValueKey('copy_windows_exe_link_btn'),
                onPressed: _copyWindowsLink,
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: const Text('複製 Windows 下載連結'),
              ),
              TextButton.icon(
                onPressed: _openReleasesPage,
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: const Text('全部版本頁面'),
              ),
            ],
          ),
          if (!widget.compact) ...[
            const SizedBox(height: 8),
            SelectableText(
              windowsDirectUrl,
              style: TextStyle(
                fontSize: 11,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
