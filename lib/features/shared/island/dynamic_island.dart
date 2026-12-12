import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import 'island_controller.dart';
import 'island_state.dart';

/// Widest the island opens. Past this a one-line message is mostly empty pill.
const double _kMaxWidth = 380;

/// Compact pill height (sync status, info). Matches the hardware island.
const double _kCompactHeight = 36;

/// Leading glyph in the expanded pill.
const double _kLeading = 32;

/// The tinted disc in a compact pill.
const double _kCompactDisc = 24;

/// The island is dark in both themes, like the hardware it imitates, so its
/// content always uses the dark palette regardless of the app theme.
final AppPalette _p = AppPalette.of(Brightness.dark);

/// The tone's colour on the dark pill: the glyph, and (at [kIslandDiscAlpha])
/// its disc. Calm by construction: mint, money green, soft violet, soft amber
/// and soft red, all lifted for a dark surface. Public so the contrast test
/// asserts the exact colours the island paints.
Color islandToneColor(IslandTone tone) => switch (tone) {
      IslandTone.neutral => _p.label,
      IslandTone.success => _p.primary,
      IslandTone.income => _p.positive,
      IslandTone.info => _p.info,
      IslandTone.warning => _p.warning,
      IslandTone.error => _p.negative,
    };

/// The tone's tint over the pill: what the glyph actually sits on.
Color islandToneDisc(IslandTone tone) => Color.alphaBlend(
    islandToneColor(tone).withValues(
        alpha: tone == IslandTone.neutral ? kIslandNeutralDiscAlpha : kIslandDiscAlpha),
    _p.canvas);

/// Disc tint over the pill. Soft: the disc is a hint of the tone, never a fill.
const double kIslandDiscAlpha = 0.20;
const double kIslandNeutralDiscAlpha = 0.12;

/// The glyph a tone shows when the caller did not pick one.
IconData islandToneIcon(IslandTone tone) => switch (tone) {
      IslandTone.neutral => AppIcons.check,
      IslandTone.success => AppIcons.check,
      IslandTone.income => AppIcons.income,
      IslandTone.info => AppIcons.info,
      IslandTone.warning => AppIcons.cloudOff,
      IslandTone.error => AppIcons.error,
    };

/// Mounts the island once, above the app's navigator, so it floats over every
/// route and survives pushes and pops:
///
/// ```dart
/// MaterialApp(builder: (context, child) => IslandHost(child: child!))
/// ```
///
/// [onStatusTap] runs when the user taps the island while it shows a sync
/// status (syncing / problem / offline); the app uses it to open the sheet
/// when parked ops exist. It is called with the shown state.
class IslandHost extends StatelessWidget {
  const IslandHost({super.key, required this.child, this.onStatusTap});

  final Widget child;
  final void Function(IslandState state)? onStatusTap;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        Positioned(
          top: MediaQuery.paddingOf(context).top + AppSpacing.xs,
          left: 0,
          right: 0,
          child: Align(
            alignment: Alignment.topCenter,
            // Above the navigator there is no Material; buttons need one.
            child: Material(
              type: MaterialType.transparency,
              child: DynamicIsland(onStatusTap: onStatusTap),
            ),
          ),
        ),
      ],
    );
  }
}

/// The black pill. Hidden when idle; morphs between states on the island
/// spring; content enters 120ms after the pill starts moving.
class DynamicIsland extends ConsumerStatefulWidget {
  const DynamicIsland({super.key, this.onStatusTap});

  final void Function(IslandState state)? onStatusTap;

  @override
  ConsumerState<DynamicIsland> createState() => _DynamicIslandState();
}

class _DynamicIslandState extends ConsumerState<DynamicIsland> {
  /// The last non-idle state, kept so the pill has content while it fades out.
  IslandState? _shown;
  Key? _currentKey;
  bool _reduce = false;

