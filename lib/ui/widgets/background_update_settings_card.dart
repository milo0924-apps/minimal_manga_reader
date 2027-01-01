import 'dart:async';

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
/// background bookshelf update checks, live OS schedule diagnostics, and
/// system notifications.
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
  bool _schedulingBgTest = false;
  bool _runningManualCheck = false;
  BackgroundUpdateStatus? _status;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshStatus());
  }

  Future<void> _refreshStatus() async {
    final status = await BackgroundUpdateService.getBackgroundStatus();
    if (!mounted) return;
    setState(() => _status = status);
  }

  Future<void> _handleToggleEnabled(
    SettingsProvider settingsProvider,
    bool enabled,
  ) async {
    if (enabled) {
      final granted =
          await BackgroundUpdateService.requestNotificationPermission();
      if (!mounted) return;
      await settingsProvider.setBackgroundUpdateCheckEnabled(true);
      await _refreshStatus();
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
      await _refreshStatus();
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
      await _refreshStatus();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            sent
                ? '已發送測試通知，請確認系統通知列／彈出橫幅是否顯示'
                : '無法送出系統通知，請確認已允許本 App 的通知權限',
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    } finally {
      if (mounted) setState(() => _testingNotification = false);
    }
  }

  Future<void> _handleBackgroundWorkerTest() async {
    if (_schedulingBgTest) return;
    setState(() => _schedulingBgTest = true);
    try {
      await BackgroundUpdateService.requestNotificationPermission();
      final ok = await BackgroundUpdateService.enqueueBackgroundTest(
        delaySeconds: 10,
      );
      await _refreshStatus();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? '已排程 10 秒後由 Android 系統背景喚醒檢測！現在可按 Home 鍵或鎖屏，等待彈出實測通知。'
                : '排程背景實測失敗，請確認 Android 背景排程服務可用',
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    } finally {
      if (mounted) setState(() => _schedulingBgTest = false);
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
      final summary = BackgroundUpdateService.formatRunSummary(
        checkedCount: bookshelf.lastRefreshCheckedCount,
        updatedCount: hits.length,
        failedCount: bookshelf.lastRefreshFailedCount,
      );
      await BackgroundUpdateService.recordRunResult(
        status: hits.isNotEmpty ? 'manual_updated' : 'manual_no_update',
        summary: '手動：$summary',
      );
      await _refreshStatus();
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

  static String _formatTime(DateTime dt) {
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$m/$d $h:$min';
  }

  static String _workStateLabel(String state) {
    switch (state) {
      case 'ENQUEUED':
        return '已排程待機中';
      case 'RUNNING':
        return '背景執行中';
      case 'SUCCEEDED':
        return '已完成';
      case 'CANCELLED':
      case 'NONE':
        return '未排程';
      default:
        return state;
    }
  }

  Widget _buildAndroidStatusPanel(ColorScheme colorScheme) {
    final st = _status;
    if (st == null) return const SizedBox.shrink();

    final lastRunText = st.lastRunAt != null
        ? '${_formatTime(st.lastRunAt!)}（累計 ${st.runCount} 次）'
        : '尚未執行過背景檢測';
    final nextRunText =
        st.nextRunAt != null ? ' · 下次預計 ${_formatTime(st.nextRunAt!)}' : '';

    return Container(
      key: const ValueKey('settings_bg_status_panel'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.info_outline_rounded,
                size: 15,
                color: colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '系統排程：${_workStateLabel(st.workState)}$nextRunText',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              InkWell(
                onTap: _refreshStatus,
                borderRadius: BorderRadius.circular(12),
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.refresh_rounded, size: 16),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '通知權限：${st.hasNotificationPermission ? '已允許' : '未授權（請至系統設定開啟）'} · '
            '電池限制：${st.isBatteryOptimizationIgnored ? '已不受限制' : '受系統省電控管'}',
            style: TextStyle(
              fontSize: 11.5,
              color: st.hasNotificationPermission
                  ? colorScheme.onSurfaceVariant
                  : colorScheme.error,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '上次檢測：$lastRunText',
            style: TextStyle(
              fontSize: 11.5,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          if (st.lastSummary.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              '結果：${st.lastSummary}',
              style: TextStyle(
                fontSize: 11.5,
                color: st.lastStatus == 'error'
                    ? colorScheme.error
                    : colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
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
            ? 'Android 版使用高優先度通知頻道（支援橫幅彈出）與系統 WorkManager 定期排程，開關 App 不會重設倒數（暗黑漫預設排除以保護隱私）。'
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
                color:
                    enabled ? colorScheme.primary : colorScheme.onSurfaceVariant,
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
                      onTap: () async {
                        await settingsProvider
                            .setBackgroundUpdateIntervalHours(hours);
                        await _refreshStatus();
                      },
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
                  onChanged: (v) async {
                    await settingsProvider.setBackgroundUpdateWifiOnly(v);
                    await _refreshStatus();
                  },
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    key: const ValueKey('settings_bg_check_now_btn'),
                    onPressed:
                        (_runningManualCheck || bookshelf.isCheckingUpdates)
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
                  if (showAndroidWifiOption)
                    OutlinedButton.icon(
                      key: const ValueKey('settings_bg_worker_test_btn'),
                      onPressed: _schedulingBgTest
                          ? null
                          : _handleBackgroundWorkerTest,
                      icon: const Icon(Icons.schedule_send_rounded, size: 17),
                      label: const Text('10 秒背景實測'),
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
              if (showAndroidWifiOption) _buildAndroidStatusPanel(colorScheme),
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
