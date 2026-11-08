import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/split.dart';

SplitError _err(int total, SplitRule rule) {
  try {
    computeShares(total, rule);
  } on SplitError catch (e) {
    return e;
  }
  fail('expected SplitError');
}

int _sum(Map<String, int> m) => m.values.fold(0, (a, b) => a + b);

void main() {
  group('equal', () {
    test('1000 / 3', () {
      expect(computeShares(1000, const EqualSplit({'a', 'b', 'c'})), {
        'a': 334,
        'b': 333,
        'c': 333,
      });
    });

    test('100000 / 3 gives the first by id the extra unit', () {
      expect(computeShares(100000, const EqualSplit({'c', 'a', 'b'})), {
        'a': 33334,
        'b': 33333,
        'c': 33333,
      });
    });

    test('1 / 3 drops the zero shares', () {
      expect(computeShares(1, const EqualSplit({'a', 'b', 'c'})), {'a': 1});
    });

    test('single member owes everything', () {
      expect(computeShares(777, const EqualSplit({'x'})), {'x': 777});
    });

    test('zero total gives an empty map', () {
      expect(computeShares(0, const EqualSplit({'a', 'b'})), isEmpty);
    });

    test('no members is an error', () {
      expect(_err(100, const EqualSplit({})).kind, SplitErrorKind.noMembers);
    });

    test('negative total is an error', () {
      expect(
        _err(-1, const EqualSplit({'a'})).kind,
        SplitErrorKind.negativeTotal,
      );
    });
  });

  group('exact', () {
    test('matching amounts pass, zeros dropped', () {
      expect(
        computeShares(500, const ExactSplit({'a': 200, 'b': 300, 'c': 0})),
        {'a': 200, 'b': 300},
      );
    });

    test('shortfall reports a positive diff', () {
      final e = _err(
        100000,
        const ExactSplit({'a': 20000, 'b': 30000, 'c': 45000}),
      );
      expect(e.kind, SplitErrorKind.exactMismatch);
      expect(e.diffMinor, 5000);
    });

    test('overshoot reports a negative diff', () {
      final e = _err(100, const ExactSplit({'a': 70, 'b': 50}));
      expect(e.diffMinor, -20);
    });

    test('negative amount and empty map are errors', () {
      expect(
        _err(100, const ExactSplit({'a': 150, 'b': -50})).kind,
        SplitErrorKind.negativeValue,
      );
      expect(_err(100, const ExactSplit({})).kind, SplitErrorKind.noMembers);
    });
  });

  group('percent', () {
    test('33.33 / 33.33 / 33.34 on 100.00', () {
      expect(
        computeShares(
          10000,
          const PercentSplit({'a': 3333, 'b': 3333, 'c': 3334}),
        ),
        {'a': 3333, 'b': 3333, 'c': 3334},
      );
    });

    test('leftover goes to the largest remainder, ties by id', () {
      // 100 units at 1/3 each: all remainders equal, so a gets the extra.
      expect(
        computeShares(
          100,
          const PercentSplit({'a': 3333, 'b': 3333, 'c': 3334}),
        ),
        {'a': 33, 'b': 33, 'c': 34},
      );
      expect(computeShares(1, const PercentSplit({'a': 5000, 'b': 5000})), {
        'a': 1,
      });
    });

    test('must total 10000', () {
      expect(
        _err(100, const PercentSplit({'a': 5000, 'b': 4000})).kind,
        SplitErrorKind.percentNotHundred,
      );
    });

    test('zero percent member is dropped', () {
      expect(computeShares(100, const PercentSplit({'a': 10000, 'b': 0})), {
        'a': 100,
      });
    });
  });

  group('shares', () {
    test('1:2 on 100', () {
      expect(computeShares(100, const SharesSplit({'a': 1, 'b': 2})), {
        'a': 33,
        'b': 67,
      });
    });

    test('all zero weights is an error', () {
      expect(
        _err(100, const SharesSplit({'a': 0, 'b': 0})).kind,
        SplitErrorKind.zeroWeights,
      );
    });

    test('negative weight is an error', () {
      expect(
        _err(100, const SharesSplit({'a': 3, 'b': -1})).kind,
        SplitErrorKind.negativeValue,
      );
    });

    test('overflow guard', () {
      expect(
        _err(1 << 52, const SharesSplit({'a': 1000, 'b': 1})).kind,
        SplitErrorKind.overflow,
      );
    });
  });

  group('property (seeded, 10k cases)', () {
    final rnd = Random(20260101);

    Map<String, int> shuffled(Map<String, int> m) {
      final keys = m.keys.toList()..shuffle(rnd);
      return {for (final k in keys) k: m[k]!};
    }

    test(
      'every mode sums exactly, is non-negative, and is order-invariant',
      () {
        for (var i = 0; i < 10000; i++) {
          final n = 1 + rnd.nextInt(8);
          final ids = List.generate(n, (j) => 'm${rnd.nextInt(1000)}_$j');
          final total = rnd.nextInt(5) == 0
              ? rnd.nextInt(10)
              : rnd.nextInt(10000000);

          // Equal
          final eq = computeShares(total, EqualSplit(ids.toSet()));
          final eq2 = computeShares(
            total,
            EqualSplit((ids.toList()..shuffle(rnd)).toSet()),
          );
          expect(_sum(eq), total);
          expect(eq.values.every((v) => v > 0), isTrue);
          expect(eq, eq2);
          expect(eq.keys.toList(), eq2.keys.toList());

          // Shares
          final w = {for (final id in ids) id: rnd.nextInt(6)};
          if (w.values.every((v) => v == 0)) w[ids.first] = 1;
          final sh = computeShares(total, SharesSplit(w));
          final sh2 = computeShares(total, SharesSplit(shuffled(w)));
          expect(_sum(sh), total);
          expect(sh.values.every((v) => v > 0), isTrue);
          expect(sh, sh2);
          expect(sh.keys.toList(), sh2.keys.toList());

          // Percent: random cuts of 10000 bp.
          final cuts = List.generate(n - 1, (_) => rnd.nextInt(10001))..sort();
          final bp = <String, int>{};
          var prev = 0;
          for (var j = 0; j < n; j++) {
            final next = j == n - 1 ? 10000 : cuts[j];
            bp[ids[j]] = next - prev;
            prev = next;
          }
          final pc = computeShares(total, PercentSplit(bp));
          final pc2 = computeShares(total, PercentSplit(shuffled(bp)));
          expect(_sum(pc), total);
          expect(pc.values.every((v) => v > 0), isTrue);
          expect(pc, pc2);
          expect(pc.keys.toList(), pc2.keys.toList());

          // Exact: use the equal output as a valid exact input.
          if (eq.isNotEmpty) {
            final ex = computeShares(total, ExactSplit(eq));
            expect(_sum(ex), total);
            expect(ex, computeShares(total, ExactSplit(shuffled(eq))));
          }
        }
      },
    );

    test('largest-remainder shares stay within one unit of the true quota', () {
      for (var i = 0; i < 2000; i++) {
        final n = 2 + rnd.nextInt(6);
        final w = {for (var j = 0; j < n; j++) 'm$j': 1 + rnd.nextInt(10)};
        final total = rnd.nextInt(1000000);
        final sumW = _sum(w);
        final out = computeShares(total, SharesSplit(w));
        out.forEach((id, v) {
          final floor = total * w[id]! ~/ sumW;
          expect(v, anyOf(floor, floor + 1));
        });
      }
    });
  });
}
