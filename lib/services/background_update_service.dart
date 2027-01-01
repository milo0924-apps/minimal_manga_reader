import 'dart:ui' show DartPluginRegistrant;

import 'package:flutter/widgets.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../core/notifications/bookshelf_update_notification_formatter.dart';
import '../models/reader_settings.dart';
import '../providers/bookshelf_provider.dart';
import '../sources/source_registry.dart';
import 'background_update_service_stub.dart'
    if (dart.library.io) 'background_update_service_io.dart'
    if (dart.library.js_interop) 'background_update_service_web.dart' as impl;
import 'local_storage_service.dart';

/// Diagnostic snapshot of the OS background scheduler & last execution result.
class BackgroundUpdateStatus {
  const BackgroundUpdateStatus({
    this.workState = 'NONE',
    this.nextRunAt,
    this.lastRunAt,
    this.lastStatus = '',
    this.lastSummary = '',
    this.runCount = 0,
    this.lastNotifiedAt,
    this.hasNotificationPermission = false,
    this.isBatteryOptimizationIgnored = false,
  });

  final String workState;
  final DateTime? nextRunAt;
  final DateTime? lastRunAt;
  final String lastStatus;
  final String lastSummary;
  final int runCount;
  final DateTime? lastNotifiedAt;
  final bool hasNotificationPermission;
  final bool isBatteryOptimizationIgnored;

  factory BackgroundUpdateStatus.fromMap(Map<String, dynamic> map) {
    DateTime? parseMs(dynamic raw) {
      final ms = (raw as num?)?.toInt() ?? 0;
      if (ms <= 0 || ms >= 9000000000000) return null;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    }

    return BackgroundUpdateStatus(
      workState: (map['workState'] as String?) ?? 'NONE',
      nextRunAt: parseMs(map['nextRunAtMs']),
      lastRunAt: parseMs(map['lastRunAtMs']),
      lastStatus: (map['lastStatus'] as String?) ?? '',
      lastSummary: (map['lastSummary'] as String?) ?? '',
      runCount: (map['runCount'] as num?)?.toInt() ?? 0,
      lastNotifiedAt: parseMs(map['lastNotifiedAtMs']),
      hasNotificationPermission:
          map['hasNotificationPermission'] as bool? ?? false,
      isBatteryOptimizationIgnored:
          map['isBatteryOptimizationIgnored'] as bool? ?? false,
    );
  }
}

/// Cross-platform background bookshelf update scheduler & notification bridge.
class BackgroundUpdateService {
  BackgroundUpdateService._();

  static bool get supportsClosedAppBackgroundWork =>
      impl.supportsClosedAppBackgroundWork;

  static Future<bool> requestNotificationPermission() =>
      impl.requestNotificationPermission();

  static Future<bool> hasNotificationPermission() =>
      impl.hasNotificationPermission();

  /// Registers or cancels the OS periodic background schedule.
  /// Pass [forceUpdate] = `true` when the user explicitly modifies settings;
  /// pass `false` on routine app startup so Android WorkManager keeps the
  /// existing countdown (`ExistingPeriodicWorkPolicy.KEEP`) instead of resetting it.
  static Future<bool> syncSchedule(
    ReaderSettings settings, {
    bool forceUpdate = false,
  }) =>
      impl.syncSchedule(
        enabled: settings.backgroundUpdateCheckEnabled,
        intervalHours: settings.backgroundUpdateIntervalHours,
        wifiOnly: settings.backgroundUpdateWifiOnly,
        forceUpdate: forceUpdate,
      );

  /// Enqueues a one-shot Android WorkManager test task that runs after
  /// [delaySeconds] seconds so the user can lock the screen or go Home and
  /// verify end-to-end background checking & heads-up notifications.
  static Future<bool> enqueueBackgroundTest({int delaySeconds = 10}) =>
      impl.enqueueBackgroundTest(delaySeconds: delaySeconds);

  /// Queries live OS scheduler state & last background execution diagnostics.
  static Future<BackgroundUpdateStatus?> getBackgroundStatus() async {
    final map = await impl.getBackgroundStatus();
    if (map == null) return null;
    return BackgroundUpdateStatus.fromMap(map);
  }

  static Future<void> recordRunResult({
    required String status,
    required String summary,
  }) =>
      impl.recordRunResult(status: status, summary: summary);

  /// Registers a callback invoked by Android's [BookshelfUpdateWorker] when
  /// the main FlutterEngine is still alive in RAM (e.g. app paused in background),
  /// avoiding concurrent Hive box access across two isolates.
  static void registerInProcessHandler(
    Future<void> Function({required bool isTest})? handler,
  ) =>
      impl.registerInProcessHandler(handler);

