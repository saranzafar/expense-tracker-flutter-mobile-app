import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// One row of a numbered vertical timeline: a dot on a rail, content beside it.
///
/// Shared by the loan and project detail pages, which had two copies of the
/// same layout built on `IntrinsicHeight`. That widget measures every child
/// twice, and both pages built all their rows eagerly, so cost grew with the
/// square of the history. Here the rail is a [CustomPaint] filling a [Stack]
/// behind the row, so the row's own height decides how long the rail is and no
/// intrinsic pass is needed. That also makes it safe in a lazy `SliverList`.
///
/// Pass [stepNumber] for a filled, numbered dot, or leave it null for the
/// hollow "what's still to come" ring. [isLast] drops the rail below the dot.
///
/// [child] owns its own bottom padding, because the rail runs to the bottom of
/// the row and that padding is what sets the gap between steps.
class TimelineStep extends StatelessWidget {
  const TimelineStep({
    super.key,
    required this.child,
    this.stepNumber,
    this.isLast = false,
  });

  final Widget child;
  final int? stepNumber;
  final bool isLast;

  static const double _railWidth = 32;
  static const double _dot = 20;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final number = stepNumber;

    final dot = number == null
        ? Container(
            width: _dot,
            height: _dot,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: p.separator, width: 2),
            ),
          )
        : Container(
            width: _dot,
            height: _dot,
            decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
            child: Center(
              child: Text(
                '$number',
                style: TextStyle(
                  color: p.onAccent,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          );

    return Stack(
      children: [
        if (!isLast && number != null)
          Positioned.fill(
            child: CustomPaint(
              painter: _RailPainter(p.accent.withValues(alpha: 0.3)),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: _railWidth,
              height: _dot,
              child: Center(child: dot),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: child),
          ],
        ),
      ],
    );
  }
}

/// A 2px line centred in the 32px rail, from just under the dot to just above
/// the next row's dot (4px breathing room each end, as the old `Expanded`
/// container's vertical margin gave).
class _RailPainter extends CustomPainter {
  const _RailPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const top = TimelineStep._dot + 4;
    final bottom = size.height - 4;
    if (bottom <= top) return;
    const x = TimelineStep._railWidth / 2;
    canvas.drawRect(
      Rect.fromLTRB(x - 1, top, x + 1, bottom),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_RailPainter old) => old.color != color;
}
