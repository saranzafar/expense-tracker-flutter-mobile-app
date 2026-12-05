import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';

/// Brief §4: the drawer's corner radius. No AppRadii token exists for it yet;
/// integrator, promote to `AppRadii.drawer` if a second surface uses it.
const double _kDrawerRadius = 34;

/// The close ✕: a 30dp visual disc inside a 48dp target.
const double _kCloseDisc = 30;

/// Fling speed (logical px/s) that dismisses regardless of distance.
const double _kFlingVelocity = 700;

/// Fraction of the card's height dragged down that dismisses on release.
const double _kDismissFraction = 0.3;

/// Builds one step's content (or its pinned action row). The controller moves
/// between steps and closes the drawer.
typedef FamilyDrawerBuilder<T> = Widget Function(
    BuildContext context, FamilyDrawerController<T> controller);

/// One page of a [showFamilyDrawer] flow.
@immutable
class FamilyDrawerStep<T> {
  const FamilyDrawerStep({
    required this.builder,
    this.title,
    this.titleListenable,
    this.actions,
  });

  /// Header title, top-left ("New expense").
  final String? title;

  /// A title that follows the step's own state ("Split Rs 4,800" as the
  /// amount changes). Wins over [title] when set.
  final ValueListenable<String>? titleListenable;

  /// The step's body. Scrolls if it outgrows the screen.
  final FamilyDrawerBuilder<T> builder;

  /// The pinned row at the bottom (Save, Next). Stays above the keyboard and
  /// the gesture bar however long the body is.
  final FamilyDrawerBuilder<T>? actions;
}

/// Moves a [showFamilyDrawer] between its steps and closes it.
///
/// Read it from a step's builder argument, or with
/// [FamilyDrawerController.of] from deeper in the tree.
class FamilyDrawerController<T> extends ChangeNotifier {
  FamilyDrawerController._(this.stepCount, int initial)
      : _index = initial,
        assert(initial >= 0 && initial < stepCount);

  final int stepCount;
  int _index;
  final List<int> _history = [];
  bool _closed = false;
  void Function(T? result)? _close;

  int get index => _index;
  bool get canGoBack => _history.isNotEmpty;
  bool get isClosed => _closed;

  /// Go to step [i] (default: the next one). Remembers where it came from,
  /// so [back] retraces non-linear jumps too.
  void next([int? i]) {
    final target = i ?? _index + 1;
    assert(target >= 0 && target < stepCount, 'no step $target');
    if (_closed || target == _index) return;
    _history.add(_index);
    _index = target;
    notifyListeners();
  }

  /// Go to step [i] and forget the way back: for a step the user must not
  /// return from (a code that was already redeemed, say). The header's back
  /// arrow hides and system back closes the drawer.
  void replace(int i) {
    assert(i >= 0 && i < stepCount, 'no step $i');
    if (_closed) return;
    _history.clear();
    _index = i;
    notifyListeners();
  }

  /// Back one step. Returns false at the first step (nothing to go back to).
  bool back() {
    if (_closed || _history.isEmpty) return false;
    _index = _history.removeLast();
    notifyListeners();
    return true;
  }

  /// Close the drawer; [showFamilyDrawer] completes with [result]. Safe to
  /// call twice: the second call is ignored.
  void close([T? result]) {
    if (_closed) return;
    _closed = true;
    _close?.call(result);
  }

  static FamilyDrawerController<Object?> of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_FamilyDrawerScope>();
    assert(scope != null, 'No FamilyDrawer above this context');
    return scope!.notifier!;
  }
}

class _FamilyDrawerScope extends InheritedNotifier<FamilyDrawerController<Object?>> {
  const _FamilyDrawerScope({required super.notifier, required super.child});
}