  static final SpringCurve _spring = SpringCurve.of(AppSprings.island);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(islandProvider);
    _reduce = MediaQuery.disableAnimationsOf(context);
    final holdUndo = MediaQuery.accessibleNavigationOf(context);
    // A plain field on the controller (no state change), so setting it from
    // build is safe; it cancels or restarts a showing undo's timer.
    ref.read(islandProvider.notifier).holdUndo = holdUndo;
    final visible = state is! IslandIdle;
    if (visible) _shown = state;
    // Before the first message the pill exists at zero size, so the first
    // appearance morphs in like every later one.
    final shown = _shown ?? const IslandIdle();
    _currentKey = ObjectKey(shown);

    final maxWidth = math.min(
        MediaQuery.sizeOf(context).width - 2 * AppSpacing.lg, _kMaxWidth);

    final pill = DecoratedBox(
      decoration: BoxDecoration(
        color: _p.canvas,
        borderRadius: BorderRadius.circular(AppRadii.hero),
        // A hairline so the pill keeps an edge on a near-black dark canvas.
        border: Border.all(color: _p.hairline, width: 0.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.hero),
        child: _MaybeAnimatedSize(
          animate: !_reduce,
          duration: _spring.settle,
          curve: _spring,
          child: AnimatedSwitcher(
            duration: _reduce
                ? AppMotion.instant
                : AppMotion.contentLag + AppMotion.enterDuration,
            reverseDuration: _reduce ? AppMotion.instant : AppMotion.exitDuration,
            transitionBuilder: _transition,
            child: KeyedSubtree(
              key: _currentKey,
              child: _IslandContent(
                state: shown,
                maxWidth: maxWidth,
                reduceMotion: _reduce,
                holdUndo: holdUndo,
              ),
            ),
          ),
        ),
      ),
    );

    final tappable = visible && _onTapFor(shown) != null;

