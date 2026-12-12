/// CatBrain: the cat's mind. Pure Dart, no Flutter, no clock of its own, so a
/// seed plus a script of events always plays out the same way.
///
/// Five moods (affection, energy, curiosity, annoyance, trust) each drift back
/// to a per-install baseline. Choosing what to do next is a softmax over the
/// emotion table, so the cat is mostly predictable and sometimes not. A tap
/// passes a refusal gate first: the cat often declines, and declines more the
/// more it is poked. Nothing here ever shows text.
library;

import 'dart:math' as math;

import 'cat_emotions.dart';

/// Mulberry32. Dart's own [math.Random] makes no promise about its sequence
/// across SDK versions, and the cat's personality has to survive an update.
class CatRng {
  CatRng(int seed) : _a = seed & _mask;

  static const int _mask = 0xFFFFFFFF;
  int _a;

  static int _imul(int a, int b) => (a * b) & _mask;

  /// Uniform in [0, 1).
  double next() {
    _a = (_a + 0x6D2B79F5) & _mask;
    var t = _a;
    t = _imul(t ^ (t >>> 15), t | 1);
    t = ((t + _imul(t ^ (t >>> 7), t | 61)) & _mask) ^ t;
    return ((t ^ (t >>> 14)) & _mask) / 4294967296;
  }

  int nextInt(int n) => (next() * n).floor().clamp(0, n - 1);
}

/// What the app tells the cat happened.
enum CatEvent {
  /// Any new expense or other ledger record.
  recordSaved,
  income,

  /// An expense that is large next to this month's spending.
  bigExpense,

  /// The app was closed for a long time (the "hours" argument of onEvent).
  absence,
  night,
}

/// What a tap landed on, from where it hit the sprite.
enum CatZone { head, back, belly, tail, body }

class CatMood {
  CatMood(
    this.affection,
    this.energy,
    this.curiosity,
    this.annoyance,
    this.trust,
  );

  double affection;
  double energy;
  double curiosity;
  double annoyance;
  double trust;

  CatMood copy() => CatMood(affection, energy, curiosity, annoyance, trust);

  /// The mood as a -1..1 vector, in [CatAxis] order.
  List<double> get vector => [
    for (final v in [affection, energy, curiosity, annoyance, trust]) v * 2 - 1,
  ];
}

/// Extra context for one choice.
class CatContext {
  const CatContext({this.zone, this.night = false, this.only, this.bonus});

  final CatZone? zone;
  final bool night;

  /// Restrict the choice to these emotion names (event reactions).
  final List<String>? only;

  /// Added to the score of every emotion in a group.
  final Map<CatGroup, double>? bonus;
}

/// The result of a tap.
class CatReaction {
  const CatReaction(this.emotion, {required this.refused});
  final CatEmotion emotion;

  /// The cat declined: it turned its back, yawned or pointedly groomed.
  final bool refused;
}

class CatBrain {
  CatBrain({required int seed, List<CatEmotion>? emotions})
    : seed = seed & 0xFFFFFFFF,
      emotions = emotions ?? kCatEmotions,
      _rng = CatRng(seed) {
    // The personality is drawn first and the choice stream after it, so the
    // same install always has the same temperament.
    stubbornness = .2 + .6 * _rng.next();
    double o() => (_rng.next() - .5) * .2;
    baseline = CatMood(
      .55 + o(),
      .55 + o(),
      .5 + o(),
      .15 + o().abs(),
      .5 + o(),
    );
    mood = baseline.copy();
  }

  final int seed;
  final List<CatEmotion> emotions;
  final CatRng _rng;

  /// 0.2..0.8. How readily this cat says no.
  late final double stubbornness;
  late final CatMood baseline;
  late final CatMood mood;

  final List<int> _recent = [];
  final List<double> _taps = [];

  /// Softmax temperature of the last choice (curious cats explore more).
  double temperature = .6;

  int tapCount = 0;
  int refusedCount = 0;