/// Shows a floating, multi-step drawer: an inset card (8dp margin, radius 34)
/// over a scrim that grows or shrinks to each step's measured height on the
/// height curve, swapping steps with a fade + scale from .96.
///
/// Replaces stacked bottom sheets for multi-step flows. Completes with the
/// value passed to [FamilyDrawerController.close], or null when dismissed
/// (✕, scrim tap, drag down, system back on the first step).
Future<T?> showFamilyDrawer<T>(
  BuildContext context, {
  required List<FamilyDrawerStep<T>> steps,
  int initialStep = 0,
  bool dismissible = true,
  String? semanticsLabel,
}) {
  assert(steps.isNotEmpty);
  final controller = FamilyDrawerController<T>._(steps.length, initialStep);
  final route = _FamilyDrawerRoute<T>(
    drawerController: controller,
    steps: steps,
    dismissible: dismissible,
    semanticsLabel: semanticsLabel,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  );
  controller._close = (result) {
    final nav = route.navigator;
    if (nav == null || !route.isActive) return;
    if (route.isCurrent) {
      nav.pop(result);
    } else {
      // Something sits on top (a dialog opened from a step). Remove the
      // drawer underneath without disturbing it.
      nav.removeRoute(route);
    }
  };
  // The future completes when the pop starts; the card is still animating
  // out, so the controller is disposed by the drawer's State, not here.
  return Navigator.of(context)
      .push(route)
      .whenComplete(() => controller._closed = true);
}

class _FamilyDrawerRoute<T> extends PopupRoute<T> {
  _FamilyDrawerRoute({
    required this.drawerController,
    required this.steps,
    required this.dismissible,
    required this.semanticsLabel,
    required this.barrierLabel,
  });

  final FamilyDrawerController<T> drawerController;
  final List<FamilyDrawerStep<T>> steps;
  final bool dismissible;
  final String? semanticsLabel;

  static final SpringCurve _spring = SpringCurve.of(AppSprings.sheet);

  // The scrim is painted in-tree from the same animation as the card, so the
  // two move in lockstep; the route's own barrier stays transparent.
  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => false;
  @override
  final String? barrierLabel;

  @override
  Duration get transitionDuration => _spring.settle;
  @override
  Duration get reverseTransitionDuration => AppMotion.med;

  @override
  Widget buildPage(BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation) {
    return _FamilyDrawer<T>(route: this);
  }
}

class _FamilyDrawer<T> extends StatefulWidget {
  const _FamilyDrawer({required this.route});
  final _FamilyDrawerRoute<T> route;

  @override
  State<_FamilyDrawer<T>> createState() => _FamilyDrawerState<T>();
}

