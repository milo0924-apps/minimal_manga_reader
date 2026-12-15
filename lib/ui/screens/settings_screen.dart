import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/platform/external_url_launcher.dart';
import '../../models/reader_settings.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/download_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/sync_provider.dart';
import '../../providers/update_provider.dart';
import 'web_browser_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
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
    final updateInfo = updateProvider.latestInfo;
    final colorScheme = Theme.of(context).colorScheme;

    // Keep text field synced whenever activeSource changes (e.g. switched from SearchScreen).
    if (_syncedSourceId != settingsProvider.activeSource.id) {
      _syncedSourceId = settingsProvider.activeSource.id;
      _baseUrlController.text = settings.sourceBaseUrl;
    }

    final visibleSources = settingsProvider.sourcesForCurrentMode;
    final dropdownValue = visibleSources.any(
      (s) => s.id == settingsProvider.activeSource.id,
    )
        ? settingsProvider.activeSource.id
        : (visibleSources.isNotEmpty ? visibleSources.first.id : null);

    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // 0. TOP: Google Account Cross-Device Cloud Sync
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
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.error,
                      ),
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
                        onPressed: syncProvider.isSyncing
                            ? null
                            : _handleGoogleSignOut,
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
                    '在手機 App（Android）與 iPad／iPhone 網頁版登入同一個 Google 帳號，即可自動雙向同步收藏書架、章節閱讀進度與介面設定；每位使用者的資料皆各自獨立隔離。',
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
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: (!syncProvider.isAvailable ||
                            syncProvider.isSigningIn)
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
          const Divider(height: 28),

          // 1. TOP: System Updates & Version Info (placed first for convenience)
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
                      Text('正在連線 GitHub 檢查最新版本...', style: TextStyle(fontSize: 12)),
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
                    if (updateInfo != null)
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
          const SizedBox(height: 10),
          Container(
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
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('啟動時自動檢查 GitHub 更新'),
            subtitle: const Text('開啟 App 時自動比對最新版本並彈窗提醒'),
            value: settings.autoCheckUpdateOnStartup,
            onChanged: settingsProvider.setAutoCheckUpdateOnStartup,
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(top: 6, bottom: 8),
            shape: const Border(),
            collapsedShape: const Border(),
            title: const Text(
              'GitHub 倉庫與 Token 進階設定',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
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
                  helperText: '僅儲存在本機裝置，匯出備份時會自動排除',
                  suffixIcon: IconButton(
                    tooltip: _obscureToken ? '顯示' : '隱藏',
                    icon: Icon(
                      _obscureToken
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 18,
                    ),
                    onPressed: () =>
                        setState(() => _obscureToken = !_obscureToken),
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
          const Divider(height: 28),
          const _SectionHeader(title: '閱讀模式切換（漫畫 / 輕小說 / 暗黑漫）'),
          const SizedBox(height: 8),
          SegmentedButton<AppContentMode>(
            segments: const [
              ButtonSegment(
                value: AppContentMode.manga,
                icon: Icon(Icons.menu_book_rounded, size: 18),
                label: Text('漫畫'),
              ),
              ButtonSegment(
                value: AppContentMode.novel,
                icon: Icon(Icons.auto_stories_rounded, size: 18),
                label: Text('輕小說'),
              ),
              ButtonSegment(
                value: AppContentMode.darkManga,
                icon: Icon(Icons.dark_mode_rounded, size: 18),
                label: Text('暗黑漫'),
              ),
            ],
            selected: {settings.contentMode},
            onSelectionChanged: (sel) async {
              await settingsProvider.setContentMode(sel.first);
              if (!mounted) return;
              _baseUrlController.text = settingsProvider.settings.sourceBaseUrl;
            },
          ),
          const Divider(height: 32),
          const _SectionHeader(title: '預設閱讀體驗'),
          const SizedBox(height: 10),
          SegmentedButton<ReadingMode>(
            segments: const [
              ButtonSegment(
                value: ReadingMode.webtoon,
                icon: Icon(Icons.view_day_outlined),
                label: Text('條漫模式'),
              ),
              ButtonSegment(
                value: ReadingMode.manga,
                icon: Icon(Icons.menu_book_outlined),
                label: Text('日漫模式'),
              ),
            ],
            selected: {settings.readingMode},
            onSelectionChanged: (selection) {
              settingsProvider.setReadingMode(selection.first);
            },
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('日漫模式由右向左翻頁 (RTL)'),
            subtitle: const Text('關閉時改為由左向右翻頁'),
            value: settings.rightToLeft,
            onChanged: settingsProvider.setRightToLeft,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('日漫模式雙頁跨頁顯示（摺疊機推薦）'),
            subtitle: const Text('展開大螢幕時同時顯示左右兩頁，宛如翻閱實體單行本'),
            value: settings.doublePageSpread,
            onChanged: settingsProvider.setDoublePageSpread,
          ),
          const SizedBox(height: 8),
          const Text(
            '條漫畫面比例（大螢幕／Z Fold 6 優化）',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          SegmentedButton<WebtoonAspectMode>(
            segments: const [
              ButtonSegment(
                value: WebtoonAspectMode.fullWidth,
                label: Text('滿版'),
              ),
              ButtonSegment(
                value: WebtoonAspectMode.ratio4x3,
                label: Text('4:3'),
              ),
              ButtonSegment(
                value: WebtoonAspectMode.ratio9x16,
                label: Text('9:16'),
              ),
              ButtonSegment(
                value: WebtoonAspectMode.custom,
                label: Text('自訂'),
              ),
            ],
            selected: {settings.webtoonAspectMode},
            onSelectionChanged: (sel) =>
                settingsProvider.setWebtoonAspectMode(sel.first),
          ),
          if (settings.webtoonAspectMode == WebtoonAspectMode.custom)
            Row(
              children: [
                const Text('寬度比例', style: TextStyle(fontSize: 12)),
                Expanded(
                  child: Slider(
                    value: settings.webtoonWidthFraction,
                    min: 0.45,
                    max: 1.0,
                    divisions: 11,
                    onChanged: settingsProvider.setWebtoonWidthFraction,
                  ),
                ),
                Text(
                  '${(settings.webtoonWidthFraction * 100).round()}%',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          const Divider(height: 32),
          const _SectionHeader(title: '輕小說閱讀體驗'),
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
          SegmentedButton<NovelReaderTheme>(
            segments: const [
              ButtonSegment(value: NovelReaderTheme.dark, label: Text('深色')),
              ButtonSegment(value: NovelReaderTheme.sepia, label: Text('米黃')),
              ButtonSegment(value: NovelReaderTheme.light, label: Text('淺色')),
              ButtonSegment(value: NovelReaderTheme.sage, label: Text('護眼綠')),
            ],
            selected: {settings.novelReaderTheme},
            onSelectionChanged: (sel) =>
                settingsProvider.setNovelReaderTheme(sel.first),
          ),
          const Divider(height: 32),
          const _SectionHeader(title: '外觀主題'),
          const SizedBox(height: 10),
          SegmentedButton<AppThemePreference>(
            segments: const [
              ButtonSegment(
                value: AppThemePreference.system,
                label: Text('跟隨系統'),
              ),
              ButtonSegment(
                value: AppThemePreference.light,
                label: Text('淺色'),
              ),
              ButtonSegment(
                value: AppThemePreference.dark,
                label: Text('深色'),
              ),
            ],
            selected: {settings.themePreference},
            onSelectionChanged: (selection) {
              settingsProvider.setThemePreference(selection.first);
            },
          ),
          const Divider(height: 32),
          const _SectionHeader(title: '離線下載與圖片快取'),
          const SizedBox(height: 6),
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
          const Divider(height: 32),
          const _SectionHeader(title: '書架與設定備份還原'),
          const SizedBox(height: 6),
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
          const Divider(height: 32),
          // BOTTOM (Minimized / Collapsed by default per user request)
          Container(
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
                    value: dropdownValue,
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
          ),
        ],
      ),
    );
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