  static Future<bool> showUpdateNotification({
    required String title,
    required String body,
    int count = 1,
    bool isTest = false,
  }) =>
      impl.showUpdateNotification(
        title: title,
        body: body,
        count: count,
        isTest: isTest,
      );

  static Future<bool> notifyHits(
    List<BookshelfUpdateHit> hits, {
    bool preferTraditionalChinese = true,
  }) async {
    final payload = BookshelfUpdateNotificationFormatter.format(
      hits,
      preferTraditionalChinese: preferTraditionalChinese,
    );
    if (payload == null) return false;
    return showUpdateNotification(
      title: payload.title,
      body: payload.body,
      count: payload.count,
      isTest: false,
    );
  }

  static Future<bool> showTestNotification() => showUpdateNotification(
        title: '極簡漫畫 · 更新通知測試',
        body: '背景自動檢測通知已就緒，有新話數時會在此彈出提醒！',
        count: 1,
        isTest: true,
      );

  /// Formats a concise diagnostic summary for a completed background run.
  static String formatRunSummary({
    required int checkedCount,
    required int updatedCount,
    required int failedCount,
    bool isTest = false,
  }) {
    final prefix = isTest ? '[實測] ' : '';
    if (checkedCount == 0) {
      return '${prefix}監控書架尚無收藏作品';
    }
    if (updatedCount > 0) {
      final failPart = failedCount > 0 ? '（$failedCount 部失敗）' : '';
      return '${prefix}已檢查 $checkedCount 部，發現 $updatedCount 部更新$failPart';
    }
    if (failedCount > 0 && failedCount >= checkedCount) {
      return '${prefix}檢查 $checkedCount 部皆連線失敗，請確認網路';
    }
    final failPart = failedCount > 0 ? '（$failedCount 部連線失敗）' : '';
    return '${prefix}已檢查 $checkedCount 部，皆為最新$failPart';
  }

  /// Executes a headless bookshelf update check inside Android WorkManager's
  /// background FlutterEngine when the app was closed/swiped away.
  static Future<int> runHeadlessBackgroundCheck() async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      DartPluginRegistrant.ensureInitialized();
    } catch (_) {}

    var updatedCount = 0;
    try {
      final isTest = await impl.isBackgroundTestRun();
      final hiveDir = await impl.getHeadlessHiveDirectory();
      final storage = HiveLocalStorageService();
      await storage.init(overrideDirectoryPath: hiveDir);
      try {
        final settings = storage.loadSettings();
        if (!settings.backgroundUpdateCheckEnabled && !isTest) {
          await recordRunResult(
            status: 'skipped_disabled',
            summary: '背景更新開關已關閉，略過本次排程',
          );
          return 0;
        }

        final registry = SourceRegistry(
          initialBaseUrls: settings.sourceBaseUrls,
          initialSourceId: settings.activeSourceId,
          initialNovelSourceId: settings.activeNovelSourceId,
          initialDarkMangaSourceId: settings.activeDarkMangaSourceId,
          initialContentMode: AppContentMode.manga,
        );
        final bookshelf = BookshelfProvider(
          storage: storage,
          sourceRegistry: registry,
        );
        final hits = await bookshelf.checkForUpdatesAcrossModes(
          modes: settings.effectiveBackgroundUpdateModes,
          silent: true,
          skipCompleted: true,
          maxItems: isTest ? 10 : null,
          maxWallTime: Duration(seconds: isTest ? 18 : 40),
          itemTimeout: Duration(seconds: isTest ? 6 : 7),
        );
        updatedCount = hits.length;
        final checkedCount = bookshelf.lastRefreshCheckedCount;
        final failedCount = bookshelf.lastRefreshFailedCount;
        final summary = formatRunSummary(
          checkedCount: checkedCount,
          updatedCount: updatedCount,
          failedCount: failedCount,
          isTest: isTest,
        );

        var notified = false;
        if (hits.isNotEmpty) {
          notified = await notifyHits(
            hits,
            preferTraditionalChinese: settings.preferTraditionalChinese,
          );
        } else if (isTest) {
          notified = await showUpdateNotification(
            title: '極簡漫畫 · 背景排程實測成功',
            body: summary,
            count: 1,
            isTest: true,
          );
        }

        final status = hits.isNotEmpty
            ? (notified ? 'ok_notified' : 'ok_no_permission')
            : (isTest ? 'test_ok' : 'ok_no_update');
        await recordRunResult(
          status: status,
          summary: (hits.isNotEmpty && !notified)
              ? '$summary（但系統通知權限未開啟）'
              : summary,
        );
      } finally {
        try {
          await Hive.close();
        } catch (_) {}
      }
    } catch (e) {
      await recordRunResult(
        status: 'error',
        summary: '背景檢測發生例外：$e',
      );
    } finally {
      await impl.notifyHeadlessComplete(updatedCount: updatedCount);
    }
    return updatedCount;
  }
}
