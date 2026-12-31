import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/notifications/bookshelf_update_notification_formatter.dart';
import '../../models/reader_settings.dart';
import '../../providers/bookshelf_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/background_update_service.dart';
import 'pill_chip.dart';

/// Reusable settings card & bottom-sheet content for configuring periodic
/// background bookshelf update checks and system notifications.
class BackgroundUpdateSettingsCard extends StatefulWidget {
  const BackgroundUpdateSettingsCard({
    super.key,
    this.compact = false,
  });

  final bool compact;

  @override
  State<BackgroundUpdateSettingsCard> createState() =>
      _BackgroundUpdateSettingsCardState();
}

class _BackgroundUpdateSettingsCardState
    extends State<BackgroundUpdateSettingsCard> {
  bool _testingNotification = false;
  bool _runningManualCheck = false;

  Future<void> _handleToggleEnabled(
    SettingsProvider settingsProvider,
    bool enabled,
  ) async {
    if (enabled) {
      final granted =
          await BackgroundUpdateService.requestNotificationPermission();
      if (!mounted) return;
      await settingsProvider.setBackgroundUpdateCheckEnabled(true);
      if (!mounted) return;
      final msg = granted
          ? '已開啟定期背景更新檢測（每 ${settingsProvider.settings.backgroundUpdateIntervalHours} 小時檢查一次）'
          : '已開啟定期檢測，但尚未取得系統通知權限，請於系統設定允許通知以接收彈出提醒';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(seconds: 3),
        ),
      );
    } else {
      await settingsProvider.setBackgroundUpdateCheckEnabled(false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已關閉背景定期更新通知'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _handleTestNotification() async {
    if (_testingNotification) return;
    setState(() => _testingNotification = true);
    try {
      await BackgroundUpdateService.requestNotificationPermission();
      final sent = await BackgroundUpdateService.showTestNotification();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            sent
                ? '已發送測試通知，請確認系統通知列／桌面彈窗是否顯示'
                : '無法送出系統通知，請確認已允許本 App 的通知權限',
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    } finally {
      if (mounted) setState(() => _testingNotification = false);
    }
  }

  Future<void> _handleCheckNow(
    SettingsProvider settingsProvider,
    BookshelfProvider bookshelf,
  ) async {
    if (_runningManualCheck || bookshelf.isCheckingUpdates) return;
    setState(() => _runningManualCheck = true);
    try {
      final settings = settingsProvider.settings;
      final hits = await bookshelf.checkForUpdatesAcrossModes(
        modes: settings.effectiveBackgroundUpdateModes,
        silent: false,
      );
      if (!mounted) return;
      if (hits.isNotEmpty) {
        await BackgroundUpdateService.notifyHits(
          hits,
          preferTraditionalChinese: settings.preferTraditionalChinese,
        );
        final payload = BookshelfUpdateNotificationFormatter.format(
          hits,
          preferTraditionalChinese: settings.preferTraditionalChinese,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              payload != null ? '${payload.title}：${payload.body}' : '發現新章節更新',
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(bookshelf.lastRefreshMessage ?? '已是最新，暫無新章節'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _runningManualCheck = false);
    }
  }

  static String _modeLabel(AppContentMode mode) {
    switch (mode) {
      case AppContentMode.manga:
        return '漫畫';
      case AppContentMode.novel:
        return '輕小說';
      case AppContentMode.anime:
        return '動畫區';
      case AppContentMode.darkManga:
        return '暗黑漫';
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsProvider = context.watch<SettingsProvider>();
    final bookshelf = context.watch<BookshelfProvider>();
    final settings = settingsProvider.settings;
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = settings.backgroundUpdateCheckEnabled;
    final showAndroidWifiOption =
        BackgroundUpdateService.supportsClosedAppBackgroundWork;

    final availableModes = <AppContentMode>[
      AppContentMode.manga,
      AppContentMode.novel,
      AppContentMode.anime,
      if (!settings.hideDarkManga) AppContentMode.darkManga,
    ];

    final platformHint = kIsWeb
        ? '網頁版於開啟分頁期間依設定頻率自動檢查，並透過瀏覽器通知提醒（建議允許網站通知權限）。'
        : showAndroidWifiOption
            ? 'Android 版使用系統 WorkManager 定期排程，即使關閉 App 也能於背景檢查並彈出狀態列通知（暗黑漫預設不納入以保護隱私）。'
            : 'Windows 版於程式開啟或最小化期間自動定期檢查書架，發現新話數即彈出系統通知。';

    return Material(
      key: const ValueKey('background_update_settings_card'),
      color: colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: enabled
              ? colorScheme.primary.withValues(alpha: 0.45)
              : colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: EdgeInsets.all(widget.compact ? 12 : 14),
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            key: const ValueKey('settings_bg_update_switch'),
            contentPadding: EdgeInsets.zero,
            secondary: Icon(
              enabled
                  ? Icons.notifications_active_rounded
                  : Icons.notifications_none_rounded,
              color: enabled ? colorScheme.primary : colorScheme.onSurfaceVariant,
            ),
            title: const Text(
              '定期背景自動檢測書架更新並通知',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              enabled
                  ? '每 ${settings.backgroundUpdateIntervalHours} 小時自動檢測，有新話數時彈出系統通知'
                  : '開啟後將定時於背景檢查收藏更新並主動彈出通知',
              style: const TextStyle(fontSize: 12),
            ),
            value: enabled,
            onChanged: (v) => _handleToggleEnabled(settingsProvider, v),
          ),
          if (enabled) ...[
            const Divider(height: 16),
            const Text(
              '背景檢測頻率',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              key: const ValueKey('settings_bg_interval_chips'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final hours
                    in ReaderSettings.supportedBackgroundUpdateIntervals)
                  PillChip(
                    label: hours == 24 ? '每天 (24h)' : '每 $hours 小時',
                    selected: settings.backgroundUpdateIntervalHours == hours,
                    showCheckmark: true,
                    fontSize: 12,
                    horizontalPadding: 11,
                    verticalPadding: 6,
                    onTap: () =>
                        settingsProvider.setBackgroundUpdateIntervalHours(hours),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              '自動檢測書架範圍',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              key: const ValueKey('settings_bg_modes_chips'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final mode in availableModes)
                  PillChip(
                    label: _modeLabel(mode),
                    selected: settings.backgroundUpdateModes.contains(mode),
                    showCheckmark: true,
                    fontSize: 12,
                    horizontalPadding: 11,
                    verticalPadding: 6,
                    onTap: () =>
                        settingsProvider.toggleBackgroundUpdateMode(mode),
                  ),
              ],
            ),
            if (showAndroidWifiOption) ...[
              const SizedBox(height: 6),
              SwitchListTile(
                key: const ValueKey('settings_bg_wifi_only_switch'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  '僅在 Wi-Fi 下執行背景檢查',
                  style: TextStyle(fontSize: 13),
                ),
                subtitle: const Text(
                  '關閉時於行動 5G 與 Wi-Fi 皆可執行背景通知檢查',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: settings.backgroundUpdateWifiOnly,
                onChanged: settingsProvider.setBackgroundUpdateWifiOnly,
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  key: const ValueKey('settings_bg_check_now_btn'),
                  onPressed: (_runningManualCheck || bookshelf.isCheckingUpdates)
                      ? null
                      : () => _handleCheckNow(settingsProvider, bookshelf),
                  icon: (_runningManualCheck || bookshelf.isCheckingUpdates)
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.sync_rounded, size: 17),
                  label: Text(
                    (_runningManualCheck || bookshelf.isCheckingUpdates)
                        ? '檢查中 (${bookshelf.checkProgressCount}/${bookshelf.checkTotalCount})'
                        : '立即檢查並通知',
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('settings_bg_test_notify_btn'),
                  onPressed:
                      _testingNotification ? null : _handleTestNotification,
                  icon: const Icon(Icons.notifications_outlined, size: 17),
                  label: const Text('測試通知'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text(
            platformHint,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      ),
    );
  }
}
