import 'dart:js_interop';

/// Detected client platform when running inside a web browser.
enum WebClientPlatform {
  iosSafari,
  iosOtherBrowser,
  android,
  desktop,
  unknown,
}

@JS('navigator.userAgent')
external JSString? get _jsUserAgent;

@JS('navigator.maxTouchPoints')
external JSNumber? get _jsMaxTouchPoints;

@JS('navigator.standalone')
external JSBoolean? get _jsIosStandalone;

@JS('window.__mmrIsStandalone')
external JSBoolean? _jsIsStandalone();

@JS('window.__mmrCanInstallPwa')
external JSBoolean? _jsCanInstallPwa();

@JS('window.__mmrTriggerInstallPwa')
external JSPromise<JSBoolean>? _jsTriggerInstallPwa();

/// Web implementation reading browser User-Agent, PWA standalone state, and
/// Chromium `beforeinstallprompt` install hook registered in `web/index.html`.
class WebPlatformInfo {
  WebPlatformInfo._();

  static WebClientPlatform detectPlatform() {
    try {
      final ua = _jsUserAgent?.toDart ?? '';
      final touchPoints = _jsMaxTouchPoints?.toDartInt ?? 0;
      return classifyUserAgent(ua, maxTouchPoints: touchPoints);
    } catch (_) {
      return WebClientPlatform.unknown;
    }
  }

  static bool get isStandalonePwa {
    try {
      if (_jsIosStandalone?.toDart == true) return true;
      return _jsIsStandalone()?.toDart == true;
    } catch (_) {
      return false;
    }
  }

  static bool get canPromptPwaInstall {
    try {
      return _jsCanInstallPwa()?.toDart == true;
    } catch (_) {
      return false;
    }
  }

  static bool get isWindowsDesktop {
    try {
      return isWindowsUserAgent(_jsUserAgent?.toDart ?? '');
    } catch (_) {
      return false;
    }
  }

  static bool isWindowsUserAgent(String userAgent) =>
      userAgent.toLowerCase().contains('windows');

  static Future<bool> triggerPwaInstall() async {
    try {
      final promise = _jsTriggerInstallPwa();
      if (promise == null) return false;
      final res = await promise.toDart;
      return res.toDart;
    } catch (_) {
      return false;
    }
  }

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
