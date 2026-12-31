import 'dart:io';

import 'package:flutter/services.dart';

const MethodChannel _bgChannel =
    MethodChannel('minimal_manga_reader/background_updates');

bool get supportsClosedAppBackgroundWork => Platform.isAndroid;

Future<bool> requestNotificationPermission() async {
  if (Platform.isAndroid) {
    try {
      final granted = await _bgChannel
          .invokeMethod<bool>('requestNotificationPermission');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }
  if (Platform.isWindows) {
    return true;
  }
  return false;
}

Future<bool> hasNotificationPermission() async {
  if (Platform.isAndroid) {
    try {
      final granted =
          await _bgChannel.invokeMethod<bool>('hasNotificationPermission');
      return granted ?? false;
    } catch (_) {
      return false;
    }
  }
  if (Platform.isWindows) {
    return true;
  }
  return false;
}

Future<bool> syncSchedule({
  required bool enabled,
  required int intervalHours,
  required bool wifiOnly,
}) async {
  if (!Platform.isAndroid) return true;
  try {
    if (!enabled) {
      final ok = await _bgChannel.invokeMethod<bool>('cancelPeriodicCheck');
      return ok ?? true;
    }
    final clampedHours = intervalHours.clamp(1, 24);
    final ok = await _bgChannel.invokeMethod<bool>(
      'schedulePeriodicCheck',
      <String, dynamic>{
        'intervalMinutes': clampedHours * 60,
        'wifiOnly': wifiOnly,
      },
    );
    return ok ?? false;
  } catch (_) {
    return false;
  }
}

String _escapeXml(String input) => input
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _escapePsSingleQuoted(String input) => input.replaceAll("'", "''");

Future<bool> showUpdateNotification({
  required String title,
  required String body,
  int count = 1,
}) async {
  if (Platform.isAndroid) {
    try {
      final ok = await _bgChannel.invokeMethod<bool>(
        'showUpdateNotification',
        <String, dynamic>{
          'title': title,
          'body': body,
          'count': count,
        },
      );
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  if (Platform.isWindows) {
    try {
      final safeTitle = _escapePsSingleQuoted(_escapeXml(title));
      final safeBody = _escapePsSingleQuoted(_escapeXml(body));
      final script =
          '[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] > \$null; '
          '[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] > \$null; '
          '\$xml = New-Object Windows.Data.Xml.Dom.XmlDocument; '
          "\$xml.LoadXml('<toast><visual><binding template=\"ToastText02\"><text id=\"1\">$safeTitle</text><text id=\"2\">$safeBody</text></binding></visual></toast>'); "
          '\$toast = New-Object Windows.UI.Notifications.ToastNotification \$xml; '
          "[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('極簡漫畫').Show(\$toast);";
      await Process.start(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-Command',
          script,
        ],
        runInShell: false,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  return false;
}

Future<void> notifyHeadlessComplete({int updatedCount = 0}) async {
  if (!Platform.isAndroid) return;
  try {
    await _bgChannel.invokeMethod<void>(
      'completeBackgroundCheck',
      <String, dynamic>{'updatedCount': updatedCount},
    );
  } catch (_) {}
}
