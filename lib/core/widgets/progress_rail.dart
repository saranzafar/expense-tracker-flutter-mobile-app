import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../motion.dart';
import '../theme.dart';

/// A thin progress rail: an ink bar over a hairline track.
///
/// The bar is a horizontal scale (no relayout per frame) that moves on
/// [AppSprings.sheet] whenever [value] changes, and grows from zero on first
/// build unless [animateOnMount] is false. Reduced motion: it jumps.
class ProgressRail extends StatefulWidget {
  const ProgressRail({
    super.key,
    required this.value,
    this.color,
    this.trackColor,
    this.thickness = 2,
    this.animateOnMount = true,
    this.semanticsLabel,
  });

  /// 0–1; clamped.
  final double value;

  /// Defaults to `palette.label`.
  final Color? color;

  /// Defaults to `palette.hairline`.
  final Color? trackColor;
  final double thickness;
  final bool animateOnMount;
  final String? semanticsLabel;

  @override
  State<ProgressRail> createState() => ProgressRailState();
}

class ProgressRailState extends State<ProgressRail>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: widget.animateOnMount ? 0 : widget.value.clamp(0.0, 1.0),
  );

  /// The bar's current scale, for tests.
  @visibleForTesting
  double get scale => _c.value;

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _go();
    }
  }

  @override
  void didUpdateWidget(covariant ProgressRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) _go();
  }

  void _go() {
    final target = widget.value.clamp(0.0, 1.0);
    if (_c.value == target) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = target;
    } else {
      _c.animateWith(
        SpringSimulation(AppSprings.sheet, _c.value, target, _c.velocity),
      );
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final radius = BorderRadius.all(Radius.circular(widget.thickness / 2));
    final pct = (widget.value.clamp(0.0, 1.0) * 100).round();
    return Semantics(
      label: widget.semanticsLabel,
      value: '$pct%',
      child: SizedBox(
        height: widget.thickness,
        child: ClipRRect(
          borderRadius: radius,
          child: DecoratedBox(
            decoration: BoxDecoration(color: widget.trackColor ?? p.hairline),
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, child) => Transform(
                alignment: AlignmentDirectional.centerStart.resolve(
                  Directionality.of(context),
                ),
                transform: Matrix4.diagonal3Values(
                  _c.value.clamp(0.0, 1.0),
                  1,
                  1,
                ),
                child: child,
              ),
              child: SizedBox.expand(
                child: ColoredBox(color: widget.color ?? p.accentText),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
