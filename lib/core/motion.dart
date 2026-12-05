import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'currency.dart';

/// Shared motion tokens so every animation in the app reads as one language.
class AppMotion {
  static const Duration fast = Duration(milliseconds: 160);
  static const Duration med = Duration(milliseconds: 220);
  static const Duration slow = Duration(milliseconds: 320);

  /// A surface growing out of its source (the search reveal). Longer than
  /// [slow] because it covers real distance; exits use [slow] so leaving feels
  /// quicker than arriving.
  static const Duration expand = Duration(milliseconds: 420);

  /// One frame-or-two settle, e.g. letting the keyboard finish dismissing
  /// before a pop. Not an animation duration.
  static const Duration instant = Duration(milliseconds: 80);

  /// One breath of the skeleton shimmer (reverses, so a full cycle is 2x).
  static const Duration pulse = Duration(milliseconds: 900);

  /// Content arriving: a strong ease-out (r3). Pair with [enterDuration].
  static const Curve enter = Cubic(0.23, 1, 0.32, 1);

  /// Content leaving: accelerating ease-in (r3). Pair with [exitDuration].
  static const Curve exit = Cubic(0.4, 0, 1, 1);

  /// Enter takes [med]; exit takes [fast], about a third shorter, because
  /// nobody needs to watch something go away.
  static const Duration enterDuration = med;
  static const Duration exitDuration = fast;

  /// Reverse curve for [expand] — decelerating out mirrors easing in.
  static const Curve expandReverse = Curves.easeInCubic;

  /// Full-viewport travel inside the shell (tab slide, nav pill). Longer than
  /// [slow] because it crosses the whole screen.
  static const Duration page = Duration(milliseconds: 400);

  /// Symmetric accelerate-decelerate, for movement that starts and ends at
  /// rest — as opposed to [enter], which is for things arriving.
  static const Curve emphasized = Curves.easeInOutCubic;

  // ── Press feedback ──────────────────────────────────────────────────────
  /// Full-width rows: subtle, because a large surface exaggerates scale.
  static const double pressRow = 0.98;
  static const double pressCard = 0.97;
  /// Small square targets can afford more travel.
  static const double pressTile = 0.96;

  /// Entrance stagger step, **capped**: uncapped, row 40 waits 1.2s and the
  /// list reads as broken rather than choreographed.
  static const Duration stagger = Duration(milliseconds: 30);
  static Duration staggerDelay(int index, {int cap = 8}) =>
      stagger * index.clamp(0, cap);

  // ── r3 curves ───────────────────────────────────────────────────────────
  /// A surface changing height (the drawer growing to its next step, a filter
  /// panel opening inline). Strong ease-out: most of the travel happens early,
  /// so the new size is legible almost at once and the tail settles quietly.
  static const Duration height = Duration(milliseconds: 270);
  static const Curve heightCurve = Cubic(0.25, 1, 0.5, 1);

  /// "Shell leads, content follows": content inside a moving container starts
  /// fading in this long after the container starts.
  static const Duration contentLag = Duration(milliseconds: 120);

  /// The reduced-motion stand-in. With [MediaQuery.disableAnimations] on,
  /// springs, slides and scales collapse to a fade no longer than this.
  static const Duration reducedFade = Duration(milliseconds: 100);

  /// Whether the user has asked the OS for reduced motion.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [normal] as-is, or a ≤100ms fade duration when reduced motion is on.
  /// Callers that animate position or scale should also drop to opacity-only
  /// when [reduced] is true; this only bounds the time.
  static Duration resolve(BuildContext context, Duration normal) =>
      reduced(context) && normal > reducedFade ? reducedFade : normal;
}

/// Spring tokens (mass, stiffness, damping).
///
/// Springs rather than fixed curves for anything a finger can interrupt: a
/// spring carries the current velocity into the new target, so a sheet
/// re-targeted mid-flight bends instead of snapping to a new timeline. Each
/// one is named by what it moves, so the same kind of thing always feels the
/// same weight. Under reduced motion, use [AppMotion.resolve] / a fade instead.
class AppSprings {
  AppSprings._();

  /// The dynamic island morphing between states: quick, barely overshoots.
  static const island =
      SpringDescription(mass: 1, stiffness: 400, damping: 30);

  /// Sheets, drawers, the "+" tray: settles without visible bounce.
  static const sheet = SpringDescription(mass: 1, stiffness: 410, damping: 34);

  /// The segmented-control bubble: softer, a little overshoot so the bubble
  /// reads as sliding rather than teleporting.
  static const bubble =
      SpringDescription(mass: 1, stiffness: 300, damping: 22);

  /// Switch thumbs and small toggles.
  static const toggle =
      SpringDescription(mass: 1, stiffness: 420, damping: 34);

  /// Large surfaces (pages scaling behind a sheet). Light and fast.
  static const surface =
      SpringDescription(mass: 0.7, stiffness: 550, damping: 45);

  /// Rolling digits: slow and loose so each column visibly rolls.
  static const number = SpringDescription(mass: 0.8, stiffness: 75, damping: 15);

