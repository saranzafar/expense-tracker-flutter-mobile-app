import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';

/// Shows nothing for the first [delay], then reveals [child].
///
/// These are local SQLite reads that return in single-digit milliseconds. A
/// spinner shown for 8ms is not information — it is a flash. Suppressing it
/// below the perception threshold makes the app feel *faster*, not slower,
/// because nothing visibly churns.
///
/// The delay starts once, when this widget is first mounted. It used to be a
/// `FutureBuilder` over a `Future.delayed` made in `build()`, so every
/// rebuild of the parent (another provider emitting while the page loads)
/// handed it a new future and restarted the wait. A loading page that kept
/// rebuilding stayed blank instead of showing its skeleton.
class DelayedVisible extends StatefulWidget {
  const DelayedVisible({
    super.key,
    required this.child,
    this.delay = AppMotion.fast,
  });

  final Widget child;
  final Duration delay;

  @override
  State<DelayedVisible> createState() => _DelayedVisibleState();
}

class _DelayedVisibleState extends State<DelayedVisible> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    if (widget.delay <= Duration.zero) {
      _visible = true;
    } else {
      _timer = Timer(widget.delay, () {
        if (mounted) setState(() => _visible = true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _visible
      ? FadeIn(duration: AppMotion.fast, child: widget.child)
      : const SizedBox.shrink();
}

/// A single grey bar, pulsing.
///
/// Skeletons say "here is the shape of what's coming"; a spinner only says
/// "wait". Colours come from the palette, so this composes with the dark ramp
/// rather than hard-coding a grey.
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({
    super.key,
    required this.width,
    required this.height,
    this.radius = AppRadii.chip,
  });

  final double width;
  final double height;
  final double radius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: AppMotion.pulse,
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The neutral fill pulsing toward transparent: the same grey the real
    // glyph tiles and chips use, so the skeleton reads as their shape.
    final base = context.palette.fill;
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: base.withValues(alpha: base.a * (0.45 + 0.55 * _pulse.value)),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

/// Placeholder rows shaped like `AppListRow`: a 32dp tile, a title bar, a
/// detail line and an amount, at the row's paddings.
class SkeletonRows extends StatelessWidget {
  const SkeletonRows({super.key, this.rows = 5});

  final int rows;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < rows; i++)
        Padding(
          padding: const EdgeInsets.symmetric(
            vertical: AppSpacing.md,
            horizontal: AppSpacing.md,
          ),
          child: Row(
            children: [
              const SkeletonBox(
                width: 32,
                height: 32,
                radius: AppRadii.inner / 2,
              ),
              const SizedBox(width: AppSpacing.snug),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: 150 - (i % 3) * 24, height: 13, radius: 4),
                  const SizedBox(height: AppSpacing.tight),
                  const SkeletonBox(width: 92, height: 10, radius: 4),
                ],
              ),
              const Spacer(),
              const SkeletonBox(width: 64, height: 13, radius: 4),
            ],
          ),
        ),
    ],
  );
}
