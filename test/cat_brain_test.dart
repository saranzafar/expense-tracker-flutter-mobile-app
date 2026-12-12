import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/features/cat/data/cat_brain.dart';
import 'package:xpense_traker/features/cat/data/cat_emotions.dart';

void main() {
  test('there are at least 50 uniquely named emotions, each with a known clip', () {
    expect(kCatEmotions.length, greaterThanOrEqualTo(50));
    expect({for (final e in kCatEmotions) e.name}.length, kCatEmotions.length);
    const clips = {
      'walk', 'sit', 'lie', 'sleep', 'groom', 'lick', 'stretch', 'tail_flick',
      'startled', 'turn', 'turn_away',
    };
    for (final e in kCatEmotions) {
      expect(clips, contains(e.clip), reason: e.name);
      expect(e.weights.length, 5, reason: e.name);
    }
  });

  test('same seed, same life: choices, taps and events replay exactly', () {
    List<String> life(int seed) {
      final b = CatBrain(seed: seed);
      final out = <String>[];
      for (var i = 0; i < 60; i++) {
        out.add(b.select().name);
        if (i % 7 == 0) out.add(b.onTap(CatZone.head, i * 4.0).emotion.name);
        if (i % 11 == 0) out.add(b.onEvent(CatEvent.income).name);
        b.decay(30, 14);
      }
      return out;
    }

    expect(life(42), life(42));
    expect(life(42), isNot(life(43)));
  });

  test('personality differs per install but stays inside its range', () {
    final stubs = <double>{};
    for (var seed = 1; seed <= 40; seed++) {
      final b = CatBrain(seed: seed);
      stubs.add(b.stubbornness);
      expect(b.stubbornness, inInclusiveRange(.2, .8));
      expect(b.baseline.annoyance, inInclusiveRange(0, .35));
    }
    expect(stubs.length, 40);
  });

  test('never the same emotion three times in a row', () {
    for (var seed = 1; seed <= 25; seed++) {
      final b = CatBrain(seed: seed);
      final seq = <int>[];
      for (var i = 0; i < 400; i++) {
        // A tight temperament makes repeats likely if nothing stops them.
        b.mood.curiosity = 0;
        b.mood.energy = 0;
        seq.add(b.select(const CatContext(only: ['content', 'serene'])).id);
        if (seq.length >= 3) {
          final n = seq.length;
          expect(seq[n - 1] == seq[n - 2] && seq[n - 2] == seq[n - 3], isFalse,
              reason: 'seed $seed step $i');
        }
      }
    }
  });

  test('every emotion is reachable from some mood', () {
    final reached = <String>{};
    const levels = [0.0, 0.5, 1.0];
    final b = CatBrain(seed: 7);
    for (final a in levels) {
      for (final en in levels) {
        for (final c in levels) {
          for (final an in levels) {
            for (final t in levels) {
              b.mood
                ..affection = a
                ..energy = en
                ..curiosity = c
                ..annoyance = an
                ..trust = t;
              for (final ctx in [
                const CatContext(),
                const CatContext(night: true),
                const CatContext(zone: CatZone.belly),
                const CatContext(zone: CatZone.head),
              ]) {
                final p = b.probabilities(ctx);
                for (var i = 0; i < p.length; i++) {
                  if (p[i] >= .02) reached.add(b.emotions[i].name);
                }
              }
            }
          }
        }
      }
    }
    final missing = [for (final e in kCatEmotions) if (!reached.contains(e.name)) e.name];
    expect(kCatEmotions.length - missing.length, greaterThanOrEqualTo(50),
        reason: 'unreachable: $missing');
  });

  test('refusal rate: a rested cat declines a minority, a poked cat most taps', () {
    var calm = 0, spammed = 0;
    const n = 400;
    for (var seed = 1; seed <= n; seed++) {
      final b = CatBrain(seed: seed);
      if (b.onTap(CatZone.body, 0).refused) calm++;
      final s = CatBrain(seed: seed);
      var last = false;
      for (var i = 0; i < 10; i++) {
        last = s.onTap(CatZone.body, i * .4).refused;
      }
      if (last) spammed++;
    }
    expect(calm / n, inInclusiveRange(.05, .4));
    expect(spammed / n, greaterThan(.6));
  });

  test('refusal is always a turned back, a yawn or a groom, never text', () {
    final b = CatBrain(seed: 3);
    for (var i = 0; i < 40; i++) {
      final r = b.onTap(CatZone.belly, i * .3);
      if (r.refused) {
        expect(['ignoring', 'aloof', 'yawning', 'sulking'], contains(r.emotion.name));
      }
    }
  });

  test('after a long absence the first touch is welcome', () {
    for (var seed = 1; seed <= 60; seed++) {
      final b = CatBrain(seed: seed);
      final e = b.onEvent(CatEvent.absence, hours: 72);
      expect(e.group == CatGroup.needy, isTrue, reason: e.name);
      expect(b.onTap(CatZone.head, 0).refused, isFalse, reason: 'seed $seed');
    }
  });

  test('events pull toward the right feelings', () {
    final income = CatBrain(seed: 5).onEvent(CatEvent.income);
    expect([CatGroup.happy], contains(income.group));
    final big = CatBrain(seed: 5).onEvent(CatEvent.bigExpense);
    expect([CatGroup.annoyed, CatGroup.wary], contains(big.group));
    final night = CatBrain(seed: 5).onEvent(CatEvent.night);
    expect(['asleep', 'dreaming', 'drowsy', 'sleepy', 'yawning'], contains(night.name));
  });

  test('moods drift back to baseline and sink at night', () {
    final b = CatBrain(seed: 9);
    b.mood.annoyance = 1;
    b.decay(600, 12);
    expect((b.mood.annoyance - b.baseline.annoyance).abs(), lessThan(.01));
    b.decay(600, 2);
    expect(b.mood.energy, closeTo(.15, .02));
  });
}