  /// Success ticks only. The one deliberately bouncy spring; using it anywhere
  /// else makes the whole app feel toy-like.
  static const pop = SpringDescription(mass: 1, stiffness: 260, damping: 16);
}

/// A [SpringDescription] expressed as a [Curve] plus the time it takes to
/// settle, so a spring token can drive the duration-based implicit widgets
/// (`AnimatedSize`, route transitions) instead of needing a hand-rolled
/// simulation per call site.
///
/// The curve may overshoot past 1 before settling; that is the point of an
/// under-damped spring. Interruption is handled by the host widget re-targeting
/// from wherever it is, which is what `AnimatedSize` already does.
class SpringCurve extends Curve {
  SpringCurve(this.spring)
      : _sim = SpringSimulation(spring, 0, 1, 0),
        settle = _settleTime(spring);

  final SpringDescription spring;
  final SpringSimulation _sim;

  /// How long until the spring is within 0.1% of rest. Use as the duration of
  /// whatever this curve drives.
  final Duration settle;

  double get _seconds => settle.inMicroseconds / Duration.microsecondsPerSecond;

  @override
  double transformInternal(double t) => _sim.x(t * _seconds);

  static Duration _settleTime(SpringDescription s) {
    final sim = SpringSimulation(s, 0, 1, 0,
        tolerance: const Tolerance(distance: 0.001, velocity: 0.01));
    const step = 1 / 240;
    var t = 0.0;
    // Capped at 2s: no token in the app should take longer, and a mistuned
    // spring must not turn into an animation that never ends.
    while (t < 2 && !sim.isDone(t)) {
      t += step;
    }
    return Duration(microseconds: (t * Duration.microsecondsPerSecond).round());
  }

  /// Cached per token. Building a curve walks the simulation once.
  static final Map<SpringDescription, SpringCurve> _cache = {};
  static SpringCurve of(SpringDescription s) =>
      _cache.putIfAbsent(s, () => SpringCurve(s));
}

/// Fade + slight upward slide on first build. Cheap, no controller.
/// Drive entrance staggers by passing different `delay`s.
class FadeIn extends StatelessWidget {
  const FadeIn({
    super.key,
    required this.child,
    this.duration = AppMotion.med,
    this.curve = AppMotion.enter,
    this.delay = Duration.zero,
    this.offset = 6,
  });

  final Widget child;
  final Duration duration;
  final Curve curve;
  final Duration delay;
  final double offset;

  @override
  Widget build(BuildContext context) {
    // Reduced motion: no slide and no stagger wait, the content is just there.
    if (AppMotion.reduced(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: duration + delay,
      curve: _DelayCurve(delay: delay, total: duration + delay, inner: curve),
      builder: (_, t, child) {
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - t) * offset),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

class _DelayCurve extends Curve {
  const _DelayCurve(
      {required this.delay, required this.total, required this.inner});
  final Duration delay;
  final Duration total;
  final Curve inner;

  @override
  double transformInternal(double t) {
    final delayFrac =
        total.inMilliseconds == 0 ? 0 : delay.inMilliseconds / total.inMilliseconds;
    if (t < delayFrac) return 0;
    final remap = (t - delayFrac) / (1 - delayFrac);
    return inner.transform(remap);
  }
}

/// AnimatedSwitcher with our tokens, fade-only.
class XSwitcher extends StatelessWidget {
  const XSwitcher({
    super.key,
    required this.child,
    this.duration = AppMotion.med,
  });
  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: AppMotion.enter,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
      child: child,
    );
  }
}

/// Tweens a money value between renders. Re-renders only when [minor] or
/// [currency.code] changes.
class AnimatedMoney extends StatefulWidget {
  const AnimatedMoney({
    super.key,
    required this.minor,
    required this.currency,
    this.style,
    this.duration = AppMotion.slow,
    this.signed = false,
    this.negative = false,
  });

  final int minor;
  final CurrencyOption currency;
  final TextStyle? style;
  final Duration duration;
  final bool signed;
  final bool negative;

  @override
  State<AnimatedMoney> createState() => _AnimatedMoneyState();
}

class _AnimatedMoneyState extends State<AnimatedMoney> {
  late int _from;

  @override
  void initState() {
    super.initState();
    _from = widget.minor;
  }

  @override
  void didUpdateWidget(covariant AnimatedMoney old) {
    super.didUpdateWidget(old);
    if (old.minor != widget.minor || old.currency.code != widget.currency.code) {
      _from = old.minor;
    }
  }

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: _from.toDouble(), end: widget.minor.toDouble()),
      duration: widget.duration,
      curve: AppMotion.enter,
      builder: (_, v, _) {
        final n = v.round();
        final text = widget.signed
            ? formatMoneySigned(n, widget.currency, negative: widget.negative)
            : formatMoney(n, widget.currency);
        return Text(text, style: widget.style);
      },
    );
  }
}

/// Scales down briefly while pressed.
class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    required this.child,
    required this.onTap,
    this.scale = 0.96,
  });
  final Widget child;
  final VoidCallback onTap;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: AppMotion.fast,
        curve: AppMotion.enter,
        child: widget.child,
      ),
    );
  }
}
