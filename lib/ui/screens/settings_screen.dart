import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/platform/apk_installer.dart';
import '../../core/platform/external_url_launcher.dart';
import '../widgets/update_dialog.dart';
import '../../models/reader_settings.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/download_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/sync_provider.dart';
import '../../providers/update_provider.dart';
import '../widgets/app_download_card.dart';
import '../widgets/background_update_settings_card.dart';
import '../widgets/pill_chip.dart';
import '../widgets/scroll_to_top_fab.dart';
import '../widgets/web_share_qr_card.dart';
import 'user_guide_screen.dart';
import 'web_browser_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final ScrollController _scrollController = ScrollController();
  late final TextEditingController _baseUrlController;
  late final TextEditingController _githubRepoController;
  late final TextEditingController _githubTokenController;
  String? _syncedSourceId;
  bool _obscureToken = true;

  @override
  void initState() {
    super.initState();
    final provider = context.read<SettingsProvider>();
    _syncedSourceId = provider.activeSource.id;
    _baseUrlController = TextEditingController(
      text: provider.settings.sourceBaseUrl,
    );
    _githubRepoController = TextEditingController(
      text: provider.settings.githubRepo,
    );
    _githubTokenController = TextEditingController(
      text: provider.settings.githubToken,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _baseUrlController.dispose();
    _githubRepoController.dispose();
    _githubTokenController.dispose();
    super.dispose();
  }

  Future<void> _saveGitHubAndCheck() async {
    final settingsProvider = context.read<SettingsProvider>();
    final updateProvider = context.read<UpdateProvider>();
    await settingsProvider.setGitHubConfig(
      repo: _githubRepoController.text.trim(),
      token: _githubTokenController.text.trim(),
    );
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    final info = await updateProvider.checkForUpdates(
      repoSlug: settingsProvider.settings.githubRepo,
      token: settingsProvider.settings.githubToken,
    );
    if (!mounted) return;
    if (info != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            info.hasUpdate
                ? '發現新版本 ${info.latestVersion}！'
                : '目前已是最新版本（${info.currentVersion}）',
          ),
        ),
      );
    } else if (updateProvider.errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(updateProvider.errorMessage!)),
      );
    }
  }

  Future<void> _openExternalOrWeb(String url) async {
    final opened = await ExternalUrlLauncher.openUrl(url);
    if (opened || !mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WebBrowserScreen(initialUrl: url),
      ),
    );
  }

  Future<void> _saveBaseUrl() async {
    final value = _baseUrlController.text.trim();
    final uri = Uri.tryParse(value);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('請輸入有效的 http:// 或 https:// 網域網址')),
      );
      return;
    }
    await context.read<SettingsProvider>().updateSourceBaseUrl(value);
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('資料來源網域（Base URL）已更新')),
    );
  }

  String _formatSyncTime(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Future<void> _handleGoogleSignIn() async {
    final syncProvider = context.read<SyncProvider>();
    final ok = await syncProvider.signInWithGoogle();
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(syncProvider.statusMessage ?? '已登入 Google 帳號並完成同步'),
        ),
      );
    } else if (syncProvider.errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(syncProvider.errorMessage!)),
      );
    }
  }

  Future<void> _handleManualSync() async {
    final syncProvider = context.read<SyncProvider>();
    final ok = await syncProvider.syncNow(silent: false);
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(syncProvider.statusMessage ?? '已完成雲端雙向同步'),
        ),
      );
    } else if (syncProvider.errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(syncProvider.errorMessage!)),
      );
    }
  }

  Future<void> _handleGoogleSignOut() async {
    await context.read<SyncProvider>().signOut();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已登出 Google 帳號（本機書架與紀錄仍會保留）')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsProvider = context.watch<SettingsProvider>();
    final downloadProvider = context.watch<DownloadProvider>();
    final updateProvider = context.watch<UpdateProvider>();
    final syncProvider = context.watch<SyncProvider>();
    final settings = settingsProvider.settings;
    final colorScheme = Theme.of(context).colorScheme;

    // Keep text field synced whenever activeSource changes (e.g. switched from SearchScreen).
    if (_syncedSourceId != settingsProvider.activeSource.id) {
      _syncedSourceId = settingsProvider.activeSource.id;
      _baseUrlController.text = settings.sourceBaseUrl;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      floatingActionButton: ScrollToTopFab(
        controller: _scrollController,
        buttonKey: const ValueKey('settings_scroll_to_top_fab'),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: [
              // =================================================================
              // 1. 最常用：跨裝置雲端同步（Google 帳號）
              // =================================================================
              _buildCloudSyncSection(syncProvider, colorScheme),
              const SizedBox(height: 12),

              // =================================================================
              // 2. 新手與跨平台必看：使用說明與教學頁面入口 ＋ 網頁版 QR Code 分享
              // =================================================================
              _buildUserGuideBanner(context, colorScheme),
              const SizedBox(height: 10),
              const WebShareQrCard(),
              const SizedBox(height: 10),
              const AppDownloadCard(),
              const Divider(height: 28),

          // =================================================================
          // 3. 日常常用功能：閱讀器體驗與顯示設定
          // =================================================================
          _buildReadingSection(settingsProvider, settings, colorScheme),
          const Divider(height: 28),

          // =================================================================
          // 4. 外觀主題 & 輕小說閱讀設定
          // =================================================================
          _buildAppearanceAndNovelSection(
            settingsProvider,
            settings,
            colorScheme,
          ),
          const Divider(height: 28),

          // =================================================================
          // 5. 版本資訊與 GitHub 更新（常態檢查）
          // =================================================================
          _buildVersionUpdateSection(
            settingsProvider,
            updateProvider,
            settings,
            colorScheme,
          ),
          const Divider(height: 28),

          // =================================================================
          // 6. 意見回饋、聯絡作者與免責聲明
          // =================================================================
          _buildContactDisclaimerSection(context, colorScheme),
          const Divider(height: 28),

          // =================================================================
          // 7. 低頻／維護功能（置於最下方，減少干擾）
          // =================================================================
          const _SectionHeader(title: '空間清理與進階維護'),
          const SizedBox(height: 8),
          _buildStorageCacheSection(context, downloadProvider, colorScheme),
          const SizedBox(height: 8),
          _buildBackupExpansion(context, settings, colorScheme),
          const SizedBox(height: 8),
          _buildGitHubAdvancedExpansion(settings, colorScheme),
              const SizedBox(height: 8),
              _buildSourcesExpansion(settingsProvider, settings, colorScheme),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCloudSyncSection(
    SyncProvider syncProvider,
    ColorScheme colorScheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: '跨裝置雲端同步（Google 帳號）'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: syncProvider.isSignedIn
                  ? colorScheme.primary.withValues(alpha: 0.6)
                  : colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (syncProvider.isSignedIn && syncProvider.user != null) ...[
                Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: colorScheme.primaryContainer,
                      child: Text(
                        (syncProvider.user!.displayName?.isNotEmpty == true
                                ? syncProvider.user!.displayName![0]
                                : (syncProvider.user!.email.isNotEmpty
                                    ? syncProvider.user!.email[0]
                                    : 'G'))
                            .toUpperCase(),
                        style: TextStyle(
                          color: colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            syncProvider.user!.displayName?.isNotEmpty == true
                                ? syncProvider.user!.displayName!
                                : 'Google 帳號已連線',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (syncProvider.user!.email.isNotEmpty)
                            Text(
                              syncProvider.user!.email,
                              style: TextStyle(
                                fontSize: 12,
                                color: colorScheme.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.green.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '自動同步中',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.green.shade700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (syncProvider.isSyncing)
                  const Row(
                    children: [
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      Text(
                        '正在與雲端雙向合併書架與閱讀進度...',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  )
                else
                  Text(
                    syncProvider.statusMessage ??
                        (syncProvider.lastSyncedAt != null
                            ? '上次同步時間：${_formatSyncTime(syncProvider.lastSyncedAt!)}'
                            : '變更書架或閱讀進度時，系統會自動背景同步至雲端。'),
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                if (syncProvider.errorMessage != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    syncProvider.errorMessage!,
                    style: TextStyle(fontSize: 12, color: colorScheme.error),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed:
                          syncProvider.isSyncing ? null : _handleManualSync,
                      icon: const Icon(Icons.cloud_sync_rounded, size: 18),
                      label: const Text('立即同步'),
                    ),
                    OutlinedButton.icon(
                      onPressed:
                          syncProvider.isSyncing ? null : _handleGoogleSignOut,
                      icon: const Icon(Icons.logout_rounded, size: 16),
                      label: const Text('登出帳號'),
                    ),
                  ],
                ),
              ] else ...[
                Row(
                  children: [
                    Icon(
                      Icons.cloud_sync_outlined,
                      size: 20,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '跨裝置自動同步書架與閱讀紀錄',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '在 Android 手機、Windows 電腦版與 iPad／iPhone 網頁版登入同一個 Google 帳號，即可自動雙向同步收藏書架、閱讀進度與來源設定（每台裝置將保留各自的閱讀體驗、顯示與外觀主題設定）；各帳號資料彼此完全隔離。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                if (syncProvider.errorMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    syncProvider.errorMessage!,
                    style: TextStyle(fontSize: 12, color: colorScheme.error),
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed:
                      (!syncProvider.isAvailable || syncProvider.isSigningIn)
                          ? null
                          : _handleGoogleSignIn,
                  icon: syncProvider.isSigningIn
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.login_rounded, size: 18),
                  label: Text(
                    syncProvider.isSigningIn
                        ? '正在開啟 Google 登入...'
                        : (syncProvider.isAvailable
                            ? '使用 Google 帳號登入並同步'
                            : '目前環境未啟用雲端同步'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUserGuideBanner(BuildContext context, ColorScheme colorScheme) {
    return Material(
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.outlineVariant),
      ),
      child: InkWell(
        key: const ValueKey('settings_user_guide_tile'),
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const UserGuideScreen(),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: colorScheme.primaryContainer,
                child: Icon(
                  Icons.menu_book_rounded,
                  size: 19,
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '使用說明與教學',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'iOS 網頁版加入主畫面當 App、網頁模式提取教學與閱讀手勢',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReadingSection(
    SettingsProvider settingsProvider,
    ReaderSettings settings,
    ColorScheme colorScheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: '閱讀體驗與顯示設定'),
        const SizedBox(height: 10),
        const Text(
          '預設漫畫閱讀模式（皆支援雙指縮放）',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            PillChip(
              label: '條漫模式',
              leadingIcon: Icons.view_day_outlined,
              selected: settings.readingMode == ReadingMode.webtoon,
              showCheckmark: true,
              fontSize: 13,
              horizontalPadding: 14,
              verticalPadding: 8,
              onTap: () => settingsProvider.setReadingMode(ReadingMode.webtoon),
            ),
            PillChip(
              label: '日漫模式',
              leadingIcon: Icons.menu_book_outlined,
              selected: settings.readingMode == ReadingMode.manga,
              showCheckmark: true,
              fontSize: 13,
              horizontalPadding: 14,
              verticalPadding: 8,
              onTap: () => settingsProvider.setReadingMode(ReadingMode.manga),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          key: const ValueKey('settings_traditional_chinese_switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('全站文字優先顯示繁體中文（一鍵簡繁轉換）'),
          subtitle: Text(
            settings.preferTraditionalChinese
                ? '目前：繁體中文（自動轉換書名、章節與輕小說內文）'
                : '目前：簡體中文（點此可一鍵轉回繁體中文）',
          ),
          value: settings.preferTraditionalChinese,
          onChanged: settingsProvider.setPreferTraditionalChinese,
        ),
        SwitchListTile(
          key: const ValueKey('settings_auto_reading_mode_switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('自動切換條漫／日漫（實驗性）'),
          subtitle: const Text(
            '預設以手動切換為主。此自動功能仍未完善，開啟後會依來源、標籤與內頁圖片長寬比推測，部分裁切式條漫仍可能判斷失準。',
          ),
          value: settings.autoSwitchReadingMode,
          onChanged: settingsProvider.setAutoSwitchReadingMode,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('日漫模式由右向左翻頁 (RTL)'),
          subtitle: const Text('關閉時改為由左向右翻頁'),
          value: settings.rightToLeft,
          onChanged: settingsProvider.setRightToLeft,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('日漫模式雙頁跨頁顯示（摺疊機／平板推薦）'),
          subtitle: const Text('展開大螢幕時同時顯示左右兩頁，宛如翻閱實體單行本'),
          value: settings.doublePageSpread,
          onChanged: settingsProvider.setDoublePageSpread,
        ),
        SwitchListTile(
          key: const ValueKey('settings_double_tap_zoom_switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('雙擊畫面快速放大'),
          subtitle: const Text('關閉後可避免快速點擊翻頁時誤觸放大（雙指縮放仍可使用）'),
          value: settings.enableDoubleTapZoom,
          onChanged: settingsProvider.setEnableDoubleTapZoom,
        ),
        if (settings.enableDoubleTapZoom) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              const Text(
                '雙擊放大倍率',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              Text(
                '${settings.doubleTapZoomScale.toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '')}x',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in const [1.5, 2.0, 2.5, 3.0])
                PillChip(
                  label: '${preset.toStringAsFixed(1)}x',
                  selected: (settings.doubleTapZoomScale - preset).abs() < 0.05,
                  showCheckmark: true,
                  fontSize: 12.5,
                  horizontalPadding: 12,
                  verticalPadding: 6,
                  onTap: () => settingsProvider.setDoubleTapZoomScale(preset),
                ),
            ],
          ),
          Row(
            children: [
              const Text('1.25x', style: TextStyle(fontSize: 11)),
              Expanded(
                child: Slider(
                  key: const ValueKey('settings_double_tap_zoom_slider'),
                  value: settings.doubleTapZoomScale.clamp(1.25, 4.0),
                  min: 1.25,
                  max: 4.0,
                  divisions: 11,
                  label:
                      '${settings.doubleTapZoomScale.toStringAsFixed(2).replaceAll(RegExp(r'\.?0+$'), '')}x',
                  onChanged: settingsProvider.setDoubleTapZoomScale,
                ),
              ),
              const Text('4.0x', style: TextStyle(fontSize: 11)),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            const Text(
              '預先載入後面頁數',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 8),
            Text(
              settings.prefetchAheadCount == 0
                  ? '已關閉'
                  : '後 ${settings.prefetchAheadCount} 頁',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: colorScheme.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '閱讀時按順序在背景預載後續頁面（限流並發避免搶佔目前頁網速），翻頁與條漫捲動更流暢',
          style: TextStyle(
            fontSize: 12,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          key: const ValueKey('settings_prefetch_count_chips'),
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final count in const [0, 3, 6, 10, 15, 20])
              PillChip(
                label: count == 0 ? '關閉' : '$count 頁',
                selected: settings.prefetchAheadCount == count,
                showCheckmark: true,
                fontSize: 12.5,
                horizontalPadding: 12,
                verticalPadding: 6,
                onTap: () => settingsProvider.setPrefetchAheadCount(count),
              ),
          ],
        ),
        SwitchListTile(
          key: const ValueKey('settings_prefetch_next_chapter_switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('自動預載下一話'),
          subtitle: const Text('讀到本章倒數 5 頁時先載入下一話目錄與前 3 頁，換話零等待'),
          value: settings.prefetchNextChapter,
          onChanged: settingsProvider.setPrefetchNextChapter,
        ),
        SwitchListTile(
          key: const ValueKey('settings_auto_refresh_bookshelf_switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('開啟 App 時自動檢查書架更新'),
          subtitle: const Text('啟動或返回 App 時於背景平行檢查收藏作品是否有新章節'),
          value: settings.autoRefreshBookshelfOnStartup,
          onChanged: settingsProvider.setAutoRefreshBookshelfOnStartup,
        ),
        const SizedBox(height: 6),
        const BackgroundUpdateSettingsCard(),
        const SizedBox(height: 6),
        SwitchListTile(
          key: const ValueKey('settings_hide_dark_manga_switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('隱藏暗黑漫書架'),
          subtitle: const Text('開啟後將隱藏書架頂部的「暗黑漫」入口（收藏與紀錄不會刪除，隨時可在此重新開啟）'),
          value: settings.hideDarkManga,
          onChanged: settingsProvider.setHideDarkManga,
        ),
        ListTile(
          key: const ValueKey('settings_web_home_tile'),
          contentPadding: EdgeInsets.zero,
          title: const Text('網頁模式預設主頁'),
          subtitle: Text(
            settings.webHomeUrlFor(settingsProvider.contentMode),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: OutlinedButton(
            onPressed: () => _showEditWebHomeDialog(
              context,
              settingsProvider,
            ),
            child: const Text('修改'),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          '條漫畫面比例（大螢幕／Z Fold 6 優化）',
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in const [
              (WebtoonAspectMode.fullWidth, '滿版'),
              (WebtoonAspectMode.ratio4x3, '4:3'),
              (WebtoonAspectMode.ratio9x16, '9:16'),
              (WebtoonAspectMode.custom, '自訂'),
            ])
              PillChip(
                label: entry.$2,
                selected: settings.webtoonAspectMode == entry.$1,
                showCheckmark: true,
                fontSize: 13,
                horizontalPadding: 14,
                verticalPadding: 8,
                onTap: () => settingsProvider.setWebtoonAspectMode(entry.$1),
              ),
          ],
        ),
        if (settings.webtoonAspectMode == WebtoonAspectMode.custom)
          Row(
            children: [
              const Text('寬度比例', style: TextStyle(fontSize: 12)),
              Expanded(
                child: Slider(
                  value: settings.webtoonWidthFraction.clamp(0.25, 1.0),
                  min: 0.25,
                  max: 1.0,
                  divisions: 15,
                  onChanged: settingsProvider.setWebtoonWidthFraction,
                ),
              ),
              Text(
                '${(settings.webtoonWidthFraction * 100).round()}%',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildAppearanceAndNovelSection(
    SettingsProvider settingsProvider,
    ReaderSettings settings,
    ColorScheme colorScheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: '外觀主題與輕小說設定'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in const [
              (AppThemePreference.system, '跟隨系統'),
              (AppThemePreference.light, '淺色'),
              (AppThemePreference.dark, '深色'),
            ])
              PillChip(
                label: entry.$2,
                selected: settings.themePreference == entry.$1,
                showCheckmark: true,
                fontSize: 13,
                horizontalPadding: 14,
                verticalPadding: 8,
                onTap: () => settingsProvider.setThemePreference(entry.$1),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: ExpansionTile(
            initiallyExpanded: false,
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: const EdgeInsets.symmetric(horizontal: 14),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            leading: Icon(
              Icons.auto_stories_outlined,
              size: 20,
              color: colorScheme.onSurfaceVariant,
            ),
            title: const Text(
              '輕小說閱讀排版設定',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '${settings.novelReadingMode == NovelReadingMode.paged ? '翻頁模式' : '條頁拉動'} · 字體 ${settings.novelFontSize.round()} · 行距 ${settings.novelLineHeight.toStringAsFixed(1)}',
              style: TextStyle(
                fontSize: 11.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    PillChip(
                      label: '翻頁模式（預設）',
                      selected:
                          settings.novelReadingMode == NovelReadingMode.paged,
                      showCheckmark: true,
                      fontSize: 12.5,
                      horizontalPadding: 12,
                      verticalPadding: 6,
                      onTap: () => settingsProvider
                          .setNovelReadingMode(NovelReadingMode.paged),
                    ),
                    PillChip(
                      label: '條頁拉動',
                      selected:
                          settings.novelReadingMode == NovelReadingMode.scroll,
                      showCheckmark: true,
                      fontSize: 12.5,
                      horizontalPadding: 12,
                      verticalPadding: 6,
                      onTap: () => settingsProvider
                          .setNovelReadingMode(NovelReadingMode.scroll),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('預設字體大小', style: TextStyle(fontSize: 13)),
                  Expanded(
                    child: Slider(
                      value: settings.novelFontSize,
                      min: 14.0,
                      max: 28.0,
                      divisions: 14,
                      onChanged: settingsProvider.setNovelFontSize,
                    ),
                  ),
                  Text(
                    '${settings.novelFontSize.round()}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
              Row(
                children: [
                  const Text('預設行距倍數', style: TextStyle(fontSize: 13)),
                  Expanded(
                    child: Slider(
                      value: settings.novelLineHeight,
                      min: 1.4,
                      max: 2.2,
                      divisions: 8,
                      onChanged: settingsProvider.setNovelLineHeight,
                    ),
                  ),
                  Text(
                    settings.novelLineHeight.toStringAsFixed(1),
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in const [
                    (NovelReaderTheme.dark, '深色'),
                    (NovelReaderTheme.sepia, '米黃'),
                    (NovelReaderTheme.light, '淺色'),
                    (NovelReaderTheme.sage, '護眼綠'),
                  ])
                    PillChip(
                      label: entry.$2,
                      selected: settings.novelReaderTheme == entry.$1,
                      showCheckmark: true,
                      fontSize: 12.5,
                      horizontalPadding: 12,
                      verticalPadding: 7,
                      onTap: () =>
                          settingsProvider.setNovelReaderTheme(entry.$1),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVersionUpdateSection(
    SettingsProvider settingsProvider,
    UpdateProvider updateProvider,
    ReaderSettings settings,
    ColorScheme colorScheme,
  ) {
    final updateInfo = updateProvider.latestInfo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: '版本資訊與 GitHub 更新'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: updateProvider.hasUpdate
                  ? colorScheme.primary
                  : colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    updateProvider.hasUpdate
                        ? Icons.system_update_rounded
                        : Icons.verified_outlined,
                    size: 20,
                    color: updateProvider.hasUpdate
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '現時版本：${AppConstants.fullVersionLabel}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (updateProvider.hasUpdate)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.error,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'NEW',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (updateProvider.isChecking)
                const Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text('正在連線 GitHub 檢查最新版本...',
                        style: TextStyle(fontSize: 12)),
                  ],
                )
              else if (updateInfo != null) ...[
                Text(
                  updateInfo.hasUpdate
                      ? 'GitHub 最新版本：${updateInfo.latestVersion}${updateInfo.publishedDate != null ? '（${updateInfo.publishedDate}）' : ''}'
                      : 'GitHub 最新版本：${updateInfo.latestVersion}（已是最新）',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: updateInfo.hasUpdate
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
                if (updateInfo.releaseNotes.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    updateInfo.releaseNotes,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ] else if (updateProvider.errorMessage != null)
                Text(
                  updateProvider.errorMessage!,
                  style: TextStyle(
                    fontSize: 12,
                    color: updateProvider.requiresToken
                        ? Colors.orange.shade700
                        : colorScheme.error,
                  ),
                )
              else
                Text(
                  '尚未檢查 GitHub 最新版本，點擊下方按鈕即可檢查',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed:
                        updateProvider.isChecking ? null : _saveGitHubAndCheck,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('檢查更新'),
                  ),
                  if (updateInfo != null &&
                      updateInfo.hasUpdate &&
                      ApkInstaller.isSupported &&
                      updateInfo.apkDownloadUrl != null &&
                      updateInfo.apkDownloadUrl!.isNotEmpty)
                    FilledButton.tonalIcon(
                      onPressed: () => showInAppUpdateDialog(
                        context: context,
                        info: updateInfo,
                        onFallbackOpenUrl: _openExternalOrWeb,
                        showIgnoreOption: false,
                      ),
                      icon: const Icon(Icons.system_update_rounded, size: 18),
                      label: const Text('App 內下載並安裝'),
                    )
                  else if (updateInfo != null)
                    OutlinedButton.icon(
                      onPressed: () =>
                          _openExternalOrWeb(updateInfo.bestDownloadUrl),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: Text(
                        updateInfo.hasUpdate ? '下載新版 APK' : '前往 GitHub',
                      ),
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: () => _openExternalOrWeb(
                        'https://github.com/${settings.githubRepo}/releases',
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: const Text('開啟 GitHub'),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('啟動時自動檢查 GitHub 更新'),
          subtitle: const Text('開啟 App 時自動比對最新版本並彈窗提醒'),
          value: settings.autoCheckUpdateOnStartup,
          onChanged: settingsProvider.setAutoCheckUpdateOnStartup,
        ),
      ],
    );
  }

  Widget _buildContactDisclaimerSection(
    BuildContext context,
    ColorScheme colorScheme,
  ) {
    return Container(
      padding: const EdgeInsets.all(14),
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
              Icon(
                Icons.forum_rounded,
                size: 20,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '意見回饋與聯絡作者',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Discord：${AppConstants.contactDiscordHandle}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                ),
                onPressed: () async {
                  await Clipboard.setData(
                    const ClipboardData(
                      text: AppConstants.contactDiscordHandle,
                    ),
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        '已複製 Discord ID：${AppConstants.contactDiscordHandle}',
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 14),
                label: const Text('複製 ID'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            AppConstants.contactHelpMessage,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.45,
              color: colorScheme.onSurface,
            ),
          ),
          const Divider(height: 18),
          Text(
            '免責與版權聲明',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            AppConstants.disclaimerText,
            style: TextStyle(
              fontSize: 11,
              height: 1.5,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStorageCacheSection(
    BuildContext context,
    DownloadProvider downloadProvider,
    ColorScheme colorScheme,
  ) {
    return Column(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('離線章節快取空間'),
          subtitle: Text(
            downloadProvider.queuedCount > 0
                ? '已下載 ${downloadProvider.totalDownloadedChapters} 話 · ${downloadProvider.formattedTotalSize}（下載中：${downloadProvider.queuedCount}）'
                : '已下載 ${downloadProvider.totalDownloadedChapters} 話 · 佔用 ${downloadProvider.formattedTotalSize}',
          ),
          trailing: OutlinedButton(
            onPressed: downloadProvider.totalDownloadedChapters == 0
                ? null
                : () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('清除所有離線下載'),
                        content: Text(
                          '確定要刪除全部 ${downloadProvider.totalDownloadedChapters} 話離線圖片（${downloadProvider.formattedTotalSize}）嗎？',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('取消'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('確定清除'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true) {
                      await downloadProvider.clearAllDownloads();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已清除所有離線章節快取')),
                      );
                    }
                  },
            child: const Text('清除空間'),
          ),
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('清除記憶體圖片快取'),
          subtitle: const Text('釋放閱讀器暫存記憶體'),
          trailing: OutlinedButton(
            onPressed: () {
              PaintingBinding.instance.imageCache.clear();
              PaintingBinding.instance.imageCache.clearLiveImages();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已清除記憶體圖片快取')),
              );
            },
            child: const Text('清除'),
          ),
        ),
      ],
    );
  }

  Widget _buildBackupExpansion(
    BuildContext context,
    ReaderSettings settings,
    ColorScheme colorScheme,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: ExpansionTile(
        initiallyExpanded: false,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        leading: Icon(
          Icons.backup_outlined,
          size: 20,
          color: colorScheme.onSurfaceVariant,
        ),
        title: const Text(
          '手動書架與設定備份還原（JSON）',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '已登入 Google 同步時無須手動備份',
          style: TextStyle(
            fontSize: 11.5,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('匯出備份（複製 JSON）'),
            subtitle: const Text('備份書架收藏、閱讀進度、歷史與網域設定至剪貼簿'),
            trailing: OutlinedButton(
              onPressed: () async {
                final json = context
                    .read<BookshelfProvider>()
                    .exportBackupJson(settings: settings);
                await Clipboard.setData(ClipboardData(text: json));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已將完整備份 JSON 複製到剪貼簿')),
                );
              },
              child: const Text('匯出'),
            ),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('匯入還原（貼上 JSON）'),
            subtitle: const Text('從先前的備份 JSON 還原書架與設定'),
            trailing: OutlinedButton(
              onPressed: () => _showImportBackupDialog(context),
              child: const Text('匯入'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGitHubAdvancedExpansion(
    ReaderSettings settings,
    ColorScheme colorScheme,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: ExpansionTile(
        initiallyExpanded: false,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        childrenPadding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
        leading: Icon(
          Icons.code_rounded,
          size: 20,
          color: colorScheme.onSurfaceVariant,
        ),
        title: const Text(
          'GitHub 倉庫與 Token 進階設定',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          settings.githubRepo,
          style: TextStyle(
            fontSize: 11.5,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        children: [
          TextField(
            controller: _githubRepoController,
            decoration: const InputDecoration(
              labelText: 'GitHub 倉庫（owner/repo）',
              hintText: AppConstants.defaultGitHubRepo,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _githubTokenController,
            obscureText: _obscureToken,
            decoration: InputDecoration(
              labelText: 'GitHub Token（Private Repo 專用，選填）',
              hintText: 'github_pat_...（僅需唯讀 Contents 權限）',
              helperText: '僅儲存在本機裝置，匯出備份與雲端同步皆會自動排除',
              suffixIcon: IconButton(
                tooltip: _obscureToken ? '顯示' : '隱藏',
                icon: Icon(
                  _obscureToken
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 18,
                ),
                onPressed: () => setState(() => _obscureToken = !_obscureToken),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _saveGitHubAndCheck,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('儲存 GitHub 設定並立即測試連線'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSourcesExpansion(
    SettingsProvider settingsProvider,
    ReaderSettings settings,
    ColorScheme colorScheme,
  ) {
    final visibleSources = settingsProvider.sourcesForCurrentMode;
    final dropdownValue = visibleSources.any(
      (s) => s.id == settingsProvider.activeSource.id,
    )
        ? settingsProvider.activeSource.id
        : (visibleSources.isNotEmpty ? visibleSources.first.id : null);

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: ExpansionTile(
        key: const ValueKey('settings_sources_expansion'),
        initiallyExpanded: false,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        childrenPadding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        leading: Icon(
          Icons.dns_outlined,
          size: 20,
          color: colorScheme.onSurfaceVariant,
        ),
        title: const Text(
          '資料來源與網域設定',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          '目前：${settingsProvider.activeSource.name}（一般無須更動）',
          style: TextStyle(
            fontSize: 11.5,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        children: [
          if (visibleSources.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue: dropdownValue,
              decoration: const InputDecoration(
                labelText: '目前啟用的來源模組',
              ),
              items: visibleSources
                  .map(
                    (source) => DropdownMenuItem<String>(
                      value: source.id,
                      child: Text(source.name),
                    ),
                  )
                  .toList(),
              onChanged: (selectedId) async {
                if (selectedId == null) return;
                await settingsProvider.setActiveSource(selectedId);
                if (!mounted) return;
                _baseUrlController.text =
                    settingsProvider.settings.sourceBaseUrl;
              },
            ),
          const SizedBox(height: 12),
          TextField(
            controller: _baseUrlController,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: '目前來源的網域（Base URL）',
              hintText: settingsProvider.defaultBaseUrlForActiveSource,
              helperText: '每個來源獨立保存自己的網域，切換來源時不會互相覆蓋',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              FilledButton.icon(
                onPressed: _saveBaseUrl,
                icon: const Icon(Icons.save_outlined, size: 18),
                label: const Text('儲存網域'),
              ),
              const SizedBox(width: 10),
              TextButton(
                onPressed: () async {
                  await settingsProvider.resetActiveSourceBaseUrl();
                  if (!mounted) return;
                  _baseUrlController.text =
                      settingsProvider.settings.sourceBaseUrl;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已重設目前來源為預設網域')),
                  );
                },
                child: const Text('重設預設值'),
              ),
            ],
          ),
          const Divider(height: 20),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('顯示測試資料來源（Mock）'),
            subtitle: const Text('預設隱藏，僅於離線介面測試時開啟'),
            value: settings.showMockSources,
            onChanged: settingsProvider.setShowMockSources,
          ),
        ],
      ),
    );
  }

  Future<void> _showEditWebHomeDialog(
    BuildContext context,
    SettingsProvider settingsProvider,
  ) async {
    final mode = settingsProvider.contentMode;
    final currentHome = settingsProvider.settings.webHomeUrlFor(mode);
    final defaultHome = ReaderSettings.defaultWebHomeUrlFor(mode);
    final controller = TextEditingController(text: currentHome);

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('設定網頁模式預設主頁'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '每次開啟「網頁模式」時將優先載入此網址（不再固定為包子漫畫主頁）：',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: '主頁網址',
                  hintText: defaultHome,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('reset'),
            child: const Text('重設預設'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('save'),
            child: const Text('儲存'),
          ),
        ],
      ),
    );

    final raw = controller.text.trim();
    controller.dispose();
    if (!context.mounted || action == null) return;

    if (action == 'reset') {
      await settingsProvider.resetWebHomeUrlFor(mode);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已重設為預設主頁：$defaultHome')),
      );
      return;
    }

    if (action == 'save' && raw.isNotEmpty) {
      final normalized = (raw.startsWith('http://') || raw.startsWith('https://'))
          ? raw
          : 'https://$raw';
      final uri = Uri.tryParse(normalized);
      if (uri == null || !uri.hasAuthority) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('請輸入有效的網址')),
        );
        return;
      }
      await settingsProvider.setWebHomeUrlFor(mode, normalized);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已更新網頁模式主頁：$normalized')),
      );
    }
  }

  Future<void> _showImportBackupDialog(BuildContext context) async {
    final controller = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('匯入書架與設定備份'),
        content: TextField(
          controller: controller,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: '請在此貼上先前匯出的備份 JSON 內容...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('開始還原'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (raw == null || raw.isEmpty || !context.mounted) return;
    try {
      final bookshelf = context.read<BookshelfProvider>();
      final settingsProvider = context.read<SettingsProvider>();
      final result = await bookshelf.importBackupJson(raw);
      if (result.settings != null) {
        await settingsProvider.restoreSettings(result.settings!);
      }
      if (!context.mounted) return;
      _baseUrlController.text = settingsProvider.settings.sourceBaseUrl;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('還原成功！共匯入 ${result.importedEntries} 筆書架與閱讀紀錄'),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('備份 JSON 格式無效：$e')),
      );
    }
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.primary,
      ),
    );
  }
}
