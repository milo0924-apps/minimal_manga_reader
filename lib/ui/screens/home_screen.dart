import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/notifications/bookshelf_update_notification_formatter.dart';
import '../../core/platform/external_url_launcher.dart';
import '../../core/platform/web_platform_info.dart';
import '../../models/reader_settings.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/sync_provider.dart';
import '../../providers/update_provider.dart';
import '../../services/background_update_service.dart';
import '../../services/github_update_service.dart';
import '../widgets/app_download_card.dart';
import '../widgets/update_dialog.dart';
import '../widgets/web_onboarding_dialog.dart';
import '../widgets/web_share_qr_card.dart';
import 'bookshelf_screen.dart';
import 'history_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'web_browser_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.checkUpdatesOnLaunch = true,
    this.hasTabHistoryNotifier,
  });

  final bool checkUpdatesOnLaunch;
  final ValueNotifier<bool>? hasTabHistoryNotifier;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  int _currentIndex = 0;
  final List<int> _tabHistory = <int>[];
  bool _startupBookshelfRefreshStarted = false;
  Timer? _periodicUpdateTimer;
  bool _scheduledBgEnabled = false;
  int _scheduledBgHours = 0;
  SettingsProvider? _settingsProviderRef;

  void _selectTab(int index) {
    if (index == _currentIndex) return;
    setState(() {
      _tabHistory.add(_currentIndex);
      if (_tabHistory.length > 16) {
        _tabHistory.removeAt(0);
      }
      _currentIndex = index;
    });
    widget.hasTabHistoryNotifier?.value = _tabHistory.isNotEmpty;
  }

  void _popTabHistory() {
    if (_tabHistory.isEmpty) return;
    setState(() {
      _currentIndex = _tabHistory.removeLast();
    });
    widget.hasTabHistoryNotifier?.value = _tabHistory.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _settingsProviderRef = context.read<SettingsProvider>();
      _settingsProviderRef?.addListener(_syncForegroundPeriodicTimer);
      final initialSettings = _settingsProviderRef!.settings;
      BackgroundUpdateService.registerInProcessHandler(
        _handleInProcessWorkManagerCheck,
      );
      unawaited(
        BackgroundUpdateService.syncSchedule(
          initialSettings,
          forceUpdate: false,
        ),
      );
      _syncForegroundPeriodicTimer();

      if (kIsWeb) {
        _maybeShowWebOnboarding();
      } else if (widget.checkUpdatesOnLaunch) {
        _checkUpdatesAtStartup();
      }
      if (widget.checkUpdatesOnLaunch) {
        unawaited(_autoRefreshBookshelf(isStartup: true));
      }
    });
  }

  @override
  void dispose() {
    BackgroundUpdateService.registerInProcessHandler(null);
    _periodicUpdateTimer?.cancel();
    _settingsProviderRef?.removeListener(_syncForegroundPeriodicTimer);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Invoked directly by Android `BookshelfUpdateWorker` when the app process
  /// is still alive in RAM (e.g. backgrounded/screen-off), preventing any Hive
  /// dual-isolate lock conflict while immediately updating the live UI.
  Future<void> _handleInProcessWorkManagerCheck({required bool isTest}) async {
    if (!mounted) return;
    final settings = context.read<SettingsProvider>().settings;
    if (!settings.backgroundUpdateCheckEnabled && !isTest) {
      await BackgroundUpdateService.recordRunResult(
        status: 'skipped_disabled',
        summary: '背景更新開關已關閉，略過本次排程',
      );
      return;
    }

    final bookshelf = context.read<BookshelfProvider>();
    final hits = await bookshelf.checkForUpdatesAcrossModes(
      modes: settings.effectiveBackgroundUpdateModes,
      silent: true,
      skipCompleted: true,
      maxItems: isTest ? 10 : null,
      maxWallTime: Duration(seconds: isTest ? 18 : 40),
      itemTimeout: Duration(seconds: isTest ? 6 : 7),
    );
    final summary = BackgroundUpdateService.formatRunSummary(
      checkedCount: bookshelf.lastRefreshCheckedCount,
      updatedCount: hits.length,
      failedCount: bookshelf.lastRefreshFailedCount,
      isTest: isTest,
    );

    var notified = false;
    if (hits.isNotEmpty) {
      notified = await BackgroundUpdateService.notifyHits(
        hits,
        preferTraditionalChinese: settings.preferTraditionalChinese,
      );
    } else if (isTest) {
      notified = await BackgroundUpdateService.showUpdateNotification(
        title: '極簡漫畫 · 背景排程實測成功',
        body: summary,
        count: 1,
        isTest: true,
      );
    }

    final status = hits.isNotEmpty
        ? (notified ? 'ok_notified' : 'ok_no_permission')
        : (isTest ? 'test_ok' : 'ok_no_update');
    await BackgroundUpdateService.recordRunResult(
      status: status,
      summary: (hits.isNotEmpty && !notified)
          ? '$summary（但系統通知權限未開啟）'
          : summary,
    );
  }

  void _syncForegroundPeriodicTimer() {
    if (!mounted) return;
    final settings = context.read<SettingsProvider>().settings;
    final enabled =
        widget.checkUpdatesOnLaunch && settings.backgroundUpdateCheckEnabled;
    final hours = settings.backgroundUpdateIntervalHours.clamp(1, 24);
    if (enabled == _scheduledBgEnabled && hours == _scheduledBgHours) {
      return;
    }
    _scheduledBgEnabled = enabled;
    _scheduledBgHours = hours;
    _periodicUpdateTimer?.cancel();
    _periodicUpdateTimer = null;
    if (!enabled) return;

    _periodicUpdateTimer = Timer.periodic(
      Duration(hours: hours),
      (_) => unawaited(_runPeriodicBookshelfNotificationCheck()),
    );
  }

  Future<void> _runPeriodicBookshelfNotificationCheck() async {
    if (!mounted) return;
    final settings = context.read<SettingsProvider>().settings;
    if (!settings.backgroundUpdateCheckEnabled) return;
    final bookshelf = context.read<BookshelfProvider>();
    final modes = settings.effectiveBackgroundUpdateModes;
    final hits = await bookshelf.checkForUpdatesAcrossModes(
      modes: modes,
      silent: true,
      minInterval: Duration(
        minutes: (settings.backgroundUpdateIntervalHours * 60 - 5).clamp(15, 1440),
      ),
    );
    if (!mounted || hits.isEmpty) return;

    await BackgroundUpdateService.notifyHits(
      hits,
      preferTraditionalChinese: settings.preferTraditionalChinese,
    );
    final payload = BookshelfUpdateNotificationFormatter.format(
      hits,
      preferTraditionalChinese: settings.preferTraditionalChinese,
    );
    if (!mounted || payload == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('${payload.title}：${payload.body}'),
        duration: const Duration(seconds: 5),
        action: _currentIndex != 0
            ? SnackBarAction(
                label: '查看書架',
                onPressed: () => _selectTab(0),
              )
            : null,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.checkUpdatesOnLaunch) {
      unawaited(
        _autoRefreshBookshelf(
          isStartup: false,
          minInterval: const Duration(minutes: 30),
        ),
      );
    }
  }

  Future<void> _autoRefreshBookshelf({
    required bool isStartup,
    Duration? minInterval,
  }) async {
    if (!mounted) return;
    if (isStartup && _startupBookshelfRefreshStarted) return;
    if (isStartup) _startupBookshelfRefreshStarted = true;

    final settingsProvider = context.read<SettingsProvider>();
    if (!settingsProvider.settings.autoRefreshBookshelfOnStartup) return;

    if (isStartup) {
      // Allow initial frame + optional startup cloud sync to settle briefly so
      // we check the merged bookshelf without competing for startup bandwidth.
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      final syncProvider = context.read<SyncProvider>();
      for (var i = 0; i < 10 && syncProvider.isSyncing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        if (!mounted) return;
      }
    }

    if (!mounted) return;
    final bookshelf = context.read<BookshelfProvider>();
    final mode = context.read<SettingsProvider>().contentMode;
    if (bookshelf.favoritesForMode(contentMode: mode).isEmpty) return;

    final updatedCount = await bookshelf.checkForUpdates(
      contentMode: mode,
      silent: true,
      minInterval: minInterval,
    );
    if (!mounted || updatedCount <= 0) return;

    final currentSettings = context.read<SettingsProvider>().settings;
    if (currentSettings.backgroundUpdateCheckEnabled &&
        bookshelf.lastUpdatedHits.isNotEmpty) {
      unawaited(
        BackgroundUpdateService.notifyHits(
          bookshelf.lastUpdatedHits,
          preferTraditionalChinese: currentSettings.preferTraditionalChinese,
        ),
      );
    }

    final msg = bookshelf.lastRefreshMessage;
    if (msg != null && msg.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(msg),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _maybeShowWebOnboarding() async {
    if (!mounted || !kIsWeb) return;
    if (WebPlatformInfo.isStandalonePwa) return;
    final settings = context.read<SettingsProvider>().settings;
    if (settings.hasSeenWebOnboarding) return;
    await showWebOnboardingDialog(context);
  }

  Future<void> _checkUpdatesAtStartup() async {
    // Web/PWA version updates automatically via Vercel deployments (no APK needed).
    if (!mounted || kIsWeb) return;
    final settingsProvider = context.read<SettingsProvider>();
    final settings = settingsProvider.settings;
    if (!settings.autoCheckUpdateOnStartup) return;

    final updateProvider = context.read<UpdateProvider>();
    final info = await updateProvider.checkForUpdates(
      repoSlug: settings.githubRepo,
      token: settings.githubToken,
      isStartup: true,
    );

    if (!mounted || info == null || !info.hasUpdate) return;
    if (settings.ignoredUpdateVersion == info.latestVersion) return;

    await _showUpdateDialog(info);
  }

  Future<void> _openDownloadUrl(String url) async {
    final launched = await ExternalUrlLauncher.openUrl(url);
    if (launched || !mounted) return;
    // Fallback: open inside built-in WebBrowserScreen and copy link.
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WebBrowserScreen(initialUrl: url),
      ),
    );
  }

  Future<void> _showUpdateDialog(AppUpdateInfo info) async {
    await showInAppUpdateDialog(
      context: context,
      info: info,
      onFallbackOpenUrl: _openDownloadUrl,
      showIgnoreOption: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final contentMode = context.watch<SettingsProvider>().contentMode;
    final hasUpdate = context.watch<UpdateProvider>().hasUpdate;

    final bookshelfIcon = switch (contentMode) {
      AppContentMode.novel => Icons.auto_stories_outlined,
      AppContentMode.anime => Icons.live_tv_outlined,
      AppContentMode.darkManga => Icons.dark_mode_outlined,
      AppContentMode.manga => Icons.bookmarks_outlined,
    };
    final bookshelfSelectedIcon = switch (contentMode) {
      AppContentMode.novel => Icons.auto_stories_rounded,
      AppContentMode.anime => Icons.live_tv_rounded,
      AppContentMode.darkManga => Icons.dark_mode_rounded,
      AppContentMode.manga => Icons.bookmarks_rounded,
    };
    final bookshelfLabel = switch (contentMode) {
      AppContentMode.novel => '小說書架',
      AppContentMode.anime => '動畫書架',
      AppContentMode.darkManga => '暗黑書架',
      AppContentMode.manga => '書架',
    };
    final historyLabel = switch (contentMode) {
      AppContentMode.novel => '小說歷史',
      AppContentMode.anime => '動畫歷史',
      AppContentMode.darkManga => '暗黑歷史',
      AppContentMode.manga => '歷史',
    };
    final searchLabel = switch (contentMode) {
      AppContentMode.novel => '搜小說',
      AppContentMode.anime => '搜動畫',
      AppContentMode.darkManga => '搜暗黑',
      AppContentMode.manga => '搜尋',
    };

    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktopLayout = screenWidth >= 900;
    final isWideDesktop = screenWidth >= 1180;

    final bodyStack = IndexedStack(
      index: _currentIndex,
      children: [
        const BookshelfScreen(),
        const HistoryScreen(),
        SearchScreen(isActive: _currentIndex == 2),
        const SettingsScreen(),
      ],
    );

    if (isDesktopLayout) {
      final colorScheme = Theme.of(context).colorScheme;
      return PopScope(
        canPop: _tabHistory.isEmpty,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _popTabHistory();
        },
        child: Scaffold(
          body: Row(
            children: [
              NavigationRail(
                key: const ValueKey('desktop_navigation_rail'),
                extended: isWideDesktop,
                selectedIndex: _currentIndex,
                onDestinationSelected: _selectTab,
              leading: Padding(
                padding: EdgeInsets.fromLTRB(
                  isWideDesktop ? 16 : 8,
                  14,
                  isWideDesktop ? 16 : 8,
                  16,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: colorScheme.primaryContainer,
                      child: Icon(
                        Icons.auto_stories_rounded,
                        size: 18,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                    if (isWideDesktop) ...[
                      const SizedBox(width: 10),
                      const Text(
                        AppConstants.appName,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              trailing: Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (kIsWeb) ...[
                          isWideDesktop
                              ? FilledButton.tonalIcon(
                                  key: const ValueKey(
                                    'desktop_rail_download_windows_btn',
                                  ),
                                  onPressed: () async {
                                    final url =
                                        await AppDownloadCard.resolveAssetUrl(
                                      context,
                                      assetName: AppConstants
                                          .windowsSetupExeAssetName,
                                      isWindowsExe: true,
                                    );
                                    await ExternalUrlLauncher.openUrl(url);
                                  },
                                  icon: const Icon(
                                    Icons.desktop_windows_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('下載 Windows 版'),
                                )
                              : IconButton(
                                  key: const ValueKey(
                                    'desktop_rail_download_windows_btn',
                                  ),
                                  tooltip: '下載 Windows 專用版 (.exe)',
                                  onPressed: () async {
                                    final url =
                                        await AppDownloadCard.resolveAssetUrl(
                                      context,
                                      assetName: AppConstants
                                          .windowsSetupExeAssetName,
                                      isWindowsExe: true,
                                    );
                                    await ExternalUrlLauncher.openUrl(url);
                                  },
                                  icon: const Icon(
                                    Icons.desktop_windows_rounded,
                                  ),
                                ),
                          const SizedBox(height: 8),
                        ],
                        isWideDesktop
                            ? OutlinedButton.icon(
                                onPressed: () =>
                                    WebShareQrCard.showFullScreenQrDialog(
                                  context,
                                ),
                                icon: const Icon(
                                  Icons.qr_code_2_rounded,
                                  size: 18,
                                ),
                                label: const Text('手機掃碼開啟'),
                              )
                            : IconButton(
                                tooltip: '顯示網頁版 QR Code（手機掃碼開啟）',
                                onPressed: () =>
                                    WebShareQrCard.showFullScreenQrDialog(
                                  context,
                                ),
                                icon: const Icon(Icons.qr_code_2_rounded),
                              ),
                      ],
                    ),
                  ),
                ),
              ),
              destinations: [
                NavigationRailDestination(
                  icon: Icon(bookshelfIcon),
                  selectedIcon: Icon(bookshelfSelectedIcon),
                  label: Text(bookshelfLabel),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.history_outlined),
                  selectedIcon: const Icon(Icons.history_rounded),
                  label: Text(historyLabel),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.search_outlined),
                  selectedIcon: const Icon(Icons.search_rounded),
                  label: Text(searchLabel),
                ),
                NavigationRailDestination(
                  icon: Badge(
                    isLabelVisible: hasUpdate,
                    child: const Icon(Icons.tune_outlined),
                  ),
                  selectedIcon: Badge(
                    isLabelVisible: hasUpdate,
                    child: const Icon(Icons.tune_rounded),
                  ),
                  label: const Text('設定'),
                ),
              ],
            ),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(child: bodyStack),
          ],
        ),
        ),
      );
    }

    return PopScope(
      canPop: _tabHistory.isEmpty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _popTabHistory();
      },
      child: Scaffold(
        body: bodyStack,
        bottomNavigationBar: NavigationBar(
          selectedIndex: _currentIndex,
          onDestinationSelected: _selectTab,
        destinations: [
          NavigationDestination(
            icon: Icon(bookshelfIcon),
            selectedIcon: Icon(bookshelfSelectedIcon),
            label: bookshelfLabel,
          ),
          NavigationDestination(
            icon: const Icon(Icons.history_outlined),
            selectedIcon: const Icon(Icons.history_rounded),
            label: historyLabel,
          ),
          NavigationDestination(
            icon: const Icon(Icons.search_outlined),
            selectedIcon: const Icon(Icons.search_rounded),
            label: searchLabel,
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: hasUpdate,
              child: const Icon(Icons.tune_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: hasUpdate,
              child: const Icon(Icons.tune_rounded),
            ),
            label: '設定',
          ),
        ],
      ),
      ),
    );
  }
}
