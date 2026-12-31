bool get supportsClosedAppBackgroundWork => false;

Future<bool> requestNotificationPermission() async => false;

Future<bool> hasNotificationPermission() async => false;

Future<bool> syncSchedule({
  required bool enabled,
  required int intervalHours,
  required bool wifiOnly,
}) async =>
    false;

Future<bool> showUpdateNotification({
  required String title,
  required String body,
  int count = 1,
}) async =>
    false;

Future<void> notifyHeadlessComplete({int updatedCount = 0}) async {}
