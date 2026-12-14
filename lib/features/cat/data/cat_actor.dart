/// CatActor: turns the brain's choices into frames. Pure Dart, no widgets: it
/// holds the cat's position, plays pre-rendered clips in order, walks planned
/// paths and tells the layer whether it still needs frames.
///
/// A performance is a list of runs. A run is a stretch of frames from one
/// clip (an intro, a breathing loop, a walk). Between performances the cat is
/// in one of two hub poses, standing or sitting, and every clip starts and
/// ends at a hub, so runs chain without popping. Clips that leave a hub (lie,
/// sleep, groom, lick, turn away) play their intro backwards to come back:
/// that is the run's exit.
library;

import 'dart:math' as math;
import 'dart:ui';

import 'cat_brain.dart';
import 'cat_emotions.dart';
import 'cat_manifest.dart';
import 'cat_world.dart';

/// What the painter draws this frame.
class CatPose {
  const CatPose({
    required this.clip,
    required this.frame,
    required this.flip,
    required this.anchor,
    this.tilt = 0,
    this.scale = 1,
    this.lift = 0,
  });

  final String clip;
  final int frame;

  /// Face left (the atlases face right).
  final bool flip;

  /// Ground point on screen.
  final Offset anchor;

  /// Radians, from the tilt effect.
  final double tilt;

  /// Extra scale about the anchor, from the puff effect.
  final double scale;

  /// Upward offset in logical px, from the hop and bob effects.
  final double lift;
}

class _Run {
  _Run(
    this.clip,
    this.seq, {
    required this.fps,
    required this.flip,
    this.duration,
    this.cycle = false,
    this.path,
    this.speed = 0,
    this.exit = const [],
    this.exitHub,
  });

  final String clip;
  final List<int> seq;
  final double fps;
  bool flip;

  /// Seconds to play; null plays [seq] once.
  double? duration;
  final bool cycle;
  final List<Offset>? path;

  /// Logical px per second along [path].
  final double speed;

  /// Runs that bring the cat back to a hub if it is cut off after this one.
  final List<_Run> exit;
  final CatHub? exitHub;

  // The state the cat is in once this run is done, filled in by the planner.
  late CatHub hubAfter;
  late bool faceAfter;
  double t = 0;

  bool get isWalk => path != null;
  double get length => duration ?? seq.length / fps;

  int get frame {
    if (seq.isEmpty) return 0;
    final i = (t * fps).floor();
    return cycle ? seq[i % seq.length] : seq[i.clamp(0, seq.length - 1)];
  }
}

/// Planner scratch state: where the cat will be as the runs are appended.
class _Plan {
  _Plan(this.hub, this.face, this.pos);
  CatHub hub;
  bool face;
  Offset pos;
  final List<_Run> runs = [];

  void add(_Run r) {
    r.hubAfter = hub;
    r.faceAfter = face;
    runs.add(r);
  }
}

class CatActor {
  CatActor({
    required this.manifest,
    required this.brain,
    required this.world,
    this.scale = .5,
    this.walkUnitsPerSecond = .75,
  }) : _rng = CatRng(brain.seed ^ 0x5bd1e995) {
    _pos = Offset(world.size.width / 2, world.laneY);
    _still = _hubPose();
  }

  final CatManifest manifest;
  final CatBrain brain;
  CatWorld world;

  /// Logical px per atlas px.
  final double scale;
  final double walkUnitsPerSecond;
  final CatRng _rng;

  late Offset _pos;
  bool _faceRight = true;
  CatHub _hub = CatHub.sit;
  final List<_Run> _runs = [];
  List<_Run> _pendingExit = const [];
  late CatPose _still;
  double _clock = 0;

  CatEmotion? current;
  CatPerchKind? perch;

  /// Seconds of stillness before the next thought.
  double restSeconds = 4;

  Offset get position => _pos;
  bool get facingRight => _faceRight;
  CatHub get hub => _hub;

  /// True while frames are changing; the layer's ticker runs only then.
  bool get animating => _runs.isNotEmpty;

