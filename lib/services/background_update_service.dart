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

/// Cross-platform background bookshelf update scheduler & notification bridge.
///
/// - **Android**: Schedules a true system `WorkManager` periodic task that runs
///   even after the app is swiped away, boots a headless Flutter engine to run
///   the exact same `BookshelfProvider` adapters, persists `NEW` badges to Hive,
///   and posts a native Android status-bar notification.
/// - **Windows**: Displays native Windows Toast notifications (via WinRT
///   ToastNotificationManager) when periodic checks detect new chapters while
///   the app is open or minimized.
/// - **Web / PWA**: Uses the Browser Notification API when permitted alongside
///   in-app banners.
class BackgroundUpdateService {
  BackgroundUpdateService._();

  /// Whether this platform supports OS-level background checks when the app
  /// itself is closed (true on Android via WorkManager).
  static bool get supportsClosedAppBackgroundWork =>
      impl.supportsClosedAppBackgroundWork;

  /// Requests OS/browser notification permission if required (e.g. Android 13+
  /// `POST_NOTIFICATIONS` or Web `Notification.requestPermission()`).
  static Future<bool> requestNotificationPermission() =>
      impl.requestNotificationPermission();

  /// Returns whether notification permission is currently granted.
  static Future<bool> hasNotificationPermission() =>
      impl.hasNotificationPermission();

  /// Registers or cancels the OS periodic background schedule according to
  /// [settings]. Safe to call repeatedly on startup or whenever settings change.
  static Future<bool> syncSchedule(ReaderSettings settings) =>
      impl.syncSchedule(
        enabled: settings.backgroundUpdateCheckEnabled,
        intervalHours: settings.backgroundUpdateIntervalHours,
        wifiOnly: settings.backgroundUpdateWifiOnly,
      );

  /// Displays a platform-native update notification.
  static Future<bool> showUpdateNotification({
    required String title,
    required String body,
    int count = 1,
  }) =>
      impl.showUpdateNotification(
        title: title,
        body: body,
        count: count,
      );

  /// Convenience helper to format [hits] and display a native notification.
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
    );
  }

  /// Sends a friendly test notification so the user can immediately verify
  /// OS notification delivery & permission status.
  static Future<bool> showTestNotification() => showUpdateNotification(
        title: '極簡漫畫 · 更新通知測試',
        body: '背景自動檢測通知已就緒，有新話數時會在此提醒您！',
        count: 1,
      );

  /// Executes a headless bookshelf update check inside Android WorkManager's
  /// background FlutterEngine, posts a native notification if new chapters are
  /// found, closes Hive cleanly, and notifies native Kotlin to tear down.
  static Future<int> runHeadlessBackgroundCheck() async {
    WidgetsFlutterBinding.ensureInitialized();
    var updatedCount = 0;
    try {
      final storage = HiveLocalStorageService();
      await storage.init();
      try {
        final settings = storage.loadSettings();
        if (settings.backgroundUpdateCheckEnabled) {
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
            itemTimeout: const Duration(seconds: 12),
          );
          updatedCount = hits.length;
          if (hits.isNotEmpty) {
            await notifyHits(
              hits,
              preferTraditionalChinese: settings.preferTraditionalChinese,
            );
          }
        }
      } finally {
        try {
          await Hive.close();
        } catch (_) {}
      }
    } catch (_) {
      // Never crash headless WorkManager worker on transient network/storage errors.
    } finally {
      await impl.notifyHeadlessComplete(updatedCount: updatedCount);
    }
    return updatedCount;
  }
}
