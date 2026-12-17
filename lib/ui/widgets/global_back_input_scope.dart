import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Global back-navigation coordinator that MUST wrap [MaterialApp] so its
/// [WidgetsBindingObserver.didPopRoute] runs *before* [WidgetsApp]'s default
/// handler.
///
/// Design notes (especially for Flutter Web):
/// - [MaterialApp] (without `Router`) uses Flutter Web's built-in
///   `SingleEntryBrowserHistory`, which maintains `[origin] -> [flutter]` in
///   `window.history` and translates Browser Back (`←`) and Mouse Side Back
///   (`XButton1`) into `SystemChannels.navigation` `'popRoute'`.
/// - We intentionally NEVER call `window.history.pushState` manually, because
///   pushing foreign history states causes `SingleEntryBrowserHistory` to emit
///   `pushRoute('/')` and jump straight to the Home screen.
/// - Instead, we let `SingleEntryBrowserHistory` drive `didPopRoute()` on Web
///   and deduplicate cross-source events (e.g. a browser firing both `keydown`
///   and `popstate` for `Alt+←` or `BrowserBack`) so every Back click always
///   pops **at most one** route.
///
/// Supported Back triggers:
/// - Browser Back (`←`) & Android system Back (via `didPopRoute`)
/// - Mouse side Back button (`kBackMouseButton` / `XButton1`): native via
///   `Listener.onPointerDown`, Web via browser `popstate` -> `didPopRoute`
/// - Dedicated keyboard Back keys (`BrowserBack`, `GoBack`)
/// - Desktop browser Back shortcuts (`Alt + ←`, `Meta + ←`)
/// - `Backspace` when no text field (`EditableText`) is currently focused
/// - `Escape` fallback when the active page/dialog did not consume it
class GlobalBackInputScope extends StatefulWidget {
  const GlobalBackInputScope({
    super.key,
    required this.navigatorKey,
    required this.child,
    this.canHandleRootBack,
    this.crossSourceDedupWindow = const Duration(milliseconds: 250),
    this.clock = DateTime.now,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  /// Optional callback returning `true` when the root route (e.g. `HomeScreen`
  /// with tab history) can consume a Back action via its own [PopScope].
  final bool Function()? canHandleRootBack;

  /// Window within which a duplicate back event from a different input source
  /// (e.g. `keydown` + browser `popstate` for the same `Alt+←` press) is
  /// absorbed to prevent double-popping.
  final Duration crossSourceDedupWindow;

  /// Injectable clock for deterministic unit/widget testing.
  final DateTime Function() clock;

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

enum _BackTriggerSource {
  systemPopRoute,
  directInput,
}

class _GlobalBackInputScopeState extends State<GlobalBackInputScope>
    with WidgetsBindingObserver {
  bool _isPopping = false;
  DateTime? _lastSystemPopAt;
  DateTime? _lastDirectInputPopAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _isEditingText() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _isDuplicateFromOtherSource(_BackTriggerSource incoming, DateTime now) {
    final otherTimestamp = incoming == _BackTriggerSource.systemPopRoute
        ? _lastDirectInputPopAt
        : _lastSystemPopAt;
    if (otherTimestamp == null) return false;
    return now.difference(otherTimestamp) < widget.crossSourceDedupWindow;
  }

  /// Intercepts system / browser `popRoute` before [WidgetsApp] so we can:
  /// 1. Pop exactly ONE route cleanly via `navigator.maybePop()`, and
  /// 2. Absorb duplicate browser `popstate` events fired right after a
  ///    keyboard Back shortcut (`Alt+←`, `BrowserBack`).
  @override
  Future<bool> didPopRoute() async {
    final now = widget.clock();
    if (_isDuplicateFromOtherSource(_BackTriggerSource.systemPopRoute, now)) {
      return true;
    }
    if (_isPopping) {
      return true;
    }
    final nav = widget.navigatorKey.currentState;
    if (nav == null) return false;

    final canPopRoute = nav.canPop();
    final canPopRoot = widget.canHandleRootBack?.call() ?? false;
    if (!canPopRoute && !canPopRoot) {
      return false;
    }

    _isPopping = true;
    _lastSystemPopAt = now;
    try {
      return await nav.maybePop();
    } finally {
      _isPopping = false;
    }
  }

  bool _triggerDirectBack() {
    final now = widget.clock();
    if (_isDuplicateFromOtherSource(_BackTriggerSource.directInput, now)) {
      return true;
    }
    final nav = widget.navigatorKey.currentState;
    if (nav == null) return false;

    final canPopRoute = nav.canPop();
    final canPopRoot = widget.canHandleRootBack?.call() ?? false;
    if (!canPopRoute && !canPopRoot) {
      return false;
    }
    if (_isPopping) return true;

    _isPopping = true;
    _lastDirectInputPopAt = now;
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
    return _triggerDirectBack();
  }

  void _handlePointerDown(PointerDownEvent event) {
    if ((event.buttons & kBackMouseButton) == 0) return;
    // On Web, desktop browsers natively translate Mouse Side Back (XButton1)
    // into browser Back (`popstate`), which Flutter Web's
    // `SingleEntryBrowserHistory` forwards to `didPopRoute()`. Handling
    // `onPointerDown` here as well could double-pop if the button is held.
    if (kIsWeb) return;
    _triggerDirectBack();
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
              _triggerDirectBack();
            }
          },
        },
        child: widget.child,
      ),
    );
  }
}
