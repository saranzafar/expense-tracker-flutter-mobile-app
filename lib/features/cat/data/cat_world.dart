/// Where the cat may stand and how it gets there. Pure geometry (dart:ui
/// types only), so the whole walk can be simulated in a test.
///
/// Every amount on screen registers a keep-out rectangle. The cat's footprint
/// (its sprite's opaque bounds, per clip) must never overlap one, not at a
/// perch and not on the way between perches. The planner finds a path through
/// the gaps and pulls it tight; a perch is only used if the clip fits there.
library;

import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import 'cat_emotions.dart' show CatPerchKind;
import 'cat_manifest.dart';

/// How a registered rectangle offers a place to sit.
enum CatPlacement {
  /// Beside it, on its right (the gutter next to the balance digits).
  rightOf,

  /// Beside it, on its left (a gap in a row, left of the amount).
  leftOf,

  /// On its top edge (the hero card, a tile).
  topEdge,
}

/// A raw perch as a widget registered it, in layer coordinates.
class CatPerchSpot {
  const CatPerchSpot(this.kind, this.placement, this.rect);
  final CatPerchKind kind;
  final CatPlacement placement;
  final Rect rect;
}

/// The cat's footprint relative to its ground anchor, for one clip and facing.
class CatFootprint {
  const CatFootprint(this.rect);
  final Rect rect;

  Rect at(Offset anchor) => rect.shift(anchor);
}

/// Footprint of [clip] relative to the anchor, at draw scale [scale]. A
/// mirrored (left-facing) cat flips about the anchor's x.
CatFootprint footprintFor(
  CatManifest m,
  CatClip clip, {
  required double scale,
  required bool flip,
}) {
  final f = clip.footprint;
  var l = (f.left - m.anchor.dx) * scale;
  var r = (f.right - m.anchor.dx) * scale;
  final t = (f.top - m.anchor.dy) * scale;
  final b = (f.bottom - m.anchor.dy) * scale;
  if (flip) {
    final nl = -r;
    r = -l;
    l = nl;
  }
  return CatFootprint(Rect.fromLTRB(l, t, r, b));
}

/// A snapshot of the screen for planning, in layer coordinates.
class CatWorld {
  const CatWorld({
    required this.size,
    required this.bounds,
    required this.keepOuts,
    required this.perches,
  });

  final Size size;

  /// Where the ground anchor may be: inside the safe area, above the dock.
  final Rect bounds;
  final List<Rect> keepOuts;
  final List<CatPerchSpot> perches;

  /// The dock lane: the lowest y the anchor may take.
  double get laneY => bounds.bottom;

  static const double margin = 3;

  /// Does a cat with [fp] standing at [anchor] clear every amount and stay on screen?
  bool clearAt(Offset anchor, CatFootprint fp) {
    final r = fp.at(anchor);
    if (r.left < 0 ||
        r.right > size.width ||
        r.top < 0 ||
        r.bottom > size.height) {
      return false;
    }
    for (final k in keepOuts) {
      if (r.overlaps(k.inflate(margin))) return false;
    }
    return true;
  }
}

/// A* over a coarse grid with a string-pulling pass. The cat is treated as a
/// point and each obstacle is grown by the cat's footprint (the Minkowski sum),
/// so any point on the path is a safe anchor.
class CatNav {
  CatNav(this.world, this.walkFootprint, {this.cellSize = 8});

  final CatWorld world;

  /// A footprint that covers the walk clip facing either way.
  final CatFootprint walkFootprint;
  final double cellSize;

  late final List<Rect> blocked = [
    for (final k in world.keepOuts)
      Rect.fromLTRB(
        k.left - walkFootprint.rect.right - CatWorld.margin,
        k.top - walkFootprint.rect.bottom - CatWorld.margin,
        k.right - walkFootprint.rect.left + CatWorld.margin,
        k.bottom - walkFootprint.rect.top + CatWorld.margin,
      ),
  ];

  bool isFree(Offset p) {
    if (!world.bounds.inflate(.5).contains(p)) return false;
    for (final b in blocked) {
      if (b.contains(p)) return false;
    }
    return true;
  }

  bool segmentFree(Offset a, Offset b) {
    for (final r in blocked) {
      if (_segmentHits(a, b, r)) return false;
    }
    return true;
  }

  static bool _segmentHits(Offset a, Offset b, Rect r) {
    var t0 = 0.0, t1 = 1.0;
    final d = b - a;
    bool clip(double p, double q) {
      if (p == 0) return q >= 0;
      final t = q / p;
      if (p < 0) {
        if (t > t1) return false;
        if (t > t0) t0 = t;
      } else {
        if (t < t0) return false;
        if (t < t1) t1 = t;
      }
      return true;
    }

    return clip(-d.dx, a.dx - r.left) &&
        clip(d.dx, r.right - a.dx) &&
        clip(-d.dy, a.dy - r.top) &&
        clip(d.dy, r.bottom - a.dy) &&
        t0 < t1;
  }

