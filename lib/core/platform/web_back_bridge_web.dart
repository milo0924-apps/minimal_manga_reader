import 'dart:js_interop';

import 'package:flutter/foundation.dart';

@JS('window.addEventListener')
external void _addWindowListener(JSString type, JSFunction listener);

@JS('window.removeEventListener')
external void _removeWindowListener(JSString type, JSFunction listener);

@JS('window.history.pushState')
external void _historyPushState(JSAny? data, JSString title);

@JS('window.history.back')
external void _historyBack();

/// Synchronizes Flutter's root [Navigator] stack with the browser's History API
/// on Flutter Web so that clicking the Mouse Side Back button (`XButton1`),
/// Browser Back (`←`), or Keyboard Back (`Alt+←` / `BrowserBack`) pops the
/// current in-app page cleanly instead of leaving the web app.
class WebBackBridge {
  WebBackBridge._();

  static JSFunction? _popStateListener;
  static VoidCallback? _onBrowserBack;
  static int _ignorePopStateCount = 0;

  static void attach(VoidCallback onBrowserBack) {
    detach();
    _onBrowserBack = onBrowserBack;
    _popStateListener = ((JSAny? _) {
      if (_ignorePopStateCount > 0) {
        _ignorePopStateCount--;
        return;
      }
      _onBrowserBack?.call();
    }).toJS;
    _addWindowListener('popstate'.toJS, _popStateListener!);
  }

  static void detach() {
    if (_popStateListener != null) {
      _removeWindowListener('popstate'.toJS, _popStateListener!);
      _popStateListener = null;
    }
    _onBrowserBack = null;
    _ignorePopStateCount = 0;
  }

  static void pushRouteState(int depth) {
    try {
      _historyPushState(depth.toJS, ''.toJS);
    } catch (_) {}
  }

  static void popRouteStateSilently() {
    try {
      _ignorePopStateCount++;
      _historyBack();
    } catch (_) {
      if (_ignorePopStateCount > 0) _ignorePopStateCount--;
    }
  }
}
