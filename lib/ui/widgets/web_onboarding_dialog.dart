import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/platform/external_url_launcher.dart';
import '../../core/platform/web_platform_info.dart';
import '../../providers/settings_provider.dart';
import '../../services/github_update_service.dart';
import '../screens/user_guide_screen.dart';

/// Displays the first-visit Web onboarding dialog tailored to the user's device:
/// - Apple iOS/iPadOS: recommends Safari + button to open the "加入主畫面" tutorial.
/// - Android mobile: recommends native APK + 1-click APK download button.
/// - Desktop/Other: shows both tips + real 1-click PWA install button when supported.
Future<void> showWebOnboardingDialog(
  BuildContext context, {
  WebClientPlatform? overridePlatform,
  bool? overrideCanPromptPwaInstall,
  Future<String> Function()? resolveApkUrl,
}) async {
  final platform = overridePlatform ?? WebPlatformInfo.detectPlatform();
  final canInstallPwa =
      overrideCanPromptPwaInstall ?? WebPlatformInfo.canPromptPwaInstall;

  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _WebOnboardingDialog(
      platform: platform,
      canInstallPwa: canInstallPwa,
      resolveApkUrl: resolveApkUrl,
    ),
  );
}

class _WebOnboardingDialog extends StatefulWidget {
  const _WebOnboardingDialog({
    required this.platform,
    required this.canInstallPwa,
    this.resolveApkUrl,
  });

  final WebClientPlatform platform;
  final bool canInstallPwa;
  final Future<String> Function()? resolveApkUrl;

  @override
  State<_WebOnboardingDialog> createState() => _WebOnboardingDialogState();
}

class _WebOnboardingDialogState extends State<_WebOnboardingDialog> {
  bool _isResolvingApk = false;
  bool _isResolvingWindows = false;
  bool _isTriggeringPwa = false;

  Future<String> _defaultResolveWindowsUrl() async {
    final settings = context.read<SettingsProvider>().settings;
    final repo = settings.githubRepo.trim().isNotEmpty
        ? GitHubUpdateService.normalizeRepoSlug(settings.githubRepo)
        : AppConstants.defaultGitHubRepo;
    final directFallback = AppConstants.latestReleaseAssetUrl(
      AppConstants.windowsSetupExeAssetName,
      repo,
    );
    try {
      final info = await GitHubUpdateService().checkLatestVersion(
        repoSlug: repo,
        token: settings.githubToken,
      );
      if (info.bestWindowsDownloadUrl.isNotEmpty) {
        return info.bestWindowsDownloadUrl;
      }
    } catch (_) {}
    return directFallback;
  }

  Future<void> _handleDownloadWindows() async {
    if (_isResolvingWindows) return;
    setState(() => _isResolvingWindows = true);
    try {
      final url = await _defaultResolveWindowsUrl();
      await ExternalUrlLauncher.openUrl(url);
      if (!mounted) return;
      await context.read<SettingsProvider>().setHasSeenWebOnboarding(true);
      if (!mounted) return;
      Navigator.of(context).pop();
    } finally {
      if (mounted) {
        setState(() => _isResolvingWindows = false);
      }
    }
  }

  Future<String> _defaultResolveApkUrl() async {
    final settings = context.read<SettingsProvider>().settings;
    final repo = settings.githubRepo.trim().isNotEmpty
        ? settings.githubRepo.trim()
        : AppConstants.defaultGitHubRepo;
    final fallbackUrl = 'https://github.com/$repo/releases/latest';
    try {
      final service = GitHubUpdateService();
      final info = await service.checkLatestVersion(
        repoSlug: repo,
        token: settings.githubToken,
      );
      if (info.bestDownloadUrl.isNotEmpty) {
        return info.bestDownloadUrl;
      }
    } catch (_) {
      // Fall back to GitHub Releases page if API rate-limited or offline.
    }
    return fallbackUrl;
  }

  Future<void> _handleDownloadApk() async {
    if (_isResolvingApk) return;
    setState(() => _isResolvingApk = true);
    try {
      final url = await (widget.resolveApkUrl ?? _defaultResolveApkUrl)();
      await ExternalUrlLauncher.openUrl(url);
      if (!mounted) return;
      await context.read<SettingsProvider>().setHasSeenWebOnboarding(true);
      if (!mounted) return;
      Navigator.of(context).pop();
    } finally {
      if (mounted) {
        setState(() => _isResolvingApk = false);
      }
    }
  }