  CatPose get pose {
    if (_runs.isEmpty) return _still;
    final r = _runs.first;
    final fx = current?.fx ?? CatFx.none;
    final live = r.cycle && !r.isWalk;
    return CatPose(
      clip: r.clip,
      frame: r.frame,
      flip: r.flip,
      anchor: _pos,
      tilt: live && fx == CatFx.tilt ? .09 * math.sin(_clock * 2.2) : 0,
      scale: live && fx == CatFx.puff ? 1 + .06 * math.sin(_clock * 3) : 1,
      lift: !(live || (r.isWalk && fx == CatFx.hop))
          ? 0
          : switch (fx) {
              CatFx.hop => 4 * math.sin(_clock * 9).abs(),
              CatFx.bob => 1.5 * math.sin(_clock * 3),
              _ => 0,
            },
    );
  }

  CatPose _hubPose() => _hub == CatHub.stand
      ? CatPose(clip: 'walk', frame: 0, flip: !_faceRight, anchor: _pos)
      : CatPose(
          clip: 'sit',
          frame: manifest.clip('sit').introFrames,
          flip: !_faceRight,
          anchor: _pos,
        );

  // ───────────────────────────── geometry ─────────────────────────────

  CatFootprint _fp(String clip, bool flip) =>
      footprintFor(manifest, manifest.clip(clip), scale: scale, flip: flip);

  /// A footprint covering every clip facing either way: the planner treats
  /// the cat as a point and grows obstacles by this, so whatever it plays on
  /// the way (a turn, a startle) still clears the amounts.
  late final CatFootprint walkFootprint = () {
    Rect? r;
    for (final c in manifest.clips.values) {
      for (final flip in [false, true]) {
        final f = footprintFor(manifest, c, scale: scale, flip: flip).rect;
        r = r == null ? f : r.expandToInclude(f);
      }
    }
    return CatFootprint(r!);
  }();

  /// A world for [size] where the anchor may roam [safe] (the area clear of
  /// the status bar and dock, so the whole sprite stays inside it), with its
  /// lowest stop at [laneY].
  CatWorld buildWorld({
    required Size size,
    required Rect safe,
    required double laneY,
    required List<Rect> keepOuts,
    required List<CatPerchSpot> perches,
  }) {
    final f = walkFootprint.rect;
    return CatWorld(
      size: size,
      bounds: Rect.fromLTRB(
        safe.left - f.left,
        safe.top - f.top,
        math.max(safe.left - f.left, safe.right - f.right),
        math.max(safe.top - f.top, laneY),
      ),
      keepOuts: keepOuts,
      perches: perches,
    );
  }

  /// The current frame's opaque bounds on screen.
  Rect get hitRect {
    final p = pose;
    final box = manifest.clip(p.clip).boxes[p.frame];
    var l = (box.left - manifest.anchor.dx) * scale;
    var r = (box.right - manifest.anchor.dx) * scale;
    if (p.flip) {
      final nl = -r;
      r = -l;
      l = nl;
    }
    final t = (box.top - manifest.anchor.dy) * scale - p.lift;
    final b = (box.bottom - manifest.anchor.dy) * scale - p.lift;
    return Rect.fromLTRB(l, t, r, b).shift(p.anchor);
  }

  /// Which part of the cat a point on screen is, or null if it is off the sprite.
  CatZone? zoneAt(Offset p) {
    final r = hitRect;
    if (!r.contains(p)) return null;
    final u = (p.dx - r.left) / r.width;
    final front = pose.flip ? 1 - u : u; // 0 tail .. 1 nose
    final v = (p.dy - r.top) / r.height;
    if (front > .66 && v < .62) return CatZone.head;
    if (front < .22 && v < .6) return CatZone.tail;
    if (v > .62) return CatZone.belly;
    if (v < .35) return CatZone.back;
    return CatZone.body;
  }

  bool hits(Offset p) => zoneAt(p) != null;

  /// Does the cat's current frame cover any keep-out? (Used by tests and the
  /// layer's own safety net after a layout change.)
  bool overlapsKeepOut() {
    final r = hitRect;
    for (final k in world.keepOuts) {
      if (r.overlaps(k)) return true;
    }
    return false;
  }

  // ───────────────────────────── planning ─────────────────────────────

