import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Reliable cross-platform screen orientation controller.
///
/// Why a native Android MethodChannel is needed alongside [SystemChrome]:
/// Calling `SystemChrome.setPreferredOrientations([landscapeLeft, landscapeRight])`
/// maps to `ActivityInfo.SCREEN_ORIENTATION_USER_LANDSCAPE` on Android, which
/// Samsung One UI (Galaxy Z Fold 6 unfolded inner screen) ignores whenever
/// system Auto-Rotate is turned off. Calling `Activity.setRequestedOrientation`
/// with explicit `SCREEN_ORIENTATION_LANDSCAPE` / `SCREEN_ORIENTATION_PORTRAIT`
/// forces immediate 90-degree rotation reliably on both cover & unfolded displays.
class ScreenOrientationHelper {
  ScreenOrientationHelper._();

  static const MethodChannel _channel =
      MethodChannel('minimal_manga_reader/external_url');

  static Future<void> setLandscape() async {
    if (kIsWeb) return;
    await _invokeNative('landscape');
    // Single landscapeLeft maps to SCREEN_ORIENTATION_LANDSCAPE (not USER_LANDSCAPE).
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
    ]);
  }

  static Future<void> setPortrait() async {
    if (kIsWeb) return;
    await _invokeNative('portrait');
    await SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
    ]);
  }

  static Future<void> reset() async {
    if (kIsWeb) return;
    await _invokeNative('unspecified');
    await SystemChrome.setPreferredOrientations(const []);
  }

  static Future<void> _invokeNative(String mode) async {
    try {
      await _channel.invokeMethod<bool>('setOrientation', {'mode': mode});
    } on MissingPluginException {
      // Widget tests or iOS/desktop without custom Android channel.
    } catch (_) {}
  }
}