  Future<void> _handleTriggerPwa() async {
    if (_isTriggeringPwa) return;
    setState(() => _isTriggeringPwa = true);
    try {
      final accepted = await WebPlatformInfo.triggerPwaInstall();
      if (!mounted) return;
      await context.read<SettingsProvider>().setHasSeenWebOnboarding(true);
      if (!mounted) return;
      Navigator.of(context).pop();
      if (accepted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('已開始將極簡漫畫加入主畫面！')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isTriggeringPwa = false);
      }
    }
  }

  Future<void> _handleOpenGuide() async {
    await context.read<SettingsProvider>().setHasSeenWebOnboarding(true);
    if (!mounted) return;
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => const UserGuideScreen(),
      ),
    );
  }

  Future<void> _handleDismiss() async {
    await context.read<SettingsProvider>().setHasSeenWebOnboarding(true);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isApple = widget.platform == WebClientPlatform.iosSafari ||
        widget.platform == WebClientPlatform.iosOtherBrowser;
    final isNonSafariApple =
        widget.platform == WebClientPlatform.iosOtherBrowser;
    final isAndroid = widget.platform == WebClientPlatform.android;

    return AlertDialog(
      key: const ValueKey('web_onboarding_dialog'),
      icon: Icon(
        isApple
            ? Icons.phone_iphone_rounded
            : (isAndroid
                ? Icons.android_rounded
                : Icons.install_mobile_rounded),
        size: 36,
        color: colorScheme.primary,
      ),
      title: Text(
        isApple
            ? 'Apple 裝置使用建議'
            : (isAndroid ? 'Android 建議安裝 APK' : '歡迎使用極簡漫畫網頁版'),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (isApple) ...[
                const Text(
                  '建議使用 Apple 內建的「Safari 瀏覽器」開啟本網站，並透過底部「分享 → 加入主畫面」，即可轉成全螢幕獨立 App 使用！',
                  style: TextStyle(fontSize: 13.5, height: 1.45),
                ),
                if (isNonSafariApple) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.amber.withAlpha(32),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.amber.withAlpha(110)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '偵測到目前可能不是 Safari，請先複製網址改用 Safari 開啟：',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 6),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                              const ClipboardData(text: AppConstants.webAppUrl),
                            );
                            if (!context.mounted) return;
                            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                              const SnackBar(content: Text('已複製網址，請貼到 Safari 開啟')),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 15),
                          label: const Text('複製網址'),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  '註：受 Apple iOS 系統限制，網頁無法一鍵自動建立桌面圖示，點擊下方按鈕可查看 3 步驟圖文教學。',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ] else if (isAndroid) ...[
                const Text(
                  '偵測到您正在使用 Android 手機／平板，強烈建議直接安裝原生 Android APK，享受更流暢的翻頁手感、離線章節下載與內建網頁閱讀模式！',
                  style: TextStyle(fontSize: 13.5, height: 1.45),
                ),
                const SizedBox(height: 10),
                Text(
                  '點擊下方「一鍵下載安裝 APK」將直接下載最新版的安裝檔。',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ] else ...[
                const Text(
                  '跨裝置最佳使用方式：',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                const Text(
                  '• Windows 電腦：建議下載「Windows 專用版 (.exe)」，免瀏覽器代理限制，徹底解決漫畫櫃無法讀取問題！\n'
                  '• Apple iPhone / iPad：建議使用 Safari 開啟並「加入主畫面」轉成獨立 App。\n'
                  '• Android 手機 / 平板：建議直接下載安裝原生 APK，體驗最完整。',
                  style: TextStyle(fontSize: 13, height: 1.5),
                ),
                if (widget.canInstallPwa) ...[
                  const SizedBox(height: 10),
                  FilledButton.tonalIcon(
                    key: const ValueKey('web_onboarding_pwa_install_btn'),
                    onPressed: _isTriggeringPwa ? null : _handleTriggerPwa,
                    icon: const Icon(Icons.add_to_home_screen_rounded, size: 18),
                    label: const Text('一鍵加入主畫面（安裝 App）'),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('web_onboarding_dismiss_btn'),
          onPressed: _handleDismiss,
          child: const Text('先繼續瀏覽'),
        ),
        if (isApple)
          FilledButton.icon(
            key: const ValueKey('web_onboarding_guide_btn'),
            onPressed: _handleOpenGuide,
            icon: const Icon(Icons.menu_book_rounded, size: 18),
            label: const Text('查看加入主畫面教學'),
          )
        else if (isAndroid)
          FilledButton.icon(
            key: const ValueKey('web_onboarding_android_apk_btn'),
            onPressed: _isResolvingApk ? null : _handleDownloadApk,
            icon: _isResolvingApk
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_rounded, size: 18),
            label: Text(_isResolvingApk ? '準備下載中...' : '一鍵下載安裝 APK'),
          )
        else ...[
          OutlinedButton.icon(
            key: const ValueKey('web_onboarding_guide_btn'),
            onPressed: _handleOpenGuide,
            icon: const Icon(Icons.menu_book_rounded, size: 16),
            label: const Text('使用說明'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('web_onboarding_android_apk_btn'),
            onPressed: _isResolvingApk ? null : _handleDownloadApk,
            icon: const Icon(Icons.android_rounded, size: 18),
            label: const Text('Android APK'),
          ),
          FilledButton.icon(
            key: const ValueKey('web_onboarding_windows_exe_btn'),
            onPressed: _isResolvingWindows ? null : _handleDownloadWindows,
            icon: _isResolvingWindows
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.desktop_windows_rounded, size: 17),
            label: Text(
              _isResolvingWindows ? '準備下載...' : '下載 Windows 版 (.exe)',
            ),
          ),
        ],
      ],
    );
  }
}
