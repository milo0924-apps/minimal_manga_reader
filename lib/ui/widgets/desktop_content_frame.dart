import 'package:flutter/material.dart';

/// Centers page content within a comfortable maximum width on wide desktop
/// and ultrawide monitors (e.g. 2560px / 3440px) while remaining edge-to-edge
/// on phones and tablets.
class DesktopContentFrame extends StatelessWidget {
  const DesktopContentFrame({
    super.key,
    required this.child,
    this.maxWidth = 1320,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