  /// A path from [from] to [to] (both anchors), or null when there is none.
  /// The result starts at [from] and ends at [to].
  List<Offset>? plan(Offset from, Offset to) {
    if (!isFree(from) || !isFree(to)) return null;
    if (segmentFree(from, to)) return [from, to];
    final b = world.bounds;
    final cols = (b.width / cellSize).ceil() + 1;
    final rows = (b.height / cellSize).ceil() + 1;
    Offset pt(int c, int r) =>
        Offset(b.left + c * cellSize, b.top + r * cellSize);
    int cOf(double x) => ((x - b.left) / cellSize).round().clamp(0, cols - 1);
    int rOf(double y) => ((y - b.top) / cellSize).round().clamp(0, rows - 1);

    final free = List<bool>.generate(
      cols * rows,
      (i) => isFree(pt(i % cols, i ~/ cols)),
    );
    final sc = cOf(from.dx),
        sr = rOf(from.dy),
        gc = cOf(to.dx),
        gr = rOf(to.dy);
    final start = sr * cols + sc, goal = gr * cols + gc;
    free[start] = true;
    free[goal] = true;

    final g = List<double>.filled(cols * rows, double.infinity);
    final prev = List<int>.filled(cols * rows, -1);
    double h(int i) => (pt(i % cols, i ~/ cols) - pt(gc, gr)).distance;
    final open = SplayTreeSet<(double, int)>((a, b2) {
      final c = a.$1.compareTo(b2.$1);
      return c != 0 ? c : a.$2.compareTo(b2.$2);
    });
    g[start] = 0;
    open.add((h(start), start));
    while (open.isNotEmpty) {
      final cur = open.first;
      open.remove(cur);
      final i = cur.$2;
      if (i == goal) break;
      final c = i % cols, r = i ~/ cols;
      for (var dr = -1; dr <= 1; dr++) {
        for (var dc = -1; dc <= 1; dc++) {
          if (dr == 0 && dc == 0) continue;
          final nc = c + dc, nr = r + dr;
          if (nc < 0 || nr < 0 || nc >= cols || nr >= rows) continue;
          final n = nr * cols + nc;
          if (!free[n]) continue;
          if (dr != 0 &&
              dc != 0 &&
              (!free[r * cols + nc] || !free[nr * cols + c])) {
            continue;
          }
          if (!segmentFree(pt(c, r), pt(nc, nr))) continue;
          final cost = g[i] + (dr != 0 && dc != 0 ? math.sqrt2 : 1) * cellSize;
          if (cost < g[n]) {
            open.remove((g[n] + h(n), n));
            g[n] = cost;
            prev[n] = i;
            open.add((cost + h(n), n));
          }
        }
      }
    }
    if (prev[goal] == -1 && goal != start) return null;
    final cells = <Offset>[];
    for (var i = goal; i != -1; i = prev[i]) {
      cells.add(pt(i % cols, i ~/ cols));
    }
    final raw = [from, ...cells.reversed.skip(1), to];
    // String pulling: from each point jump to the farthest one still visible.
    final out = <Offset>[from];
    var i = 0;
    while (i < raw.length - 1) {
      var j = raw.length - 1;
      while (j > i + 1 && !segmentFree(raw[i], raw[j])) {
        j--;
      }
      out.add(raw[j]);
      i = j;
    }
    return out;
  }
}

/// Widgets register here; the layer reads it when it plans.
///
/// Entries hold a rect getter rather than a rect: Home scrolls, so a rect
/// captured at build time is stale by the time the cat wants to walk.
class PerchRegistry extends ChangeNotifier {
  /// The one registry the app uses; widgets register here and the layer reads it.
  static final PerchRegistry shared = PerchRegistry();

  final Map<Object, Rect? Function()> _keepOuts = {};
  final Map<Object, (CatPerchKind, CatPlacement, Rect? Function())> _perches =
      {};

  /// Registering, removing or [markLayoutChanged] tell listeners (the cat
  /// layer, which re-checks its spot after a short debounce).
  void addKeepOut(Object owner, Rect? Function() rect) {
    _keepOuts[owner] = rect;
    notifyListeners();
  }

  void markLayoutChanged() => notifyListeners();

  void addPerch(
    Object owner,
    CatPerchKind kind,
    CatPlacement placement,
    Rect? Function() rect,
  ) {
    _perches[owner] = (kind, placement, rect);
    notifyListeners();
  }

  void remove(Object owner) {
    final k = _keepOuts.remove(owner), p = _perches.remove(owner);
    if (k != null || p != null) notifyListeners();
  }

  int get length => _keepOuts.length + _perches.length;

  /// Keep-out rects in global coordinates (null getters and hidden ones skipped).
  List<Rect> keepOuts() => [
    for (final g in _keepOuts.values)
      if (g() case final Rect r) r,
  ];

  List<(CatPerchKind, CatPlacement, Rect)> perches() => [
    for (final e in _perches.values)
      if (e.$3() case final Rect r) (e.$1, e.$2, r),
  ];
}
