import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Internal [TransformationController] that can synchronously drop unwanted
/// mutations triggered by [InteractiveViewer._receivedPointerSignal] during a
/// plain mouse-wheel [PointerScrollEvent].
class _WheelGuardedTransformationController extends TransformationController {
  _WheelGuardedTransformationController([super.value]);

  bool blockMutations = false;

  @override
  set value(Matrix4 newValue) {
    if (blockMutations) return;
    super.value = newValue;
  }
}

/// Drop-in [InteractiveViewer] wrapper that keeps native 2-finger pinch-to-zoom
/// ALWAYS enabled (even when `panEnabled == false` and double-tap zoom is
/// disabled) while guaranteeing plain mouse wheel scrolling (up OR down) NEVER
/// zooms the viewport.
///
/// Why this works cleanly without disabling `scaleEnabled`:
/// - Previously, toggling `scaleEnabled` dynamically on the 2nd touch pointer
///   meant `InteractiveViewer` still had `scaleEnabled: false` during initial
///   pinch gesture recognition whenever `panEnabled == false` (scale == 1.0x),
///   so turning off double-tap zoom broke 2-finger pinch zoom.
/// - Instead, we keep `InteractiveViewer(scaleEnabled: true)` at all times and
///   exploit Flutter's inner-to-outer [PointerSignalEvent] dispatch order:
///   1. Inner `Listener(HitTestBehavior.opaque)` runs BEFORE `InteractiveViewer`
///      and arms `blockMutations = true` for plain mouse wheel scrolls (no Ctrl).
///   2. `InteractiveViewer._receivedPointerSignal` tries to scale the internal
///      controller, which silently ignores the mutation with zero rebuilds.
///   3. Outer `Listener` runs synchronously right AFTER `InteractiveViewer` and
///      resets `blockMutations = false` before `pointerSignalResolver` runs
///      `onMouseWheelScroll` or the inner scrollable.
/// - Holding `Ctrl + Wheel` leaves `blockMutations == false` so intentional
///   desktop zoom continues to work.
class NoWheelZoomInteractiveViewer extends StatefulWidget {
  const NoWheelZoomInteractiveViewer({
    super.key,
    required this.child,
    this.transformationController,
    this.minScale = 1.0,
    this.maxScale = 4.0,
    this.panEnabled = true,
    this.onMouseWheelScroll,
    this.onMultiTouchChanged,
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

  /// Optional callback fired whenever active touch/stylus pointers transition
  /// between `< 2` and `>= 2` (useful to pause inner `ListView` vertical drag
  /// during a 2-finger pinch).
  final ValueChanged<bool>? onMultiTouchChanged;

  @override
  State<NoWheelZoomInteractiveViewer> createState() =>
      _NoWheelZoomInteractiveViewerState();
}

class _NoWheelZoomInteractiveViewerState
    extends State<NoWheelZoomInteractiveViewer> {
  late final _WheelGuardedTransformationController _internalController;
  final Set<int> _activeTouchPointers = <int>{};
  bool _syncingFromExternal = false;
  bool _syncingFromInternal = false;

  @override
  void initState() {
    super.initState();
    _internalController = _WheelGuardedTransformationController(
      widget.transformationController?.value.clone(),
    );
    _internalController.addListener(_onInternalTransformChanged);
    widget.transformationController?.addListener(_onExternalTransformChanged);
  }

  @override
  void didUpdateWidget(covariant NoWheelZoomInteractiveViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transformationController != widget.transformationController) {
      oldWidget.transformationController
          ?.removeListener(_onExternalTransformChanged);
      widget.transformationController?.addListener(_onExternalTransformChanged);
      if (widget.transformationController != null) {
        _syncFromExternal(widget.transformationController!.value);
      }
    }
  }

  @override
  void dispose() {
    widget.transformationController
        ?.removeListener(_onExternalTransformChanged);
    _internalController.removeListener(_onInternalTransformChanged);
    _internalController.dispose();
    super.dispose();
  }

  void _syncFromExternal(Matrix4 value) {
    if (_syncingFromInternal) return;
    if (_internalController.value == value) return;
    _syncingFromExternal = true;
    final wasBlocked = _internalController.blockMutations;
    _internalController.blockMutations = false;
    try {
      _internalController.value = value.clone();
    } finally {
      _internalController.blockMutations = wasBlocked;
      _syncingFromExternal = false;
    }
  }

  void _onExternalTransformChanged() {
    final ext = widget.transformationController;
    if (ext == null) return;
    _syncFromExternal(ext.value);
  }

  void _onInternalTransformChanged() {
    if (_syncingFromExternal) return;
    final ext = widget.transformationController;
    if (ext == null) return;
    if (ext.value == _internalController.value) return;
    _syncingFromInternal = true;
    try {
      ext.value = _internalController.value.clone();
    } finally {
      _syncingFromInternal = false;
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind == PointerDeviceKind.touch ||
        event.kind == PointerDeviceKind.stylus) {
      final wasMulti = _activeTouchPointers.length >= 2;
      _activeTouchPointers.add(event.pointer);
      if (!wasMulti && _activeTouchPointers.length >= 2) {
        widget.onMultiTouchChanged?.call(true);
      }
    }
  }

  void _onPointerRelease(PointerEvent event) {
    final wasMulti = _activeTouchPointers.length >= 2;
    if (_activeTouchPointers.remove(event.pointer) &&
        wasMulti &&
        _activeTouchPointers.length < 2) {
      widget.onMultiTouchChanged?.call(false);
    }
  }

  void _onInnerPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent &&
        !HardwareKeyboard.instance.isControlPressed) {
      _internalController.blockMutations = true;
      // Belt-and-suspenders release in case outer listener is ever skipped.
      scheduleMicrotask(() {
        _internalController.blockMutations = false;
      });
      if (widget.onMouseWheelScroll != null) {
        GestureBinding.instance.pointerSignalResolver.register(
          event,
          (PointerSignalEvent resolved) {
            widget.onMouseWheelScroll!(resolved as PointerScrollEvent);
          },
        );
      }
    }
  }

  void _onOuterPointerSignal(PointerSignalEvent event) {
    if (_internalController.blockMutations) {
      _internalController.blockMutations = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final inner = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerSignal: _onInnerPointerSignal,
      child: widget.child,
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerUp: _onPointerRelease,
      onPointerCancel: _onPointerRelease,
      onPointerSignal: _onOuterPointerSignal,
      child: InteractiveViewer(
        transformationController: _internalController,
        minScale: widget.minScale,
        maxScale: widget.maxScale,
        panEnabled: widget.panEnabled,
        scaleEnabled: true,
        trackpadScrollCausesScale: false,
        child: inner,
      ),
    );
  }
}