class _FamilyDrawerState<T> extends State<_FamilyDrawer<T>>
    with SingleTickerProviderStateMixin {
  FamilyDrawerController<T> get _ctrl => widget.route.drawerController;

  /// How far the user has dragged the card down. Snaps back on the sheet
  /// spring; on dismiss the route's exit continues from here, so there is no
  /// jump.
  late final AnimationController _drag =
      AnimationController.unbounded(vsync: this);
  final GlobalKey _cardKey = GlobalKey();

  static final SpringCurve _sheet = SpringCurve.of(AppSprings.sheet);

  /// The entry curve over the route's animation. Made once: building it in
  /// build() leaked a listener on the route animation per rebuild.
  CurvedAnimation? _enter;

  @override
  void dispose() {
    _enter?.dispose();
    _drag.dispose();
    // The route owns the controller for exactly as long as this page lives,
    // which outlasts the exit animation.
    _ctrl.dispose();
    super.dispose();
  }

  double get _cardHeight =>
      (_cardKey.currentContext?.findRenderObject() as RenderBox?)
          ?.size
          .height ??
      1;

  void _onDragUpdate(DragUpdateDetails d) {
    if (!widget.route.dismissible) return;
    _drag.value = math.max(0, _drag.value + d.delta.dy);
  }

  void _onDragEnd(DragEndDetails d) {
    if (!widget.route.dismissible) return;
    final v = d.velocity.pixelsPerSecond.dy;
    if (v > _kFlingVelocity ||
        _drag.value > _cardHeight * _kDismissFraction) {
      _ctrl.close();
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _drag.value = 0;
    } else {
      _drag.animateTo(0, duration: _sheet.settle, curve: _sheet);
    }
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final theme = Theme.of(context);
    final palette = context.palette;

    final anim = route.animation!;
    final Animation<double> enter = reduce
        ? anim
        : (_enter ??= CurvedAnimation(
            parent: anim,
            curve: _sheet,
            reverseCurve: AppMotion.exit,
          ));

    // Content on the raised card reads the raised-surface palette, so fills
    // (keypad keys, segment tracks) stay visible against it in dark.
    final card = Theme(
      data: theme.copyWith(extensions: [
        ...theme.extensions.values.where((e) => e is! AppPalette),
        palette.onRaised,
      ]),
      child: Material(
        key: _cardKey,
        color: palette.raised,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_kDrawerRadius),
          side: BorderSide(color: palette.hairline, width: 0.5),
        ),
        child: _maybeAnimatedSize(
          animate: !reduce,
          child: ListenableBuilder(
            listenable: _ctrl,
            builder: (context, _) => _StepFrame<T>(
              controller: _ctrl,
              step: route.steps[_ctrl.index],
              index: _ctrl.index,
              reduceMotion: reduce,
              onDragUpdate: _onDragUpdate,
              onDragEnd: _onDragEnd,
            ),
          ),
        ),
      ),
    );

    return _FamilyDrawerScope(
      notifier: _ctrl,
      child: ListenableBuilder(
        listenable: _ctrl,
        builder: (context, child) => PopScope<T>(
          // System back walks back through the steps before it closes.
          canPop: !_ctrl.canGoBack && route.dismissible,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            _ctrl.back();
          },
          child: child!,
        ),
        child: Stack(
          children: [
            // Scrim.
            Positioned.fill(
              child: ExcludeSemantics(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: route.dismissible ? () => _ctrl.close() : null,
                  child: FadeTransition(
                    opacity: anim,
                    child: ColoredBox(color: palette.scrim),
                  ),
                ),
              ),
            ),
            // The inset-dependent layout lives in _DrawerInsets so a keyboard
            // animation rebuilds only that frame and the transform, not the
            // card and the current step's body.
            Positioned.fill(
              child: _DrawerInsets(
                child: Semantics(
                  scopesRoute: true,
                  namesRoute: true,
                  explicitChildNodes: true,
                  label: route.semanticsLabel ??
                      route.steps.first.title ??
                      'Drawer',
                  child: AnimatedBuilder(
                    animation: Listenable.merge([enter, _drag]),
                    child: card,
                    builder: (context, child) {
                      if (reduce) {
                        // Reduced motion: no travel, a short fade.
                        return FadeTransition(opacity: anim, child: child);
                      }
                      // One card height (fractional, so it is right on the
                      // very first frame, before the card has been measured)
                      // plus the gap below it: fully off-screen at 0.
                      final hidden = 1 - enter.value;
                      final bottomInset = _drawerBottomInset(context);
                      return Transform.translate(
                        offset: Offset(
                            0,
                            _drag.value +
                                hidden * (bottomInset + AppSpacing.sm)),
                        child: FractionalTranslation(
                          translation: Offset(0, hidden),
                          child: child,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keyboard-aware and gesture-bar-aware: the card (and so its action row)
/// floats above whichever is taller, plus the 8dp inset.
double _drawerBottomInset(BuildContext context) => math.max(
    MediaQuery.viewInsetsOf(context).bottom,
    MediaQuery.viewPaddingOf(context).bottom);

/// Places the drawer card above the keyboard / gesture bar and caps its
/// height below the status bar. Reads only the MediaQuery aspects it needs.
class _DrawerInsets extends StatelessWidget {
  const _DrawerInsets({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bottomInset = _drawerBottomInset(context);
    final maxHeight = math.max(
        0.0,
        MediaQuery.sizeOf(context).height -
            bottomInset -
            MediaQuery.paddingOf(context).top -
            2 * AppSpacing.sm);
    return Padding(
      padding: EdgeInsets.fromLTRB(
          AppSpacing.sm, 0, AppSpacing.sm, bottomInset + AppSpacing.sm),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}

/// The card's height follows its measured content on the height curve.
/// Under reduced motion it jumps: a zero-duration AnimatedSize completes
/// inside its own layout and asserts, so it is left out instead.
Widget _maybeAnimatedSize({required bool animate, required Widget child}) =>
    animate
        ? AnimatedSize(
            duration: AppMotion.height,
            curve: AppMotion.heightCurve,
            alignment: Alignment.topCenter,
            child: child,
          )
        : child;

class _StepTitle extends StatelessWidget {
  const _StepTitle({required this.title, required this.listenable});
  final String? title;
  final ValueListenable<String>? listenable;

  // Aligned start explicitly: the title sits in an AnimatedSwitcher whose
  // Stack centres a child that does not fill it.
  Widget _text(BuildContext context, String s) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Semantics(
          header: true,
          child: Text(
            s,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.title.copyWith(color: context.palette.label),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = listenable;
    if (l == null) return _text(context, title ?? '');
    return ValueListenableBuilder<String>(
      valueListenable: l,
      builder: (context, s, _) => _text(context, s),
    );
  }
}

/// Header + current step body + pinned actions.
class _StepFrame<T> extends StatelessWidget {
  const _StepFrame({
    required this.controller,
    required this.step,
    required this.index,
    required this.reduceMotion,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final FamilyDrawerController<T> controller;
  final FamilyDrawerStep<T> step;
  final int index;
  final bool reduceMotion;
  final GestureDragUpdateCallback onDragUpdate;
  final GestureDragEndCallback onDragEnd;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final actions = step.actions;

    Widget swap(Widget child) => AnimatedSwitcher(
          duration: reduceMotion ? AppMotion.instant : AppMotion.enterDuration,
          reverseDuration: reduceMotion ? AppMotion.instant : AppMotion.exitDuration,
          switchInCurve: AppMotion.enter,
          switchOutCurve: AppMotion.exit,
          // Size to the incoming step only, so the card's height animates
          // straight to the new step instead of holding the taller of the two
          // while the old one fades.
          layoutBuilder: (current, previous) => Stack(
            clipBehavior: Clip.hardEdge,
            alignment: Alignment.topCenter,
            children: [
              for (final p in previous)
                Positioned(top: 0, left: 0, right: 0, child: p),
              ?current,
            ],
          ),
          transitionBuilder: (child, a) {
            final fade = FadeTransition(opacity: a, child: child);
            if (reduceMotion) return fade;
            return ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1).animate(a),
              child: fade,
            );
          },
          child: KeyedSubtree(key: ValueKey(index), child: child),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header doubles as the drag handle: dragging the body would fight
        // its own scrolling and any sliders inside it.
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragUpdate: onDragUpdate,
          onVerticalDragEnd: onDragEnd,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.sm, AppSpacing.sm, AppSpacing.sm, 0),
            child: Row(
              children: [
                if (controller.canGoBack)
                  IconButton(
                    tooltip: 'Back',
                    onPressed: controller.back,
                    icon: Icon(AppIcons.back,
                        size: AppIconSize.dense, color: palette.label),
                  )
                else
                  const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: swap(
                    _StepTitle(
                      title: step.title,
                      listenable: step.titleListenable,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => controller.close(),
                  icon: Container(
                    width: _kCloseDisc,
                    height: _kCloseDisc,
                    decoration: BoxDecoration(
                        color: palette.fill, shape: BoxShape.circle),
                    child: Icon(AppIcons.close,
                        size: AppIconSize.sm, color: palette.labelSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xs,
                AppSpacing.xl, AppSpacing.lg),
            child: swap(Builder(
                builder: (context) => step.builder(context, controller))),
          ),
        ),
        if (actions != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
            child: swap(Builder(
                builder: (context) => actions(context, controller))),
          ),
      ],
    );
  }
}
