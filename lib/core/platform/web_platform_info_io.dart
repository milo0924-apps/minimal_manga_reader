/// Detected client platform when running inside a web browser.
enum WebClientPlatform {
  iosSafari,
  iosOtherBrowser,
  android,
  desktop,
  unknown,
}

/// Non-web stub (Android / iOS / desktop native builds).
class WebPlatformInfo {
  WebPlatformInfo._();

  static WebClientPlatform detectPlatform() => WebClientPlatform.unknown;

  static bool get isStandalonePwa => false;

  static bool get canPromptPwaInstall => false;

  static bool get isWindowsDesktop => false;

  static bool isWindowsUserAgent(String userAgent) =>
      userAgent.toLowerCase().contains('windows');

  static Future<bool> triggerPwaInstall() async => false;

  /// Pure helper for classifying any User-Agent string (unit-testable on VM).
  static WebClientPlatform classifyUserAgent(
    String userAgent, {
    int maxTouchPoints = 0,
  }) {
    final ua = userAgent.toLowerCase();
    if (ua.isEmpty) return WebClientPlatform.unknown;

    final isIos = ua.contains('iphone') ||
        ua.contains('ipad') ||
        ua.contains('ipod') ||
        (ua.contains('macintosh') && maxTouchPoints > 1);
    if (isIos) {
      // Third-party iOS browsers include CriOS (Chrome), FxiOS (Firefox),
      // EdgiOS (Edge), OPiOS (Opera), Line, FBAN/FBAV, etc.
      final isOtherIosBrowser = ua.contains('crios') ||
          ua.contains('fxios') ||
          ua.contains('edgios') ||
          ua.contains('opios') ||
          ua.contains('line/') ||
          ua.contains('fban') ||
          ua.contains('fbav') ||
          ua.contains('instagram');
      return (!isOtherIosBrowser && ua.contains('safari'))
          ? WebClientPlatform.iosSafari
          : WebClientPlatform.iosOtherBrowser;
    }

    if (ua.contains('android')) {
      return WebClientPlatform.android;
    }

    if (ua.contains('windows') ||
        ua.contains('macintosh') ||
        ua.contains('linux') ||
        ua.contains('cros')) {
      return WebClientPlatform.desktop;
    }

    return WebClientPlatform.unknown;
  }
}
