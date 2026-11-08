import 'package:flutter/material.dart';

import '../theme.dart';

/// Grows the hit area of a small tappable (a text link, a 20dp glyph) to the
/// 48dp minimum without touching how the child looks.
///
/// The child is centred (or aligned by [alignment]) inside the larger box and
/// the whole box is tappable, including its transparent margin. Pass [label]
/// for icon-only children so screen readers have something to say; leave it
/// null when the child already contains text.
class TapTarget extends StatelessWidget {
  const TapTarget({
    super.key,
    required this.onTap,
    required this.child,
    this.label,
    this.alignment = Alignment.center,
    this.minWidth = AppSpacing.tapTarget,
  });

  final VoidCallback? onTap;
  final Widget child;
  final String? label;
  final AlignmentGeometry alignment;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: minWidth,
            minHeight: AppSpacing.tapTarget,
          ),
          child: Align(
            alignment: alignment,
            widthFactor: 1,
            heightFactor: 1,
            child: child,
          ),
        ),
      ),
    );
  }
}
