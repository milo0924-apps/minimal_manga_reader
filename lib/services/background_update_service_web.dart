import 'dart:js_interop';

@JS('window.__mmrHasNotificationPermission')
external JSBoolean? _jsHasNotificationPermission();

@JS('window.__mmrRequestNotificationPermission')
external JSPromise<JSBoolean>? _jsRequestNotificationPermission();

@JS('window.__mmrShowWebNotification')
external JSBoolean? _jsShowWebNotification(JSString title, JSString body);

bool get supportsClosedAppBackgroundWork => false;

Future<bool> requestNotificationPermission() async {
  try {
    final promise = _jsRequestNotificationPermission();
    if (promise == null) return false;
    final res = await promise.toDart;
    return res.toDart;
  } catch (_) {
    return false;
  }
}

Future<bool> hasNotificationPermission() async {
  try {
    return _jsHasNotificationPermission()?.toDart == true;
  } catch (_) {
    return false;
  }
}

Future<bool> syncSchedule({
  required bool enabled,
  required int intervalHours,
  required bool wifiOnly,
  bool forceUpdate = false,
}) async =>
    true;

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
}) async {
  try {
    return _jsShowWebNotification(title.toJS, body.toJS)?.toDart == true;
  } catch (_) {
    return false;
  }
}

Future<void> notifyHeadlessComplete({int updatedCount = 0}) async {}
