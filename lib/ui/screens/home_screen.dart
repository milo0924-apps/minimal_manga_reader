import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/platform/external_url_launcher.dart';
import '../../models/reader_settings.dart';
import '../../providers/settings_provider.dart';
import '../../providers/update_provider.dart';
import '../../services/github_update_service.dart';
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
  });

  final bool checkUpdatesOnLaunch;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    if (widget.checkUpdatesOnLaunch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkUpdatesAtStartup();
      });
    }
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
    final colorScheme = Theme.of(context).colorScheme;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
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
                  Text(
                    '最新版本：${info.latestVersion}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.primary,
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
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              context
                  .read<SettingsProvider>()
                  .setIgnoredUpdateVersion(info.latestVersion);
              Navigator.of(ctx).pop();
            },
            child: const Text('略過此版本'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('稍後提醒'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(ctx).pop();
              _openDownloadUrl(info.bestDownloadUrl);
            },
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('前往下載'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final contentMode = context.watch<SettingsProvider>().contentMode;
    final hasUpdate = context.watch<UpdateProvider>().hasUpdate;

    final bookshelfIcon = switch (contentMode) {
      AppContentMode.novel => Icons.auto_stories_outlined,
      AppContentMode.darkManga => Icons.dark_mode_outlined,
      AppContentMode.manga => Icons.bookmarks_outlined,
    };
    final bookshelfSelectedIcon = switch (contentMode) {
      AppContentMode.novel => Icons.auto_stories_rounded,
      AppContentMode.darkManga => Icons.dark_mode_rounded,
      AppContentMode.manga => Icons.bookmarks_rounded,
    };
    final bookshelfLabel = switch (contentMode) {
      AppContentMode.novel => '小說書架',
      AppContentMode.darkManga => '暗黑書架',
      AppContentMode.manga => '書架',
    };
    final historyLabel = switch (contentMode) {
      AppContentMode.novel => '小說歷史',
      AppContentMode.darkManga => '暗黑歷史',
      AppContentMode.manga => '歷史',
    };
    final searchLabel = switch (contentMode) {
      AppContentMode.novel => '搜小說',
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
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              key: const ValueKey('desktop_navigation_rail'),
              extended: isWideDesktop,
              selectedIndex: _currentIndex,
              onDestinationSelected: (index) {
                setState(() => _currentIndex = index);
              },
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
                    child: isWideDesktop
                        ? OutlinedButton.icon(
                            onPressed: () =>
                                WebShareQrCard.showFullScreenQrDialog(context),
                            icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                            label: const Text('手機掃碼開啟'),
                          )
                        : IconButton(
                            tooltip: '顯示網頁版 QR Code（手機掃碼開啟）',
                            onPressed: () =>
                                WebShareQrCard.showFullScreenQrDialog(context),
                            icon: const Icon(Icons.qr_code_2_rounded),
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
      );
    }

    return Scaffold(
      body: bodyStack,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          setState(() => _currentIndex = index);
        },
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
    );
  }
}
