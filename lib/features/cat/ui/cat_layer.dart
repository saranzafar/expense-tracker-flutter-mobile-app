import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart' show DashboardStats;
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../data/cat_actor.dart';
import '../data/cat_assets.dart';
import '../data/cat_brain.dart';
import '../data/cat_emotions.dart';
import '../data/cat_events.dart';
import '../data/cat_manifest.dart';
import '../data/cat_prefs.dart';
import '../data/cat_state.dart';
import '../data/cat_world.dart';

/// The cat overlay: one full-size layer that paints a single sprite.
///
/// Mounted in the shell's body stack, above the tab pages and below the "+"
/// tray. Sheets, drawers and the Dynamic Island sit above the whole shell, so
/// they cover it without any z-order handling here.
///
/// Cost model. The sprite is one Canvas.drawAtlas call per frame from a
/// pre-rendered atlas, inside a RepaintBoundary, so the page never repaints
/// for it. One Ticker drives it and the Ticker runs only while something is
/// changing: it stops when the cat is still (a pose held, a nap), when the
/// layer is hidden (another tab, a sheet or the keyboard, a scroll, the app in
/// the background), under reduced motion, and never exists when the toggle is
/// off. While it is still, a plain Timer wakes the brain for the next thought.
class CatLayer extends ConsumerStatefulWidget {
  const CatLayer({
    super.key,
    required this.active,
    required this.bottomReserved,
  });

  /// The Home tab is showing.
  final bool active;

  /// Height at the bottom (the dock and the gesture bar) the cat never enters.
  final double bottomReserved;

  @override
  ConsumerState<CatLayer> createState() => CatLayerState();
}

class _Repaint extends ChangeNotifier {
  void poke() => notifyListeners();
}

