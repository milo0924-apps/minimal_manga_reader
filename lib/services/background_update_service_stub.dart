bool get supportsClosedAppBackgroundWork => false;

Future<bool> requestNotificationPermission() async => false;

Future<bool> hasNotificationPermission() async => false;

Future<bool> syncSchedule({
  required bool enabled,
  required int intervalHours,
  required bool wifiOnly,
  bool forceUpdate = false,
}) async =>
    false;

Future<bool> enqueueBackgroundTest({int delaySeconds = 10}) async => false;

Future<Map<String, dynamic>?> getBackgroundStatus() async => null;

Future<void> recordRunResult({
  required String status,
  required String summary,
}) async {}

void registerInProcessHandler(
  Future<void> Function({required bool isTest})? handler,
) {}

Future<bool> isBackgroundTestRun() async => false;

Future<String?> getHeadlessHiveDirectory() async => null;

Future<bool> showUpdateNotification({
  required String title,
  required String body,
  int count = 1,
  bool isTest = false,
}) async =>
    false;

Future<void> notifyHeadlessComplete({int updatedCount = 0}) async {}
