import 'package:flutter/foundation.dart';

/// No-op native implementation of [WebBackBridge].
/// On Android/iOS/Desktop, mouse & keyboard back inputs are handled directly by
/// `GlobalBackInputScope` without needing browser History API synchronization.
class WebBackBridge {
  WebBackBridge._();

  static void attach(VoidCallback onBrowserBack) {}

  static void detach() {}

  static void pushRouteState(int depth) {}

  static void popRouteStateSilently() {}
}