  _Run _intro(
    CatClip c,
    bool flip, {
    double rate = 1,
    bool reverse = false,
    List<_Run> exit = const [],
    CatHub? exitHub,
  }) {
    final n = c.introFrames;
    return _Run(
      c.name,
      [for (var i = 0; i < n; i++) reverse ? n - 1 - i : i],
      fps: c.introFps * rate,
      flip: flip,
      exit: exit,
      exitHub: exitHub,
    );
  }

  void _toHub(_Plan p, CatHub want) {
    if (p.hub == want) return;
    final sit = manifest.clip('sit');
    final reverse = want == CatHub.stand;
    p.hub = want;
    p.add(_intro(sit, !p.face, reverse: reverse));
  }

  /// Standing, turn in place to face [right].
  void _faceTowards(_Plan p, bool right) {
    if (p.face == right) return;
    _toHub(p, CatHub.stand);
    // The clip turns right to left; mirrored it turns left to right.
    final turn = manifest.clip('turn');
    final flip = !p.face;
    p.face = right;
    p.add(_intro(turn, flip));
  }

  static bool _goesSideways(Offset a, Offset b) =>
      (b.dx - a.dx).abs() > .35 * (b.dy - a.dy).abs();

  void _walk(_Plan p, List<Offset> path, double rate) {
    if (path.length < 2) return;
    final walk = manifest.clip('walk');
    _toHub(p, CatHub.stand);
    if (_goesSideways(path[0], path[1])) {
      _faceTowards(p, path[1].dx > path[0].dx);
    }
    final startFlip = !p.face;
    final outro = _intro(walk, startFlip, reverse: true, rate: rate);
    p.add(
      _intro(walk, startFlip, rate: rate, exit: [outro], exitHub: CatHub.stand),
    );
    var len = 0.0;
    for (var i = 1; i < path.length; i++) {
      len += (path[i] - path[i - 1]).distance;
    }
    final speed = walkUnitsPerSecond * manifest.pxPerUnit * scale * rate;
    // Face along the last sideways segment on arrival.
    for (var i = path.length - 1; i > 0; i--) {
      if (_goesSideways(path[i - 1], path[i])) {
        p.face = path[i].dx > path[i - 1].dx;
        break;
      }
    }
    p.pos = path.last;
    p.add(
      _Run(
        'walk',
        [for (var i = 0; i < walk.loopFrames; i++) walk.introFrames + i],
        fps: walk.loopFps * rate,
        flip: startFlip,
        cycle: true,
        duration: len / speed,
        path: path,
        speed: speed,
        exit: [outro],
        exitHub: CatHub.stand,
      ),
    );
    p.add(outro);
  }

  /// Express [e] where the cat stands: hub change, intro, loop (and the exit,
  /// which is left pending until something else happens).
  void _express(_Plan p, CatEmotion e) {
    final c = manifest.clip(e.clip == 'walk' ? 'sit' : e.clip);
    if (c.name == 'sit') {
      _toHub(p, CatHub.sit);
      p.add(_loopRun(c, !p.face, e, const []));
      return;
    }
    if (c.hubIn == CatHub.stand) {
      _toHub(p, CatHub.stand);
      if (!e.away) _faceTowards(p, p.pos.dx < world.size.width / 2);
    } else {
      _toHub(p, CatHub.sit);
    }
    final flip = !p.face;
    if (c.loopMode == CatLoopMode.none) {
      if (c.name == 'turn') {
        p.face = !p.face;
      }
      p.hub = c.hubOut;
      p.add(_intro(c, flip, rate: e.rate));
      return;
    }
    final back = _intro(c, flip, reverse: true);
    p.add(_intro(c, flip, rate: e.rate, exit: [back], exitHub: c.hubIn));
    p.add(_loopRun(c, flip, e, [back]));
  }

  _Run _loopRun(CatClip c, bool flip, CatEmotion e, List<_Run> exit) {
    final seq = <int>[for (var i = 0; i < c.loopFrames; i++) c.introFrames + i];
    if (c.loopMode == CatLoopMode.pingpong) {
      for (var i = c.loopFrames - 2; i >= 1; i--) {
        seq.add(c.introFrames + i);
      }
    }
    final fps = c.loopFps * e.rate;
    final hold = c.loopMode == CatLoopMode.loop
        ? math.min(e.hold, 5.0) // a short burst; the rest is a held frame
        : math.min(e.hold, 3.0);
    final cycles = math.max(1, (hold * fps / seq.length).ceil());
    return _Run(
      c.name,
      seq,
      fps: fps,
      flip: flip,
      cycle: true,
      duration: cycles * seq.length / fps,
      exit: exit,
      exitHub: exit.isEmpty ? null : c.hubIn,
    );
  }

