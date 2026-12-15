import 'package:flutter/material.dart';

/// A clean, custom pill chip that avoids Flutter Web Material `RawChip`
/// CJK text-width truncation when `visualDensity: VisualDensity.compact` is set.
class PillChip extends StatelessWidget {
  const PillChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.leadingIcon,
    this.showCheckmark = false,
    this.fontSize = 12.5,
    this.horizontalPadding = 12,
    this.verticalPadding = 6,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? leadingIcon;
  final bool showCheckmark;
  final double fontSize;
  final double horizontalPadding;
  final double verticalPadding;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bgColor = selected
        ? colorScheme.secondaryContainer
        : colorScheme.surfaceContainerLow;
    final fgColor = selected
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurfaceVariant;
    final borderColor = selected
        ? colorScheme.primary.withValues(alpha: 0.55)
        : colorScheme.outlineVariant;

    return Material(
      color: bgColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: borderColor, width: selected ? 1.2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: horizontalPadding,
            vertical: verticalPadding,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showCheckmark && selected) ...[
                Icon(Icons.check_rounded, size: fontSize + 2, color: fgColor),
                const SizedBox(width: 4),
              ] else if (leadingIcon != null) ...[
                Icon(leadingIcon, size: fontSize + 2, color: fgColor),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: fgColor,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