class CatLayerState extends ConsumerState<CatLayer>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// Decoded atlases kept at once (about 6 to 12 MB each at 2048 px wide).
  // One performance needs at most sit, walk, turn, its own clip and the pose
  // being held (which can be another clip's exit).
  static const _atlasCap = 5;

  /// After this long away the cat misses you.
  static const _absenceHours = 6.0;

  final _repaint = _Repaint();
  final _boxKey = GlobalKey();
  final LinkedHashMap<String, ui.Image> _atlas = LinkedHashMap();

  Ticker? _ticker;
  Timer? _thinkTimer;
  Timer? _revalidateTimer;
  CatManifest? _manifest;
  CatBrain? _brain;
  CatActor? _actor;
  bool _loadingManifest = false;
  bool _placed = false;
  bool _atlasDark = false;
  int _token = 0;
  Duration _last = Duration.zero;
  double _alpha = 0;
  double _alphaTarget = 0;
  DateTime? _lastDecay;
  DateTime? _pausedAt;
  bool _absenceConsumed = false;
  // No clear spot on this layout: the cat stays hidden until one opens up.
  bool _noSpot = false;
  CatEvent? _pendingEvent;
  double _pendingHours = 0;

  // The latest inputs from build(); _reconcile() acts on changes.
  bool _enabled = false;
  bool _visible = false;
  bool _reduced = false;
  bool _dark = false;
  bool _resumed = true;

  @visibleForTesting
  bool get debugTickerActive => _ticker?.isActive ?? false;
  @visibleForTesting
  bool get debugTimerActive => _thinkTimer?.isActive ?? false;
  @visibleForTesting
  CatActor? get debugActor => _actor;
  @visibleForTesting
  double get debugAlpha => _alpha;
  @visibleForTesting
  CatBrain? get debugBrain => _brain;
  @visibleForTesting
  bool get debugNoSpot => _noSpot;
  @visibleForTesting
  void debugRevalidate() => _revalidate();
  @visibleForTesting
  int get debugAtlasCount => _atlas.length;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PerchRegistry.shared.addListener(_scheduleRevalidate);
    ref.listenManual<AsyncValue<DashboardStats>>(
      dashboardStatsProvider,
      _onStats,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PerchRegistry.shared.removeListener(_scheduleRevalidate);
    _teardown();
    _ticker?.dispose();
    _ticker = null;
    _repaint.dispose();
    super.dispose();
  }

  // ───────────────────────────── lifecycle ─────────────────────────────

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final away = state != AppLifecycleState.resumed;
    if (away && _resumed) {
      final now = ref.read(clockProvider)();
      _pausedAt = now;
      unawaited(_saveLastSeen(now));
      setState(() => _resumed = false);
    } else if (!away && !_resumed) {
      final since = _pausedAt;
      if (since != null) {
        final hours =
            ref.read(clockProvider)().difference(since).inMinutes / 60;
        if (hours >= _absenceHours) {
          _pendingEvent = CatEvent.absence;
          _pendingHours = hours;
        }
      }
      setState(() => _resumed = true);
    }
  }

  @override
  void didChangeMetrics() => _scheduleRevalidate();

  Future<void> _saveLastSeen(DateTime now) async {
    try {
      await ref.read(catPrefsRepoProvider).writeLastSeen(now);
    } catch (_) {
      // Not worth surfacing: the cat just forgets how long you were away.
    }
  }

  // ───────────────────────────── reconcile ─────────────────────────────

  Future<void> _reconcile() async {
    if (!mounted) return;
    if (!_enabled) {
      _teardown();
      return;
    }
    if (_manifest == null) {
      if (_loadingManifest) return;
      _loadingManifest = true;
      try {
        _manifest = await ref.read(catAssetsProvider).manifest();
      } catch (_) {
        _loadingManifest = false;
        return; // no assets, no cat
      }
      _loadingManifest = false;
      if (!mounted || !_enabled) return;
    }
    if (_atlasDark != _dark) {
      _dropAtlases();
      _atlasDark = _dark;
    }
    if (_visible) {
      await _show();
    } else {
      _hide();
    }
  }

  void _ensureActor() {
    if (_actor != null) return;
    // The brain outlives the toggle: switching the cat off and on keeps its
    // moods instead of rolling a new personality.
    final brain = _brain ??= CatBrain(seed: ref.read(catSeedProvider));
    final box = _boxKey.currentContext?.findRenderObject() as RenderBox?;
    _actor = CatActor(
      manifest: _manifest!,
      brain: brain,
      world: CatWorld(
        size: box?.size ?? Size.zero,
        bounds: Rect.zero,
        keepOuts: const [],
        perches: const [],
      ),
    );
    // The launch absence is spent once; a toggle must not replay "missed you".
    final hours = _absenceConsumed ? 0.0 : ref.read(catAbsenceHoursProvider);
    _absenceConsumed = true;
    if (hours >= _absenceHours) {
      _pendingEvent = CatEvent.absence;
      _pendingHours = hours;
    }
    _lastDecay = ref.read(clockProvider)();
  }

  Future<void> _show() async {
    final box = _boxKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || box.size.isEmpty) return;
    _ensureActor();
    final act = _actor!;
    await _ensure({'sit', 'walk', ...act.activeClips});
    if (!mounted || !_visible || !_enabled) return;
    act.world = _measure();
    // First show, or the page moved under the cat: put it somewhere clear.
    if (!_placed || _noSpot || !act.spotIsClear) {
      final ok = act.settle(near: CatPerchKind.balance);
      _placed = true;
      _noSpot = !ok;
      if (!ok) {
        // Nowhere clear to sit: better absent than on top of a figure.
        _hide();
        _retryNoSpot();
        return;
      }
    }
    _alphaTarget = 1;
    if (_reduced) {
      // Reduced motion: it appears at a perch and sits. No ticker, no timer.
      _alpha = 1;
      _ticker?.stop();
      _thinkTimer?.cancel();
      _repaint.poke();
      return;
    }
    _startTicker();
    if (_pendingEvent != null) {
      _thinkTimer?.cancel();
      _thinkTimer = Timer(const Duration(microseconds: 900000), () {
        final b = _brain, pending = _pendingEvent;
        if (b == null || pending == null || !_visible || _noSpot) return;
        // Cleared only once it plays: hidden in this window, it is kept.
        _pendingEvent = null;
        _perform(b.onEvent(pending, hours: _pendingHours));
      });
    } else if (!act.animating && !(_thinkTimer?.isActive ?? false)) {
      _scheduleThink(2);
    }
  }

  void _hide() {
    _alphaTarget = 0;
    _thinkTimer?.cancel();
    _token++; // abandon any performance still loading
    if (_alpha > 0 && !_reduced && widget.active) {
      _startTicker(); // just to fade out (scroll, keyboard); leaving Home is instant
    } else {
      _alpha = 0;
      _ticker?.stop();
      _repaint.poke();
    }
  }

  void _teardown() {
    _thinkTimer?.cancel();
    _thinkTimer = null;
    _revalidateTimer?.cancel();
    _revalidateTimer = null;
    // Stop, never dispose: SingleTickerProviderStateMixin allows one
    // createTicker per State, so toggling the cat off and on must reuse it.
    _ticker?.stop();
    _dropAtlases();
    _actor = null; // the brain is kept (see _ensureActor)
    _placed = false;
    _noSpot = false;
    _alpha = 0;
    _alphaTarget = 0;
    _token++;
  }

  void _dropAtlases() {
    for (final i in _atlas.values) {
      i.dispose();
    }
    _atlas.clear();
  }

  // ───────────────────────────── frames ─────────────────────────────

  void _startTicker() {
    final t = _ticker ??= createTicker(_tick);
    if (!t.isActive) {
      _last = Duration.zero;
      t.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = elapsed;
    final fade = AppMotion.fast.inMicroseconds / 1e6;
    if (_alpha < _alphaTarget) {
      _alpha = math.min(_alphaTarget, _alpha + dt / fade);
    } else if (_alpha > _alphaTarget) {
      _alpha = math.max(_alphaTarget, _alpha - dt / fade);
    }
    final act = _actor;
    final run = _visible && !_reduced && act != null;
    if (run && act.animating) {
      act.advance(dt);
      if (!act.animating) _scheduleThink(act.restSeconds);
    }
    _repaint.poke();
    final needFrames = (run && act.animating) || _alpha != _alphaTarget;
    if (!needFrames) _ticker?.stop();
  }

  void _scheduleThink(double seconds) {
    _thinkTimer?.cancel();
    _thinkTimer = Timer(
      Duration(microseconds: (seconds * 1e6).round()),
      _think,
    );
  }

  void _think() {
    final b = _brain;
    final act = _actor;
    if (!mounted || b == null || act == null || !_visible || _reduced) return;
    if (_noSpot) return;
    final now = ref.read(clockProvider)();
    _decay(now);
    _perform(b.nextIdle(hour: now.hour));
  }

  void _decay(DateTime now) {
    final last = _lastDecay;
    _lastDecay = now;
    if (last != null) {
      _brain?.decay(now.difference(last).inMicroseconds / 1e6, now.hour);
    }
  }

  Future<void> _perform(CatEmotion e) async {
    final act = _actor;
    if (act == null || !_visible || _reduced || _noSpot) return;
    final token = ++_token;
    _thinkTimer?.cancel();
    await _ensure({'sit', 'walk', 'turn', e.clip, ...act.activeClips});
    if (!mounted || token != _token || !_visible || _reduced || _actor != act) {
      return;
    }
    act.world = _measure();
    act.perform(e);
    if (act.animating) {
      _startTicker();
    } else {
      _scheduleThink(act.restSeconds);
    }
  }

  // ───────────────────────────── atlases ─────────────────────────────

  Future<void> _ensure(Set<String> clips) async {
    final loads = <Future<void>>[];
    for (final c in clips) {
      final have = _atlas.remove(c);
      if (have != null) {
        _atlas[c] = have; // most recently used goes last
      } else {
        loads.add(_load(c));
      }
    }
    if (loads.isNotEmpty) await Future.wait(loads);
    while (_atlas.length > _atlasCap) {
      final victim = _atlas.keys.firstWhere(
        (k) => !clips.contains(k),
        orElse: () => '',
      );
      if (victim.isEmpty) break;
      _atlas.remove(victim)?.dispose();
    }
  }

  Future<void> _load(String clip) async {
    final dark = _atlasDark;
    final ui.Image img;
    try {
      img = await ref.read(catAssetsProvider).atlas(dark: dark, clip: clip);
    } catch (_) {
      return;
    }
    if (!mounted || !_enabled || dark != _atlasDark) {
      img.dispose();
      return;
    }
    _atlas.remove(clip)?.dispose();
    _atlas[clip] = img;
  }

  // ───────────────────────────── world ─────────────────────────────

  CatWorld _measure() {
    final act = _actor!;
    final box = _boxKey.currentContext?.findRenderObject() as RenderBox?;
    final size = box?.size ?? act.world.size;
    if (box == null || !box.attached) return act.world;
    Rect local(Rect g) => _localRect(box, g);
    final view = Offset.zero & size;
    final reg = ref.read(perchRegistryProvider);
    final pad = MediaQuery.paddingOf(context);
    final lane = size.height - widget.bottomReserved;
    return act.buildWorld(
      size: size,
      safe: Rect.fromLTRB(
        AppSpacing.sm,
        pad.top + AppSpacing.xxxl,
        size.width - AppSpacing.sm,
        lane,
      ),
      laneY: lane,
      keepOuts: _keepOutsLocal(box),
      perches: [
        for (final p in reg.perches())
          if (local(p.$3).overlaps(view)) CatPerchSpot(p.$1, p.$2, local(p.$3)),
      ],
    );
  }

  static Rect _localRect(RenderBox box, Rect g) => Rect.fromPoints(
    box.globalToLocal(g.topLeft),
    box.globalToLocal(g.bottomRight),
  );

  /// Registered keep-outs on screen, in this layer's coordinates, read fresh.
  List<Rect> _keepOutsLocal(RenderBox box) {
    final view = Offset.zero & box.size;
    return [
      for (final r in ref.read(perchRegistryProvider).keepOuts())
        if (_localRect(box, r).overlaps(view)) _localRect(box, r),
    ];
  }

  /// True when [p] lies inside a keep-out: that point belongs to a figure or a
  /// control, so the cat never takes the tap, wherever it thinks it is.
  bool _inKeepOut(Offset p) {
    final box = _boxKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return false;
    for (final k in _keepOutsLocal(box)) {
      if (k.contains(p)) return true;
    }
    return false;
  }

  // ───────────────────────────── revalidate ─────────────────────────────

  /// Something moved under the cat (rotation, keyboard, a card appearing, a
  /// list loading). Wait for the layout to stop changing, then check.
  void _scheduleRevalidate() {
    if (!_enabled || _actor == null) return;
    _revalidateTimer?.cancel();
    _revalidateTimer = Timer(
      const Duration(microseconds: 300000), // layout debounce, not an animation
      _revalidate,
    );
  }

  /// settle() samples spots at random, so one miss is not proof that nothing
  /// is clear. Try again later, without a ticker; a layout change sooner
  /// replaces this timer.
  void _retryNoSpot() {
    _revalidateTimer?.cancel();
    _revalidateTimer = Timer(const Duration(seconds: 30), _revalidate);
  }

  /// Re-measure the world; if the cat's spot is no longer clear, move it (or
  /// hide it when there is nowhere clear). Costs nothing while nothing moved:
  /// no ticker, one geometry check.
  void _revalidate() {
    final act = _actor;
    if (!mounted || act == null || !_visible || !_placed || _manifest == null) {
      return;
    }
    if (act.animating) {
      _scheduleRevalidate(); // let the move finish first
      return;
    }
    act.world = _measure();
    if (act.spotIsClear && !_noSpot) return;
    final ok = act.settle(near: act.perch);
    _noSpot = !ok;
    if (!ok) {
      _hide();
      _retryNoSpot();
      return;
    }
    _alphaTarget = 1;
    if (_reduced) {
      _alpha = 1;
      _repaint.poke();
      return;
    }
    _startTicker(); // fade back in if it was hidden
    _repaint.poke();
    if (!(_thinkTimer?.isActive ?? false)) _scheduleThink(act.restSeconds);
  }

  // ───────────────────────────── input ─────────────────────────────

  void _onStats(
    AsyncValue<DashboardStats>? prev,
    AsyncValue<DashboardStats> next,
  ) {
    final p = prev?.valueOrNull, n = next.valueOrNull;
    final brain = _brain;
    if (p == null || n == null || brain == null) return;
    final ev = classifyStatsChange(
      prevIncomeMinor: p.monthIncomeMinor,
      prevExpenseMinor: p.monthExpenseMinor,
      incomeMinor: n.monthIncomeMinor,
      expenseMinor: n.monthExpenseMinor,
    );
    if (ev == null) return;
    if (_visible && !_reduced && !_noSpot) {
      _perform(brain.onEvent(ev));
    } else {
      // Saved from a drawer or another tab: the cat reacts when you are back.
      _pendingEvent = ev;
      _pendingHours = 0;
    }
  }

  void _onTapUp(TapUpDetails d) {
    final act = _actor, brain = _brain;
    if (act == null || brain == null || !_visible || _reduced || _noSpot) return;
    final zone = act.zoneAt(d.localPosition) ?? CatZone.body;
    final now = ref.read(clockProvider)();
    _decay(now);
    final r = brain.onTap(zone, now.millisecondsSinceEpoch / 1000);
    AppHaptics.light();
    _perform(r.emotion);
  }

  // ───────────────────────────── build ─────────────────────────────

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(catEnabledProvider);
    final scrolling = ref.watch(catScrollingProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final reduced = AppMotion.reduced(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    // A sheet, drawer or page above Home covers the cat; stop work while it does.
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    final visible =
        enabled &&
        widget.active &&
        !scrolling &&
        !keyboard &&
        current &&
        _resumed;
    final changed =
        enabled != _enabled ||
        visible != _visible ||
        reduced != _reduced ||
        dark != _dark;
    _enabled = enabled;
    _visible = visible;
    _reduced = reduced;
    _dark = dark;
    if (changed || (enabled && _manifest == null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reconcile());
    }
    if (!enabled) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: GestureDetector(
          // Only the sprite's own bounds are hit; everywhere else the tap goes
          // to the page underneath (see _CatPainter.hitTest).
          behavior: HitTestBehavior.deferToChild,
          onTapUp: _onTapUp,
          child: SizedBox.expand(
            key: _boxKey,
            child: CustomPaint(painter: _CatPainter(this)),
          ),
        ),
      ),
    );
  }
}

