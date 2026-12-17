import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Drop-in [InteractiveViewer] wrapper that guarantees plain mouse wheel
/// scrolling (up OR down) NEVER triggers zoom.
///
/// Why this is required in Flutter:
/// Flutter's built-in [InteractiveViewer._receivedPointerSignal] scales on
/// every [PointerScrollEvent] unconditionally without consulting
/// [GestureBinding.instance.pointerSignalResolver], so scrolling UP (`dy < 0`)
/// zooms the viewport even when an inner [ListView] or [Listener] already
/// claimed the scroll event.
///
/// Solution: keep `InteractiveViewer.scaleEnabled` disabled for plain mouse
/// input and enable it dynamically only while:
/// - a touch/stylus pointer is active (preserving native 2-finger pinch zoom), or
/// - the Control key is held (preserving intentional Ctrl+Wheel zoom on desktop).
/// Double-tap zoom mutates [TransformationController] directly and works in all modes.
class NoWheelZoomInteractiveViewer extends StatefulWidget {
  const NoWheelZoomInteractiveViewer({
    super.key,
    required this.child,
    this.transformationController,
    this.minScale = 1.0,
    this.maxScale = 4.0,
    this.panEnabled = true,
    this.onMouseWheelScroll,
  });

  final Widget child;
  final TransformationController? transformationController;
  final double minScale;
  final double maxScale;
  final bool panEnabled;

  /// Optional callback invoked when a plain mouse wheel [PointerScrollEvent]
  /// (without Ctrl pressed) is NOT claimed by a deeper scrollable descendant
  /// (e.g. cursor in the side margins of Webtoon mode, or anywhere in Manga mode).
  final ValueChanged<PointerScrollEvent>? onMouseWheelScroll;

  @override
  State<NoWheelZoomInteractiveViewer> createState() =>
      _NoWheelZoomInteractiveViewerState();
}

class _NoWheelZoomInteractiveViewerState
    extends State<NoWheelZoomInteractiveViewer> {
  final Set<int> _activeTouchPointers = <int>{};
  bool _isCtrlPressed = false;

  bool get _allowScale =>
      _activeTouchPointers.length >= 2 || widget.panEnabled || _isCtrlPressed;

  @override
  void initState() {
    super.initState();
    _isCtrlPressed = HardwareKeyboard.instance.isControlPressed;
    HardwareKeyboard.instance.addHandler(_handleKeyEvent);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    final ctrl = HardwareKeyboard.instance.isControlPressed;
    if (ctrl != _isCtrlPressed && mounted) {
      setState(() => _isCtrlPressed = ctrl);
    }
    return false;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.touch ||
        event.kind == PointerDeviceKind.stylus) {
      final wasMulti = _activeTouchPointers.length >= 2;
      _activeTouchPointers.add(event.pointer);
      if (!wasMulti && _activeTouchPointers.length >= 2 && mounted) {
        setState(() {});
      }
    }
  }

  void _onPointerRelease(PointerEvent event) {
    final wasMulti = _activeTouchPointers.length >= 2;
    if (_activeTouchPointers.remove(event.pointer) &&
        wasMulti &&
        _activeTouchPointers.length < 2 &&
        mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget inner = widget.child;
    if (widget.onMouseWheelScroll != null) {
      inner = Listener(
        behavior: HitTestBehavior.translucent,
        onPointerSignal: (event) {
          if (event is PointerScrollEvent &&
              !HardwareKeyboard.instance.isControlPressed) {
            GestureBinding.instance.pointerSignalResolver.register(
              event,
              (PointerSignalEvent resolved) {
                widget.onMouseWheelScroll!(resolved as PointerScrollEvent);
              },
            );
          }
        },
        child: inner,
      );
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerUp: _onPointerRelease,
      onPointerCancel: _onPointerRelease,
      child: InteractiveViewer(
        transformationController: widget.transformationController,
        minScale: widget.minScale,
        maxScale: widget.maxScale,
        panEnabled: widget.panEnabled,
        scaleEnabled: _allowScale,
        trackpadScrollCausesScale: false,
        child: inner,
      ),
    );
  }
}
