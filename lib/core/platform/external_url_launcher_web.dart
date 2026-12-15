import 'dart:js_interop';

@JS('window.open')
external JSAny? _windowOpen(JSString url, JSString target);

/// Web implementation opening external links in a new browser tab (iOS Safari / Chrome).
class ExternalUrlLauncher {
  ExternalUrlLauncher._();

  static Future<bool> openUrl(String url) async {
    try {
      _windowOpen(url.toJS, '_blank'.toJS);
      return true;
    } catch (_) {
      return false;
    }
  }
}