class _CatPainter extends CustomPainter {
  _CatPainter(this._s) : super(repaint: _s._repaint);

  final CatLayerState _s;
  final Paint _paint = Paint()
    ..filterQuality = FilterQuality.medium
    ..isAntiAlias = true;
  final List<ui.RSTransform> _xf = [ui.RSTransform(1, 0, 0, 0)];
  final List<Rect> _src = [Rect.zero];

  @override
  void paint(Canvas canvas, Size size) {
    final act = _s._actor, man = _s._manifest;
    // Hard guarantee: nothing is painted unless Home is the showing tab.
    if (!_s.widget.active || act == null || man == null || _s._alpha <= 0) {
      return;
    }
    final pose = act.pose;
    final img = _s._atlas[pose.clip];
    if (img == null) return;
    _src[0] = man.clip(pose.clip).cellRect(pose.frame, man.cell);
    _xf[0] = ui.RSTransform.fromComponents(
      rotation: 0,
      scale: act.scale,
      anchorX: man.anchor.dx,
      anchorY: man.anchor.dy,
      translateX: 0,
      translateY: 0,
    );
    _paint.color = Colors.white.withValues(alpha: _s._alpha);
    canvas.save();
    canvas.translate(pose.anchor.dx, pose.anchor.dy - pose.lift);
    if (pose.flip) canvas.scale(-1, 1);
    if (pose.tilt != 0) canvas.rotate(pose.tilt);
    if (pose.scale != 1) canvas.scale(pose.scale);
    canvas.drawAtlas(img, _xf, _src, null, null, null, _paint);
    canvas.restore();
  }

  /// A tap belongs to the cat only if it lands on the sprite's own bounds, the
  /// cat is actually showing and it is not under a keep-out (a control or a
  /// figure always gets its tap). Under reduced motion the cat is not
  /// interactive. Anything else falls through to the page.
  @override
  bool? hitTest(Offset position) =>
      _s.widget.active &&
      !_s._reduced &&
      !_s._noSpot &&
      _s._alpha > .6 &&
      (_s._actor?.hits(position) ?? false) &&
      !_s._inKeepOut(position);

  @override
  bool shouldRepaint(_CatPainter old) => old._s != _s;
}