  /// One free pass: the next tap is never refused (set after a long absence,
  /// so the first touch on return is welcome).
  bool protectNext = false;

  /// Recently chosen emotion ids, oldest first (at most six).
  List<int> get recent => List.unmodifiable(_recent);

  static double _clamp01(double v) => v.clamp(0.0, 1.0);

  void add({
    double affection = 0,
    double energy = 0,
    double curiosity = 0,
    double annoyance = 0,
    double trust = 0,
  }) {
    mood.affection = _clamp01(mood.affection + affection);
    mood.energy = _clamp01(mood.energy + energy);
    mood.curiosity = _clamp01(mood.curiosity + curiosity);
    mood.annoyance = _clamp01(mood.annoyance + annoyance);
    mood.trust = _clamp01(mood.trust + trust);
  }

  /// Drift toward the baseline. [dtSeconds] is real elapsed time (the caller
  /// reads it from the app clock); [hour] is the local hour, 0..23. Energy
  /// sinks at night regardless of baseline.
  void decay(double dtSeconds, int hour) {
    if (dtSeconds <= 0) return;
    final night = hour >= 23 || hour < 6;
    final slow = 1 - math.exp(-dtSeconds / 90);
    final fast = 1 - math.exp(-dtSeconds / 60);
    mood.affection += (baseline.affection - mood.affection) * slow;
    mood.curiosity += (baseline.curiosity - mood.curiosity) * slow;
    mood.annoyance += (baseline.annoyance - mood.annoyance) * slow;
    mood.trust += (baseline.trust - mood.trust) * slow;
    mood.energy += ((night ? .15 : baseline.energy) - mood.energy) * fast;
  }

  /// Probability the next tap is declined.
  double get refusalP =>
      (.15 + .5 * mood.annoyance + .3 * stubbornness - .3 * mood.affection)
          .clamp(.02, .9);

  /// Each emotion's probability for [ctx]. Sums to 1.
  List<double> probabilities([CatContext ctx = const CatContext()]) {
    final c = mood.vector;
    temperature = (.3 + .6 * mood.curiosity - .25 * (1 - mood.energy)).clamp(
      .2,
      1.0,
    );
    final last = _recent.isEmpty ? -1 : _recent.last;
    final repeated =
        _recent.length >= 2 &&
            _recent[_recent.length - 1] == _recent[_recent.length - 2]
        ? _recent.last
        : -1;
    final scores = <double>[
      for (final e in emotions)
        _score(e, c, ctx, hysteresis: e.id == last, banned: e.id == repeated),
    ];
    final mx = scores.reduce(math.max);
    final ex = [for (final s in scores) math.exp((s - mx) / temperature)];
    final sum = ex.fold<double>(0, (a, b) => a + b);
    return [for (final x in ex) x / sum];
  }

  double _score(
    CatEmotion e,
    List<double> c,
    CatContext ctx, {
    required bool hysteresis,
    required bool banned,
  }) {
    var s = 0.0;
    for (var i = 0; i < 5; i++) {
      s += e.weights[i] * c[i];
    }
    final b = ctx.bonus?[e.group];
    if (b != null) s += b;
    final z = ctx.zone;
    if (z == CatZone.head &&
        (e.group == CatGroup.happy || e.group == CatGroup.needy)) {
      s += .5;
    }
    if (z == CatZone.belly &&
        (e.group == CatGroup.annoyed || e.group == CatGroup.wary)) {
      s += .5 + stubbornness;
    }
    if (z == CatZone.tail &&
        (e.group == CatGroup.annoyed || e.group == CatGroup.wary)) {
      s += .7;
    }
    if (z == CatZone.back &&
        (e.group == CatGroup.happy || e.group == CatGroup.idle)) {
      s += .3;
    }
    final only = ctx.only;
    if (only != null && !only.contains(e.name)) s -= 9;
    if (ctx.night &&
        (e.name == 'asleep' || e.name == 'dreaming' || e.name == 'drowsy')) {
      s += 2.5;
    }
    if (banned) s -= 99; // never the same emotion three times running
    if (hysteresis) s -= 1.2;
    return s;
  }

