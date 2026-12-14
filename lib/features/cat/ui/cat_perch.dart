import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/cat_emotions.dart' show CatPerchKind;
import '../data/cat_state.dart';
import '../data/cat_world.dart';

/// Marks a widget's rectangle for the cat.
///
/// Wrap every figure that shows money in [CatPerch.keepOut]: the cat's body
/// never covers it. Give [kind] and [placement] to also offer it as a place to
/// sit (beside the balance digits, on a card's top edge).
///
/// It adds no layout, no render object and no rebuilds: it hands the registry
/// a function that reads the child's rect when the cat plans a move.
class CatPerch extends StatefulWidget {
  const CatPerch({
    super.key,
    this.kind,
    this.placement,
    this.keepOut = false,
    required this.child,
  }) : assert(
         (kind == null) == (placement == null),
         'kind and placement go together',
       );

  /// An amount: the cat keeps clear of it.
  const CatPerch.keepOut({super.key, required this.child})
    : kind = null,
      placement = null,
      keepOut = true;

  final CatPerchKind? kind;
  final CatPlacement? placement;
  final bool keepOut;
  final Widget child;

  @override
  State<CatPerch> createState() => _CatPerchState();
}

class _CatPerchState extends State<CatPerch> {
  // The app-wide registry. Plain widgets (not providers) so a tile built in a
  // test or a preview without a ProviderScope still works.
  final PerchRegistry _registry = PerchRegistry.shared;

  @override
  void initState() {
    super.initState();
    if (widget.keepOut) _registry.addKeepOut(this, _rect);
    final k = widget.kind, p = widget.placement;
    if (k != null && p != null) _registry.addPerch(this, k, p, _rect);
  }

  @override
  void dispose() {
    _registry.remove(this);
    super.dispose();
  }

  /// The child's rect on screen, or null when it is not on screen at all: not
  /// laid out, or inside an offstage tab (the shell keeps visited tabs alive).
  Rect? _rect() {
    if (!mounted) return null;
    // A page being popped (or covered) keeps its keep-outs until it is gone.
    if (ModalRoute.of(context)?.isCurrent == false) return null;
    final ro = context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return null;
    for (RenderObject? p = ro; p != null; p = p.parent) {
      if (p is RenderOffstage && p.offstage) return null;
    }
    return MatrixUtils.transformRect(
      ro.getTransformTo(null),
      Offset.zero & ro.size,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Tells the cat when the page is scrolling, by listening to the scroll
/// notifications bubbling up from the tabs.
class CatScrollGate extends ConsumerStatefulWidget {
  const CatScrollGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<CatScrollGate> createState() => _CatScrollGateState();
}

class _CatScrollGateState extends ConsumerState<CatScrollGate> {
  Timer? _settle;
  double? _extent;

  @override
  void dispose() {
    _settle?.cancel();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final scrolling = ref.read(catScrollingProvider.notifier);
    if (n is ScrollEndNotification) {
      _settle?.cancel();
      // Let the page come to rest before the cat looks at it again.
      _settle = Timer(
        const Duration(microseconds: 700000),
        () => scrolling.set(false),
      );
    } else if (n is ScrollStartNotification || n is ScrollUpdateNotification) {
      _settle?.cancel();
      scrolling.set(true);
    }
    return false;
  }

  // Content grew or shrank (a card appeared, a list loaded): the perches moved.
  bool _onMetrics(ScrollMetricsNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final e = n.metrics.maxScrollExtent;
    final last = _extent;
    _extent = e;
    if (last != null && (e - last).abs() > 1) {
      PerchRegistry.shared.markLayoutChanged();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: _onMetrics,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: widget.child,
        ),
      );
}
