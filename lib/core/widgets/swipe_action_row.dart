import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';

import '../haptics.dart';
import '../motion.dart';
import '../theme.dart';

/// One side of a [SwipeActionRow].
@immutable
class SwipeAction {
  const SwipeAction({
    required this.icon,
    required this.label,
    required this.onCommit,
    this.destructive = false,
    this.collapsesRow = true,
  });

  final IconData icon;

  /// Shown under the icon and used as the accessibility action name.
  final String label;

  /// Called once the row has finished collapsing (or snapped back, when
  /// [collapsesRow] is false). The caller shows the island undo.
  final VoidCallback onCommit;

  /// Paints the revealed side in `palette.negative`.
  final bool destructive;

  /// True when committing removes the row (delete, mark returned); false when
  /// the row stays (duplicate, add repayment) and should snap back instead.
  final bool collapsesRow;
}

/// A row with swipe actions on either side.
///
/// Drag right to reveal [startAction], left for [endAction]. Past
/// [threshold] the action icon scales to 1.15 and one haptic fires (once per
/// crossing, not per frame); releasing past it commits, short of it snaps
/// back on [AppSprings.surface]. A collapsing commit slides the row out and
/// shrinks it to zero height over [collapseDuration], then calls
/// [SwipeAction.onCommit] — a row that collapsed is expected to be removed by
/// the caller.
///
/// Both actions are also exposed as screen-reader custom actions.
/// Reduced motion: snap-back and collapse take 100ms.
class SwipeActionRow extends StatefulWidget {
  const SwipeActionRow({
    super.key,
    required this.child,
    this.startAction,
    this.endAction,
  });

  final Widget child;

  /// Revealed by dragging right (on the leading edge in LTR).
  final SwipeAction? startAction;

  /// Revealed by dragging left.
  final SwipeAction? endAction;

  static const double threshold = 90;
  static const collapseDuration = Duration(milliseconds: 280);
  static const reducedDuration = Duration(milliseconds: 100);

  @override
  State<SwipeActionRow> createState() => SwipeActionRowState();
}

class SwipeActionRowState extends State<SwipeActionRow>
    with TickerProviderStateMixin {
  /// Horizontal offset of the row in logical pixels.
  late final AnimationController _drag = AnimationController.unbounded(
    vsync: this,
  );

  /// 0 → 1 as the row collapses to zero height.
  late final AnimationController _collapse = AnimationController(
    vsync: this,
    duration: SwipeActionRow.collapseDuration,
  );

  bool _past = false;
  bool _committing = false;
  double _width = 0;

  @visibleForTesting
  double get offset => _drag.value;

  @override
  void dispose() {
    _drag.dispose();
    _collapse.dispose();
    super.dispose();
  }

  bool get _reduced => MediaQuery.disableAnimationsOf(context);

  void _onUpdate(DragUpdateDetails d) {
    if (_committing) return;
    var next = _drag.value + d.primaryDelta!;
    if (widget.startAction == null && next > 0) next = 0;
    if (widget.endAction == null && next < 0) next = 0;
    _drag.value = next.clamp(-_width, _width);
    final past = _drag.value.abs() >= SwipeActionRow.threshold;
    if (past != _past) {
      setState(() => _past = past);
      // One tick when crossing the threshold outward; silent on the way back.
      if (past) AppHaptics.light();
    }
  }

  void _onEnd(DragEndDetails d) {
    if (_committing) return;
    final v = _drag.value;
    if (v.abs() >= SwipeActionRow.threshold) {
      final action = v > 0 ? widget.startAction! : widget.endAction!;
      unawaited(_commit(action, v > 0 ? 1 : -1));
    } else {
      _snapBack(d.primaryVelocity ?? 0);
    }
  }

  void _snapBack([double velocity = 0]) {
    if (_reduced) {
      _drag.animateTo(
        0,
        duration: SwipeActionRow.reducedDuration,
        curve: Curves.linear,
      );
    } else {
      _drag.animateWith(
        SpringSimulation(AppSprings.surface, _drag.value, 0, velocity),
      );
    }
    if (_past) setState(() => _past = false);
  }

  Future<void> _commit(SwipeAction action, int sign) async {
    _committing = true;
    if (!action.collapsesRow) {
      _snapBack();
      _committing = false;
      action.onCommit();
      return;
    }
    final d = _reduced
        ? SwipeActionRow.reducedDuration
        : SwipeActionRow.collapseDuration;
    _collapse.duration = d;
    await Future.wait([
      _drag.animateTo(sign * _width, duration: d, curve: AppMotion.heightCurve),
      _collapse.forward(),
    ]);
    if (!mounted) return;
    action.onCommit();
  }

  /// Commits without a gesture (screen-reader custom actions).
  void _commitFromSemantics(SwipeAction action, int sign) {
    if (_committing) return;
    unawaited(_commit(action, sign));
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.startAction;
    final end = widget.endAction;
    return Semantics(
      customSemanticsActions: {
        if (start != null)
          CustomSemanticsAction(label: start.label): () =>
              _commitFromSemantics(start, 1),
        if (end != null)
          CustomSemanticsAction(label: end.label): () =>
              _commitFromSemantics(end, -1),
      },
      child: SizeTransition(
        sizeFactor: ReverseAnimation(_collapse),
        alignment: Alignment.topCenter,
        child: LayoutBuilder(
          builder: (context, c) {
            _width = c.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragUpdate: start == null && end == null
                  ? null
                  : _onUpdate,
              onHorizontalDragEnd: start == null && end == null ? null : _onEnd,
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: _drag,
                  child: widget.child,
                  builder: (context, child) {
                    final v = _drag.value;
                    final action = v > 0 ? start : (v < 0 ? end : null);
                    return Stack(
                      children: [
                        if (action != null)
                          Positioned.fill(
                            child: _ActionBackground(
                              action: action,
                              leading: v > 0,
                              armed: _past,
                            ),
                          ),
                        Transform.translate(offset: Offset(v, 0), child: child),
                      ],
                    );
                  },
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ActionBackground extends StatelessWidget {
  const _ActionBackground({
    required this.action,
    required this.leading,
    required this.armed,
  });

  final SwipeAction action;
  final bool leading;
  final bool armed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bg = action.destructive ? p.negative : p.fill;
    final fg = action.destructive ? p.card : p.label;
    return ExcludeSemantics(
      child: ColoredBox(
        color: bg,
        child: Align(
          alignment: leading ? Alignment.centerLeft : Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
            child: AnimatedScale(
              scale: armed ? 1.15 : 1,
              duration: AppMotion.enterDuration,
              curve: AppMotion.enter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(action.icon, color: fg),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    action.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(color: fg),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