    return RepaintBoundary(
      child: IgnorePointer(
        ignoring: !visible,
        child: ExcludeSemantics(
          excluding: !visible,
          child: AnimatedOpacity(
            opacity: visible ? 1 : 0,
            duration: _reduce
                ? AppMotion.instant
                : (visible ? AppMotion.enterDuration : AppMotion.exitDuration),
            curve: visible ? AppMotion.enter : AppMotion.exit,
            child: AnimatedScale(
              scale: visible || _reduce ? 1 : 0.8,
              alignment: Alignment.topCenter,
              duration: _reduce
                  ? Duration.zero
                  : (visible ? _spring.settle : AppMotion.exitDuration),
              curve: visible ? _spring : AppMotion.exit,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth),
                child: Semantics(
                  container: true,
                  liveRegion: true,
                  label: shown.semanticsLabel,
                  button: tappable ? true : null,
                  onTap: tappable ? _onTapFor(shown) : null,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: tappable ? _onTapFor(shown) : null,
                    child: pill,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  VoidCallback? _onTapFor(IslandState s) {
    switch (s) {
      case IslandSyncing() || IslandSyncProblem() || IslandOffline():
        final cb = widget.onStatusTap;
        return cb == null ? null : () => cb(s);
      case IslandSaved() || IslandLive() || IslandInfo():
        // Tapping a message you've read puts it away early.
        return () => ref.read(islandProvider.notifier).dismiss();
      case IslandUndo() || IslandSynced() || IslandIdle():
        // Undo has its own button; tapping the body must not undo by accident.
        return null;
    }
  }

  /// Incoming content: scale .9 / y+5 / fade, starting after the pill has
  /// begun to move. Outgoing: a plain, quicker fade.
  Widget _transition(Widget child, Animation<double> animation) {
    if (_reduce || child.key != _currentKey) {
      return FadeTransition(opacity: animation, child: child);
    }
    final delay = AppMotion.contentLag.inMicroseconds /
        (AppMotion.contentLag + AppMotion.enterDuration).inMicroseconds;
    final t = animation
        .drive(CurveTween(curve: Interval(delay, 1, curve: AppMotion.enter)));
    return FadeTransition(
      opacity: t,
      child: AnimatedBuilder(
        animation: t,
        child: child,
        builder: (_, child) => Transform.translate(
          offset: Offset(0, 5 * (1 - t.value)),
          child: Transform.scale(scale: 0.9 + 0.1 * t.value, child: child),
        ),
      ),
    );
  }
}

/// [AnimatedSize], or a plain pass-through under reduced motion. A
/// zero-duration AnimatedSize is not an option: it completes synchronously
/// inside its own layout and asserts.
class _MaybeAnimatedSize extends StatelessWidget {
  const _MaybeAnimatedSize({
    required this.animate,
    required this.duration,
    required this.curve,
    required this.child,
  });

  final bool animate;
  final Duration duration;
  final Curve curve;
  final Widget child;

  @override
  Widget build(BuildContext context) => animate
      ? AnimatedSize(
          duration: duration,
          curve: curve,
          alignment: Alignment.topCenter,
          child: child,
        )
      : child;
}

class _IslandContent extends StatelessWidget {
  const _IslandContent({
    required this.state,
    required this.maxWidth,
    required this.reduceMotion,
    required this.holdUndo,
  });

  final IslandState state;
  final double maxWidth;
  final bool reduceMotion;

  /// The undo does not time out (screen reader on): the ring stays full
  /// rather than draining toward a deadline that is not coming.
  final bool holdUndo;

  @override
  Widget build(BuildContext context) {
    // The container's Semantics carries the whole message as one live-region
    // announcement; the visible text would otherwise be read twice. The undo
    // button stays reachable (it is outside the exclusion).
    return switch (state) {
      IslandUndo(:final label) => _Expanded(
          maxWidth: maxWidth,
          leading: _DrainRing(
              duration: holdUndo ? null : IslandState.undoWindow),
          title: label,
          trailing: const _UndoButton(),
        ),
      IslandSaved(
        :final title,
        :final subtitle,
        :final subtitlePositive,
        :final tone,
        :final icon
      ) =>
        _Expanded(
          maxWidth: maxWidth,
          leading: _GlyphTile(tone: tone, icon: icon ?? islandToneIcon(tone)),
          title: title,
          subtitle: subtitle,
          subtitlePositive: subtitlePositive,
        ),
      IslandLive(:final avatar, :final title, :final subtitle) => _Expanded(
          maxWidth: maxWidth,
          leading: _Monogram(name: avatar),
          title: title,
          subtitle: subtitle,
        ),
      IslandSyncing(:final count) => _Compact(
          glyph: reduceMotion
              ? const _ToneDisc(tone: IslandTone.info, icon: AppIcons.sync)
              : const _Spinner(),
          text: count > 0 ? 'Syncing $count' : 'Syncing',
        ),
      IslandSynced() => const _Compact(
          glyph: _ToneDisc(tone: IslandTone.success, icon: AppIcons.check),
          text: 'Synced'),
      IslandSyncProblem() => const _Compact(
          glyph:
              _ToneDisc(tone: IslandTone.error, icon: AppIcons.syncProblem),
          text: 'Problem',
        ),
      IslandOffline(:final queued) => _Compact(
          glyph: const _ToneDisc(
              tone: IslandTone.warning, icon: AppIcons.cloudOff),
          text: queued > 0 ? 'Offline · $queued queued' : 'Offline',
        ),
      IslandInfo(:final icon, :final text, :final tone) =>
        _Compact(glyph: _ToneDisc(tone: tone, icon: icon), text: text),
      IslandIdle() => const SizedBox.shrink(),
    };
  }
}

class _Compact extends StatelessWidget {
  const _Compact({required this.glyph, required this.text});
  final Widget glyph;
  final String text;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _kCompactHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.cozy, vertical: AppSpacing.sm),
        child: IconTheme.merge(
          data: IconThemeData(color: _p.label),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(child: glyph),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: ExcludeSemantics(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.rowDetail.copyWith(
                        color: _p.label, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Expanded extends StatelessWidget {
  const _Expanded({
    required this.maxWidth,
    required this.leading,
    required this.title,
    this.subtitle,
    this.subtitlePositive = false,
    this.trailing,
  });

  final double maxWidth;
  final bool subtitlePositive;
  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: maxWidth,
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md, vertical: AppSpacing.snug),
        child: Row(
          children: [
            ExcludeSemantics(child: leading),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.rowTitle.copyWith(color: _p.label),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.rowDetail.copyWith(
                            color: subtitlePositive
                                ? _p.positive
                                : _p.labelSecondary),
                      ),
                  ],
                ),
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: AppSpacing.sm),
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

/// The expanded pill's leading disc: the tone at 20% over the pill, the glyph
/// in the tone.
class _GlyphTile extends StatelessWidget {
  const _GlyphTile({required this.tone, required this.icon});
  final IslandTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        width: _kLeading,
        height: _kLeading,
        decoration:
            BoxDecoration(color: islandToneDisc(tone), shape: BoxShape.circle),
        child: Icon(icon, size: AppIconSize.sm, color: islandToneColor(tone)),
      );
}

/// The compact pill's leading disc (sync status, info).
class _ToneDisc extends StatelessWidget {
  const _ToneDisc({required this.tone, required this.icon});
  final IslandTone tone;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        width: _kCompactDisc,
        height: _kCompactDisc,
        decoration:
            BoxDecoration(color: islandToneDisc(tone), shape: BoxShape.circle),
        child: Icon(icon, size: AppIconSize.dense, color: islandToneColor(tone)),
      );
}

class _Monogram extends StatelessWidget {
  const _Monogram({required this.name});
  final String name;

  String get _initials {
    final parts =
        name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final first = parts.first.characters.first;
    final last = parts.length > 1 ? parts.last.characters.first : '';
    return (first + last).toUpperCase();
  }

  @override
  Widget build(BuildContext context) => Container(
        width: _kLeading,
        height: _kLeading,
        alignment: Alignment.center,
        decoration:
            BoxDecoration(color: _p.avatarFill, shape: BoxShape.circle),
        child: Text(
          _initials,
          style: AppTextStyles.caption
              .copyWith(color: _p.label, fontWeight: FontWeight.w700),
        ),
      );
}

class _UndoButton extends ConsumerWidget {
  const _UndoButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TextButton(
      onPressed: () => ref.read(islandProvider.notifier).undo(),
      style: TextButton.styleFrom(
        foregroundColor: _p.label,
        backgroundColor: _p.fill,
        shape: const StadiumBorder(),
        // Visual 36dp; the padded tap target keeps the hit area at 48dp.
        minimumSize: const Size(AppSpacing.tapTarget, _kCompactHeight),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        textStyle: AppTextStyles.button,
      ),
      child: const Text('Undo'),
    );
  }
}

/// The undo window as a ring that drains to empty. Information, not
/// decoration: it tells you how long Undo stays, so it runs under reduced
/// motion too.
class _DrainRing extends StatefulWidget {
  const _DrainRing({required this.duration});

  /// `null`: the undo is held, so the ring stays full and does not drain.
  final Duration? duration;

  @override
  State<_DrainRing> createState() => _DrainRingState();
}

class _DrainRingState extends State<_DrainRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = () {
    final c = AnimationController(vsync: this, duration: widget.duration);
    if (widget.duration != null) c.forward();
    return c;
  }();

  @override
  void didUpdateWidget(_DrainRing old) {
    super.didUpdateWidget(old);
    if (old.duration == widget.duration) return;
    // Held → timed restarts the window (the controller's timer restarts too);
    // timed → held refills the ring.
    if (widget.duration == null) {
      _c
        ..stop()
        ..value = 0;
    } else {
      _c
        ..duration = widget.duration
        ..forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: _kLeading,
      height: _kLeading,
      child: CustomPaint(
        // Neutral glyph, mint ring: the ring is the time left, in the accent.
        painter: _RingPainter(
            progress: _c, track: _p.fill, color: _p.primary),
        child: Icon(AppIcons.undo, size: AppIconSize.sm, color: _p.label),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(
      {required this.progress, required this.track, required this.color})
      : super(repaint: progress);

  final Animation<double> progress;
  final Color track;
  final Color color;

  static const double _stroke = 2.5;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(_stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke;
    canvas.drawArc(rect, 0, 2 * math.pi, false, base..color = track);
    final remaining = 1 - progress.value;
    if (remaining <= 0) return;
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * remaining, false,
        base..color = color..strokeCap = StrokeCap.round);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.track != track || old.color != color || old.progress != progress;
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => SizedBox(
        width: AppIconSize.sm,
        height: AppIconSize.sm,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: _p.info,
          backgroundColor: _p.fill,
        ),
      );
}
