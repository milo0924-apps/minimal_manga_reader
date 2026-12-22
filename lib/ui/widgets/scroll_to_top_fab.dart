import 'package:flutter/material.dart';

/// Compact floating "back to top" button shown in the bottom-right corner once
/// the attached [ScrollController] has scrolled past [showOffset] pixels.
///
/// Safely handles `ScrollController` detach/re-attach transitions (e.g. when a
/// screen switches between Grid and Detailed List layouts).
class ScrollToTopFab extends StatefulWidget {
  const ScrollToTopFab({
    super.key,
    required this.controller,
    this.showOffset = 320.0,
    this.tooltip = '回到頂端',
    this.buttonKey,
  });

  final ScrollController controller;
  final double showOffset;
  final String tooltip;
  final Key? buttonKey;

  @override
  State<ScrollToTopFab> createState() => _ScrollToTopFabState();
}

class _ScrollToTopFabState extends State<ScrollToTopFab> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScrollChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onScrollChanged();
    });
  }

  @override
  void didUpdateWidget(covariant ScrollToTopFab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScrollChanged);
      widget.controller.addListener(_onScrollChanged);
      _onScrollChanged();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScrollChanged);
    super.dispose();
  }

  void _onScrollChanged() {
    final c = widget.controller;
    final nextVisible = c.hasClients &&
        c.positions.length == 1 &&
        c.position.pixels > widget.showOffset;
    if (nextVisible != _visible && mounted) {
      setState(() => _visible = nextVisible);
    }
  }

  void _scrollToTop() {
    final c = widget.controller;
    if (!c.hasClients || c.positions.isEmpty) return;
    c.animateTo(
      0.0,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return IgnorePointer(
      ignoring: !_visible,
      child: AnimatedOpacity(
        opacity: _visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 180),
        child: AnimatedScale(
          scale: _visible ? 1.0 : 0.8,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: FloatingActionButton.small(
            key: widget.buttonKey,
            heroTag: null,
            tooltip: widget.tooltip,
            elevation: 3,
            backgroundColor: colorScheme.secondaryContainer.withValues(alpha: 0.92),
            foregroundColor: colorScheme.onSecondaryContainer,
            onPressed: _scrollToTop,
            child: const Icon(Icons.keyboard_arrow_up_rounded, size: 22),
          ),
        ),
      ),
    );
  }
}