  // ───────────────────────────── perches ─────────────────────────────

  /// Stand points (anchor, face-left, kind) where [clip] fits, preferred kind
  /// first, the rest shuffled so the cat roams.
  List<(Offset, bool, CatPerchKind)> _candidates(
    String clip,
    CatPerchKind? want,
  ) {
    final out = <(Offset, bool, CatPerchKind)>[];
    const gap = 6.0;
    final b = world.bounds;
    for (final s in world.perches) {
      for (final flip in [true, false]) {
        final fp = _fp(clip, flip);
        double x, y;
        switch (s.placement) {
          case CatPlacement.rightOf:
            if (!flip) {
              continue; // sits right of the figures, looks left at them
            }
            x = s.rect.right + gap - fp.rect.left;
            y = s.rect.bottom;
          case CatPlacement.leftOf:
            if (flip) continue;
            x = s.rect.left - gap - fp.rect.right;
            y = s.rect.bottom;
          case CatPlacement.topEdge:
            x = s.rect.left + s.rect.width * (.15 + .7 * _rng.next());
            y = s.rect.top + 3;
        }
        if (y < b.top || y > b.bottom || x < b.left || x > b.right) continue;
        final a = Offset(x, y);
        if (world.clearAt(a, fp)) out.add((a, flip, s.kind));
      }
    }
    // The dock lane is always on offer: a few stops along it.
    for (var i = 0; i < 4; i++) {
      final flip = _rng.next() < .5;
      final fp = _fp(clip, flip);
      final x = b.left + (b.width) * _rng.next();
      final a = Offset(x, b.bottom);
      if (world.clearAt(a, fp)) out.add((a, flip, CatPerchKind.dock));
    }
    void shuffle(List<(Offset, bool, CatPerchKind)> l) {
      for (var i = l.length - 1; i > 0; i--) {
        final j = _rng.nextInt(i + 1);
        final t = l[i];
        l[i] = l[j];
        l[j] = t;
      }
    }

    final head = out.where((e) => e.$3 == want).toList();
    final tail = out.where((e) => e.$3 != want).toList();
    shuffle(head);
    shuffle(tail);
    return [...head, ...tail];
  }

  // ───────────────────────────── driving ─────────────────────────────

  /// Every clip the cat is drawing or may draw next (the current pose, the
  /// runs left, and the exits it owes), so the layer never evicts one of them.
  Set<String> get activeClips => {
    pose.clip,
    for (final r in _runs) ...[r.clip, for (final x in r.exit) x.clip],
    for (final x in _pendingExit) x.clip,
  };

  /// Put the cat somewhere valid without animating: first show, a changed
  /// layout, or reduced motion. It sits. False when no clear spot exists (the
  /// cat is left where it was and the layer keeps it hidden).
  bool settle({CatPerchKind? near}) {
    _runs.clear();
    _pendingExit = const [];
    _hub = CatHub.sit;
    final c = _candidates('sit', near ?? CatPerchKind.dock);
    if (c.isNotEmpty) {
      _pos = c.first.$1;
      _faceRight = !c.first.$2;
      perch = c.first.$3;
    }
    _still = _hubPose();
    return c.isNotEmpty;
  }

  /// Is the cat's current frame still clear of every amount?
  bool get spotIsClear =>
      !overlapsKeepOut() && world.clearAt(_pos, _fp(pose.clip, pose.flip));

  /// Choose and start the next thing. [hour] is the local hour.
  void think({required int hour}) {
    perform(brain.nextIdle(hour: hour));
  }

