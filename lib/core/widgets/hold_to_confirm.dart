import 'dart:async';

import 'package:flutter/material.dart';

import '../haptics.dart';
import '../motion.dart';
import '../theme.dart';

/// An ink button that confirms only after being held for [holdDuration].
///
/// While held, a lighter band fills it from the leading edge; releasing early
/// drains it back and nothing happens. Completion fires one success haptic and
/// [onConfirmed].
///
/// Holding is not possible for everyone, so there is a tap fallback: a screen
/// reader's activate action, and a plain tap while the OS reports accessible
/// navigation, call [confirmDialog] and confirm when it resolves true.
class HoldToConfirm extends StatefulWidget {
  const HoldToConfirm({
    super.key,
    required this.label,
    required this.onConfirmed,
    required this.confirmDialog,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onConfirmed;

  /// Shows a confirmation dialog; resolves true to confirm.
  final Future<bool> Function() confirmDialog;
  final bool enabled;

  static const holdDuration = Duration(milliseconds: 1200);
  static const double height = 52;

  @override
  State<HoldToConfirm> createState() => _HoldToConfirmState();
}

class _HoldToConfirmState extends State<HoldToConfirm>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: HoldToConfirm.holdDuration,
    reverseDuration: AppMotion.exitDuration,
  )..addStatusListener(_onStatus);

  bool _done = false;

  void _onStatus(AnimationStatus s) {
    if (s == AnimationStatus.completed && !_done) _confirm();
  }

  void _confirm() {
    if (_done || !widget.enabled) return;
    _done = true;
    AppHaptics.success();
    widget.onConfirmed();
  }

  void _start() {
    if (_done || !widget.enabled) return;
    _c.forward();
  }

  void _cancel() {
    if (_done) return;
    _c.reverse();
  }

  Future<void> _fallback() async {
    if (_done || !widget.enabled) return;
    final ok = await widget.confirmDialog();
    if (!mounted || !ok) return;
    _c.value = 1; // _onStatus confirms.
    if (!_done) _confirm();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final enabled = widget.enabled;
    const radius = BorderRadius.all(Radius.circular(AppRadii.pill));

    final label = Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: Text(
          widget.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.button.copyWith(color: p.card),
        ),
      ),
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      hint: 'Double tap to confirm',
      excludeSemantics: true,
      onTap: enabled ? () => unawaited(_fallback()) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: accessible && enabled ? () => unawaited(_fallback()) : null,
        onTapDown: accessible ? null : (_) => _start(),
        onTapUp: accessible ? null : (_) => _cancel(),
        onTapCancel: accessible ? null : _cancel,
        child: AnimatedOpacity(
          opacity: enabled ? 1 : 0.4,
          duration: AppMotion.enterDuration,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: HoldToConfirm.height,
              minWidth: AppSpacing.tapTarget,
            ),
            child: ClipRRect(
              borderRadius: radius,
              child: DecoratedBox(
                decoration: BoxDecoration(color: p.label),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: _c,
                        // Scale, not width: the fill never re-lays-out.
                        builder: (context, child) => Transform(
                          alignment: AlignmentDirectional.centerStart.resolve(
                            Directionality.of(context),
                          ),
                          transform: Matrix4.diagonal3Values(_c.value, 1, 1),
                          child: child,
                        ),
                        child: ColoredBox(
                          color: p.card.withValues(alpha: 0.22),
                        ),
                      ),
                    ),
                    Positioned.fill(child: label),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
