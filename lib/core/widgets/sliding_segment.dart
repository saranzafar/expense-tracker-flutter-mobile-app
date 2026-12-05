import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../haptics.dart';
import '../motion.dart';
import '../theme.dart';

/// One option of a [SlidingSegment].
@immutable
class SegmentOption<T> {
  const SegmentOption(this.value, this.label);
  final T value;
  final String label;
}

/// A segmented control whose selection bubble slides on [AppSprings.bubble].
///
/// Equal-width segments on a `palette.fill` track; the selected label sits on
/// a `palette.segmentBubble` in ink (a white card in light, a clearly
/// lighter grey in dark). One selection haptic per change, none when
/// tapping the segment that is already selected. Every segment is a 48dp-tall
/// target even though the track itself is drawn 40dp tall.
///
/// Reduced motion: the bubble moves over 100ms instead of springing.
class SlidingSegment<T> extends StatefulWidget {
  const SlidingSegment({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  }) : assert(options.length >= 2);

  final List<SegmentOption<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;

  static const double trackHeight = 40;
  static const reducedDuration = Duration(milliseconds: 100);

  @override
  State<SlidingSegment<T>> createState() => _SlidingSegmentState<T>();
}

class _SlidingSegmentState<T> extends State<SlidingSegment<T>>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pos = AnimationController.unbounded(
    vsync: this,
    value: _indexOf(widget.selected).toDouble(),
  );

  int _indexOf(T v) {
    final i = widget.options.indexWhere((o) => o.value == v);
    return i < 0 ? 0 : i;
  }

  @override
  void didUpdateWidget(covariant SlidingSegment<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _indexOf(widget.selected).toDouble();
    if (target == _pos.value && !_pos.isAnimating) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pos.animateTo(
        target,
        duration: SlidingSegment.reducedDuration,
        curve: Curves.linear,
      );
    } else {
      _pos.animateWith(
        SpringSimulation(AppSprings.bubble, _pos.value, target, _pos.velocity),
      );
    }
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  void _select(T value) {
    if (value == widget.selected) return;
    AppHaptics.selection();
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final n = widget.options.length;
    final selectedIndex = _indexOf(widget.selected);
    const inset = AppSpacing.xxs;
    const trackRadius = BorderRadius.all(Radius.circular(AppRadii.chip));
    const bubbleRadius = BorderRadius.all(
      Radius.circular(AppRadii.chip - inset),
    );

    return SizedBox(
      height: AppSpacing.tapTarget,
      child: LayoutBuilder(
        builder: (context, c) {
          final segW = (c.maxWidth - inset * 2) / n;
          return Stack(
            children: [
              // Track.
              Positioned.fill(
                top: (AppSpacing.tapTarget - SlidingSegment.trackHeight) / 2,
                bottom: (AppSpacing.tapTarget - SlidingSegment.trackHeight) / 2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.fill,
                    borderRadius: trackRadius,
                  ),
                ),
              ),
              // Bubble — a transform, so sliding never re-lays-out the row.
              Positioned(
                left: inset,
                top:
                    (AppSpacing.tapTarget - SlidingSegment.trackHeight) / 2 +
                    inset,
                width: segW,
                height: SlidingSegment.trackHeight - inset * 2,
                child: AnimatedBuilder(
                  animation: _pos,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: p.segmentBubble,
                      borderRadius: bubbleRadius,
                      border: Border.all(color: p.hairline, width: 0.5),
                    ),
                  ),
                  builder: (context, child) => Transform.translate(
                    offset: Offset(_pos.value.clamp(-0.25, n - 0.75) * segW, 0),
                    child: child,
                  ),
                ),
              ),
              // Labels and hit areas, full 48dp tall.
              Positioned.fill(
                left: inset,
                right: inset,
                child: Row(
                  children: [
                    for (var i = 0; i < n; i++)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: i == selectedIndex,
                          inMutuallyExclusiveGroup: true,
                          label: widget.options[i].label,
                          excludeSemantics: true,
                          onTap: () => _select(widget.options[i].value),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _select(widget.options[i].value),
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.xs,
                                ),
                                child: AnimatedDefaultTextStyle(
                                  duration:
                                      MediaQuery.disableAnimationsOf(context)
                                      ? SlidingSegment.reducedDuration
                                      : AppMotion.enterDuration,
                                  curve: AppMotion.enter,
                                  // 13/600: the same size and weight as a
                                  // section header, so three labels fit a
                                  // phone-width track at text scale 1.3.
                                  style: AppTextStyles.sectionHeader.copyWith(
                                    color: i == selectedIndex
                                        ? p.label
                                        : p.labelSecondary,
                                  ),
                                  // Scales down rather than truncating:
                                  // "Borrowed" in a four-way track at 1.3x
                                  // is a few dp too wide, and "Borrow…"
                                  // reads as a different word.
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      widget.options[i].label,
                                      maxLines: 1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Swaps [child] with a 16px slide in the direction of travel plus a fade.
///
/// [index] is the position of the content in its sequence (the segment
/// index): moving to a higher index slides the new content in from the right,
/// lower from the left. Children need distinct keys, as with
/// [AnimatedSwitcher]. No blur — a blur filter is a save layer per frame.
///
/// Reduced motion: a 100ms fade, no slide.
class DirectionalSwitcher extends StatefulWidget {
  const DirectionalSwitcher({
    super.key,
    required this.index,
    required this.child,
    this.alignment = Alignment.topCenter,
  });

  final int index;
  final Widget child;
  final AlignmentGeometry alignment;

  static const double travel = 16;

  @override
  State<DirectionalSwitcher> createState() => _DirectionalSwitcherState();
}

class _DirectionalSwitcherState extends State<DirectionalSwitcher> {
  int _direction = 1;

  @override
  void didUpdateWidget(covariant DirectionalSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _direction = widget.index > oldWidget.index ? 1 : -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final currentKey = widget.child.key;
    final dir = _direction;
    return AnimatedSwitcher(
      duration: reduced
          ? SlidingSegment.reducedDuration
          : AppMotion.enterDuration,
      reverseDuration: reduced
          ? SlidingSegment.reducedDuration
          : AppMotion.exitDuration,
      switchInCurve: reduced ? Curves.linear : AppMotion.enter,
      switchOutCurve: reduced ? Curves.linear : AppMotion.exit,
      layoutBuilder: (current, previous) =>
          Stack(alignment: widget.alignment, children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        final fade = FadeTransition(opacity: animation, child: child);
        if (reduced) return fade;
        // The incoming child arrives from +dir; the outgoing one (whose
        // animation runs 1 → 0) leaves towards −dir.
        final sign = child.key == currentKey ? dir : -dir;
        return AnimatedBuilder(
          animation: animation,
          child: fade,
          builder: (context, c) => Transform.translate(
            offset: Offset(
              sign * DirectionalSwitcher.travel * (1 - animation.value),
              0,
            ),
            child: c,
          ),
        );
      },
      child: widget.child,
    );
  }
}