  /// Start [e]. What is running is brought to a safe stop first: loops end at
  /// once, a walk stops where it is, then the exit plays and [e] begins.
  void perform(CatEmotion e) {
    CatHub hub = _hub;
    var face = _faceRight;
    var pending = _pendingExit;
    _pendingExit = const [];
    if (_runs.isNotEmpty) {
      final r = _runs.first;
      _runs.removeRange(1, _runs.length);
      if (r.cycle) r.duration = r.t; // ends on the next advance
      hub = r.exit.isEmpty ? r.hubAfter : (r.exitHub ?? r.hubAfter);
      face = r.isWalk ? _faceRight : r.faceAfter;
      pending = r.exit;
    }
    current = e;
    final p = _Plan(hub, face, _pos);
    p.runs.addAll([
      for (final x in pending)
        x
          ..flip = !face
          ..hubAfter = hub
          ..faceAfter = face,
    ]);

    final clipName = e.clip == 'walk' ? 'sit' : e.clip;
    final fpHere = _fp(clipName, !face);
    final needMove =
        e.walks ||
        (e.perch != null && perch != e.perch) ||
        !world.clearAt(_pos, fpHere);
    if (needMove) {
      final nav = CatNav(world, walkFootprint);
      for (final cand in _candidates(clipName, e.perch)) {
        final path = nav.plan(_pos, cand.$1);
        if (path == null) continue;
        var len = 0.0;
        for (var i = 1; i < path.length; i++) {
          len += (path[i] - path[i - 1]).distance;
        }
        if (len < 40 && e.walks) continue; // a walk should go somewhere
        _walk(p, path, e.walks ? e.rate : 1);
        perch = cand.$3;
        // Arrive looking where the perch wants (a turn in place if needed).
        final sitting =
            clipName == 'sit' || manifest.clip(clipName).hubIn == CatHub.sit;
        if (!e.walks && sitting) _faceTowards(p, !cand.$2);
        break;
      }
    }
    // A walk with nowhere to go is not walked on the spot: a walk loop held
    // as a pose is the frozen mid-stride frame. The cat just stays.
    if (e.clip != 'walk') _express(p, e);
    // A long rest is held on one frame, so end seated: the standing hub is a
    // walk frame and reads as frozen mid-stride. A posed loop (lie, sleep)
    // keeps its pose and plays its exit later.
    if (p.hub == CatHub.stand && (p.runs.isEmpty || p.runs.last.exit.isEmpty)) {
      _toHub(p, CatHub.sit);
    }
    // Long still rests (20 to 90 s): the ticker is stopped for all of it.
    restSeconds = 20 + _rng.next() * 70;
    _runs.addAll(p.runs);
    if (_runs.isEmpty) _finish();
  }

  void _finish() {
    // Nothing was planned: stay put.
    _still = _hubPose();
  }

  /// Advance time by [dt] seconds.
  void advance(double dt) {
    if (_runs.isEmpty) return;
    _clock += dt;
    final r = _runs.first;
    r.t += dt;
    if (r.isWalk) _stepWalk(r);
    if (r.t >= r.length) _complete(r);
  }

  void _stepWalk(_Run r) {
    final path = r.path!;
    var d = math.min(r.t, r.length) * r.speed;
    for (var i = 1; i < path.length; i++) {
      final seg = (path[i] - path[i - 1]).distance;
      if (d <= seg || i == path.length - 1) {
        final k = seg == 0 ? 1.0 : (d / seg).clamp(0.0, 1.0);
        _pos = path[i - 1] + (path[i] - path[i - 1]) * k;
        if (_goesSideways(path[i - 1], path[i])) {
          _faceRight = path[i].dx > path[i - 1].dx;
          r.flip = !_faceRight;
        }
        return;
      }
      d -= seg;
    }
  }

  void _complete(_Run r) {
    _runs.removeAt(0);
    _hub = r.exit.isEmpty ? r.hubAfter : (r.exitHub ?? r.hubAfter);
    if (!r.isWalk) _faceRight = r.faceAfter;
    if (r.isWalk) {
      _stepWalk(r); // lands on the end of the path, or where it was cut short
    }
    if (_runs.isEmpty) {
      _pendingExit = r.exit;
      final posed = r.exit.isNotEmpty && !r.isWalk;
      _still = posed
          ? CatPose(
              clip: r.clip,
              frame: r.cycle ? r.seq.first : r.seq.last,
              flip: r.flip,
              anchor: _pos,
            )
          : _hubPose();
    }
  }
}