  /// Sample the next emotion for [ctx] and remember it.
  CatEmotion select([CatContext ctx = const CatContext()]) {
    final pr = probabilities(ctx);
    var r = _rng.next();
    var i = 0;
    for (; i < pr.length - 1; i++) {
      r -= pr[i];
      if (r <= 0) break;
    }
    return _remember(emotions[i]);
  }

  CatEmotion _remember(CatEmotion e) {
    _recent.add(e.id);
    if (_recent.length > 6) _recent.removeAt(0);
    return e;
  }

  /// A tap at [nowSeconds] (any monotonic clock). Spam raises annoyance and so
  /// the refusal rate; a refusal is a turned back, a yawn, or pointed grooming.
  CatReaction onTap(CatZone zone, double nowSeconds) {
    tapCount++;
    _taps.removeWhere((t) => nowSeconds - t >= 10);
    _taps.add(nowSeconds);
    final n = _taps.length;
    if (n <= 3) {
      add(affection: .04, energy: .02, curiosity: .02, annoyance: -.01);
    } else {
      add(
        affection: -.03,
        energy: .02,
        curiosity: .02,
        annoyance: .1 * (n - 3),
      );
    }
    if (zone == CatZone.belly) add(annoyance: .06 * (.5 + stubbornness));
    if (zone == CatZone.tail) add(annoyance: .1, trust: -.03);
    final protect = protectNext;
    protectNext = false;
    final refused = !protect && _rng.next() < refusalP;
    if (refused) {
      refusedCount++;
      const options = ['ignoring', 'aloof', 'yawning', 'sulking'];
      final name = options[_rng.nextInt(options.length)];
      return CatReaction(
        _remember(emotions.firstWhere((e) => e.name == name)),
        refused: true,
      );
    }
    return CatReaction(select(CatContext(zone: zone)), refused: false);
  }

  /// An app event: nudges the mood and returns the emotion it provokes.
  CatEmotion onEvent(CatEvent event, {double hours = 0}) {
    switch (event) {
      case CatEvent.recordSaved:
        add(affection: .03, curiosity: .05, energy: .03);
        return select(
          const CatContext(
            only: ['intrigued', 'alert', 'investigating', 'smug', 'proud'],
          ),
        );
      case CatEvent.income:
        add(affection: .12, energy: .1, trust: .04, annoyance: -.05);
        return select(
          const CatContext(
            only: [
              'delighted',
              'playful',
              'purring',
              'grateful',
              'zoomies',
              'cuddly',
              'proud',
            ],
          ),
        );
      case CatEvent.bigExpense:
        add(affection: -.04, trust: -.05, annoyance: .12);
        return select(
          const CatContext(
            only: [
              'offended',
              'sulking',
              'worried',
              'aloof',
              'grumpy',
              'nervous',
              'hiding',
            ],
          ),
        );
      case CatEvent.absence:
        // Longer away, more missed; the first touch back is always welcome.
        final k = (hours / 48).clamp(0.0, 1.0);
        add(affection: -.05 * k, energy: -.1 * k, trust: -.05 * k);
        protectNext = true;
        return select(
          const CatContext(
            only: [
              'lonely',
              'missing-you',
              'neglected',
              'clingy',
              'sad',
              'begging',
            ],
          ),
        );
      case CatEvent.night:
        add(energy: -.3);
        return select(
          const CatContext(
            night: true,
            only: ['asleep', 'dreaming', 'drowsy', 'sleepy', 'yawning'],
          ),
        );
    }
  }

  /// The next thing the cat does on its own when nothing has happened.
  CatEmotion nextIdle({required int hour}) {
    final night = hour >= 23 || hour < 6;
    return select(CatContext(night: night));
  }
}
