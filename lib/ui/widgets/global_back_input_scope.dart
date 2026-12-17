import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/platform/web_back_bridge.dart';

/// Tracks pushed routes on the root [Navigator] and keeps Web browser History
/// synchronized so Mouse Back (`XButton1`), Browser Back (`←`), and Keyboard
/// Back shortcuts pop in-app routes instead of navigating away from the app.
class GlobalBackNavigatorObserver extends NavigatorObserver {
  int _pushedDepth = 0;
  bool _handlingBrowserPop = false;

  int get pushedDepth => _pushedDepth;

  void handleBrowserPop(GlobalKey<NavigatorState> navigatorKey) {
    if (_pushedDepth <= 0) return;
    final nav = navigatorKey.currentState;
    if (nav == null || !nav.canPop()) {
      _pushedDepth = 0;
      return;
    }
    _handlingBrowserPop = true;
    _pushedDepth = (_pushedDepth - 1).clamp(0, 9999);
    nav.maybePop().whenComplete(() {
      _handlingBrowserPop = false;
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (previousRoute == null) return; // Ignore initial root route.
    _pushedDepth++;
    if (kIsWeb) {
      WebBackBridge.pushRouteState(_pushedDepth);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (previousRoute == null) return;
    if (_handlingBrowserPop) return;
    if (_pushedDepth > 0) {
      _pushedDepth--;
      if (kIsWeb) {
        WebBackBridge.popRouteStateSilently();
      }
    }
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    if (previousRoute != null && _pushedDepth > 0) {
      _pushedDepth--;
    }
  }
}

/// Global input wrapper mounted in `MaterialApp.builder` that turns keyboard
/// and mouse "Back" buttons on ANY page into in-app `Navigator.maybePop()`:
/// - Mouse side Back button (`kBackMouseButton` / `XButton1`) on Native & Web
/// - Dedicated keyboard Back keys (`BrowserBack`, `GoBack`)
/// - Desktop browser Back shortcuts (`Alt + ←`, `Meta + ←`)
/// - `Backspace` when no text field (`EditableText`) is currently focused
/// - `Escape` fallback when the active page did not consume it
class GlobalBackInputScope extends StatefulWidget {
  const GlobalBackInputScope({
    super.key,
    required this.navigatorKey,
    required this.observer,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalBackNavigatorObserver observer;
  final Widget child;

  /// Pure helper for deterministic unit testing of keyboard Back bindings.
  static bool isKeyboardBackShortcut({
    required LogicalKeyboardKey key,
    required bool isAltPressed,
    required bool isMetaPressed,
    required bool isControlPressed,
    required bool isEditingText,
  }) {
    if (key == LogicalKeyboardKey.browserBack ||
        key == LogicalKeyboardKey.goBack) {
      return true;
    }
    if (key == LogicalKeyboardKey.arrowLeft &&
        (isAltPressed || isMetaPressed) &&
        !isControlPressed) {
      return true;
    }
    if (key == LogicalKeyboardKey.backspace &&
        !isEditingText &&
        !isAltPressed &&
        !isMetaPressed &&
        !isControlPressed) {
      return true;
    }
    return false;
  }

  @override
  State<GlobalBackInputScope> createState() => _GlobalBackInputScopeState();
}

class _GlobalBackInputScopeState extends State<GlobalBackInputScope> {
  bool _isPopping = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    if (kIsWeb) {
      WebBackBridge.attach(
        () => widget.observer.handleBrowserPop(widget.navigatorKey),
      );
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    if (kIsWeb) {
      WebBackBridge.detach();
    }
    super.dispose();
  }

  bool _isEditingText() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _triggerBack() {
    final nav = widget.navigatorKey.currentState;
    if (nav == null || !nav.canPop()) return false;
    if (_isPopping) return true;
    _isPopping = true;
    nav.maybePop().whenComplete(() {
      _isPopping = false;
    });
    return true;
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final hw = HardwareKeyboard.instance;
    final shouldBack = GlobalBackInputScope.isKeyboardBackShortcut(
      key: event.logicalKey,
      isAltPressed: hw.isAltPressed,
      isMetaPressed: hw.isMetaPressed,
      isControlPressed: hw.isControlPressed,
      isEditingText: _isEditingText(),
    );
    if (!shouldBack) return false;
    return _triggerBack();
  }

  void _handlePointerDown(PointerDownEvent event) {
    if ((event.buttons & kBackMouseButton) == 0) return;
    // On Web, desktop browsers natively translate Mouse Back (XButton1) into
    // `popstate`, which WebBackBridge handles while keeping History in sync.
    if (kIsWeb && widget.observer.pushedDepth > 0) return;
    _triggerBack();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _handlePointerDown,
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (!_isEditingText()) {
              _triggerBack();
            }
          },
        },
        child: widget.child,
      ),
    );
  }
}
