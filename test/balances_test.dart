import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/balances.dart';
import 'package:xpense_traker/core/split.dart';

int _sum(Iterable<int> v) => v.fold(0, (a, b) => a + b);

/// Applies [transfers] as settlements and returns the resulting net.
Map<String, int> _applied(Map<String, int> net, List<Transfer> transfers) {
  final out = Map.of(net);
  for (final t in transfers) {
    out[t.from] = out[t.from]! + t.amountMinor; // debtor pays: debt shrinks
    out[t.to] = out[t.to]! - t.amountMinor;
  }
  return out;
}

void main() {
  group('value classes', () {
    test('equality and hashCode ignore map order', () {
      const a = GroupExpenseLite(paidBy: 'a', shares: {'a': 1, 'b': 2});
      const b = GroupExpenseLite(paidBy: 'a', shares: {'b': 2, 'a': 1});
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(const GroupExpenseLite(paidBy: 'b', shares: {'a': 1, 'b': 2})),
      );
      expect(
        const Transfer(from: 'a', to: 'b', amountMinor: 3),
        const Transfer(from: 'a', to: 'b', amountMinor: 3),
      );
      expect(
        const SettlementLite(from: 'a', to: 'b', amountMinor: 3).hashCode,
        const SettlementLite(from: 'a', to: 'b', amountMinor: 3).hashCode,
      );
    });
  });

  group('netBalances', () {
    test('payer is owed, sharers owe', () {
      final net = netBalances(
        expenses: const [
          GroupExpenseLite(paidBy: 'a', shares: {'a': 200, 'b': 200, 'c': 200}),
        ],
        settlements: const [],
      );
      expect(net, {'a': 400, 'b': -200, 'c': -200});
    });

    test('settlement moves the payer toward zero', () {
      final net = netBalances(
        expenses: const [
          GroupExpenseLite(paidBy: 'a', shares: {'a': 200, 'b': 200}),
        ],
        settlements: const [
          SettlementLite(from: 'b', to: 'a', amountMinor: 200),
        ],
      );
      expect(net, {'a': 0, 'b': 0});
    });
  });

  group('pairwiseDebts', () {
    test('nets opposite debts per pair and skips self-shares', () {
      final d = pairwiseDebts(
        expenses: const [
          GroupExpenseLite(paidBy: 'a', shares: {'a': 100, 'b': 300}),
          GroupExpenseLite(paidBy: 'b', shares: {'a': 100, 'b': 100}),
        ],
        settlements: const [],
      );
      expect(d, [const Transfer(from: 'b', to: 'a', amountMinor: 200)]);
    });

    test('settlements are netted in, and can flip direction', () {
      final exp = const [
        GroupExpenseLite(paidBy: 'a', shares: {'b': 100}),
      ];
      expect(
        pairwiseDebts(
          expenses: exp,
          settlements: const [
            SettlementLite(from: 'b', to: 'a', amountMinor: 40),
          ],
        ),
        [const Transfer(from: 'b', to: 'a', amountMinor: 60)],
      );
      expect(
        pairwiseDebts(
          expenses: exp,
          settlements: const [
            SettlementLite(from: 'b', to: 'a', amountMinor: 100),
          ],
        ),
        isEmpty,
      );
      expect(
        pairwiseDebts(
          expenses: exp,
          settlements: const [
            SettlementLite(from: 'b', to: 'a', amountMinor: 130),
          ],
        ),
        [const Transfer(from: 'a', to: 'b', amountMinor: 30)],
      );
    });
  });

  group('simplifyDebts', () {
    test('circular 3-person debt collapses to nothing', () {
      final exp = const [
        GroupExpenseLite(paidBy: 'a', shares: {'b': 100}),
        GroupExpenseLite(paidBy: 'b', shares: {'c': 100}),
        GroupExpenseLite(paidBy: 'c', shares: {'a': 100}),
      ];
      final net = netBalances(expenses: exp, settlements: const []);
      expect(net, {'a': 0, 'b': 0, 'c': 0});
      expect(simplifyDebts(net), isEmpty);
      expect(pairwiseDebts(expenses: exp, settlements: const []), hasLength(3));
    });

    test('tie-break by member id', () {
      expect(simplifyDebts({'a': 100, 'b': 100, 'c': -100, 'd': -100}), [
        const Transfer(from: 'c', to: 'a', amountMinor: 100),
        const Transfer(from: 'd', to: 'b', amountMinor: 100),
      ]);
    });

    test('largest first, remainder re-inserted', () {
      expect(simplifyDebts({'a': 500, 'b': 200, 'c': -300, 'd': -400}), [
        const Transfer(from: 'd', to: 'a', amountMinor: 400),
        const Transfer(from: 'c', to: 'b', amountMinor: 200),
        const Transfer(from: 'c', to: 'a', amountMinor: 100),
      ]);
    });

    test('rejects a non-zero total', () {
      expect(() => simplifyDebts({'a': 1}), throwsArgumentError);
    });
  });

  group('property (seeded, 10k random groups)', () {
    test(
      'net sums to 0; simplify zeroes balances in <= n-1 transfers, order-invariant',
      () {
        final rnd = Random(909);
        for (var i = 0; i < 10000; i++) {
          final n = 2 + rnd.nextInt(7);
          final ids = List.generate(n, (j) => 'm$j');
          final expenses = <GroupExpenseLite>[];
          for (var e = rnd.nextInt(8); e > 0; e--) {
            final total = rnd.nextInt(100000);
            final members = (ids.toList()..shuffle(rnd))
                .take(1 + rnd.nextInt(n))
                .toSet();
            final shares = computeShares(total, EqualSplit(members));
            expenses.add(
              GroupExpenseLite(paidBy: ids[rnd.nextInt(n)], shares: shares),
            );
          }
          final settlements = <SettlementLite>[];
          for (var s = rnd.nextInt(4); s > 0; s--) {
            final from = ids[rnd.nextInt(n)];
            final to = ids[rnd.nextInt(n)];
            if (from == to) continue;
            settlements.add(
              SettlementLite(
                from: from,
                to: to,
                amountMinor: rnd.nextInt(50000),
              ),
            );
          }

          final net = netBalances(expenses: expenses, settlements: settlements);
          expect(_sum(net.values), 0);

          final plan = simplifyDebts(net);
          expect(plan.length, lessThanOrEqualTo(max(0, n - 1)));
          expect(
            plan.every((t) => t.amountMinor > 0 && t.from != t.to),
            isTrue,
          );
          expect(_applied(net, plan).values.every((v) => v == 0), isTrue);

          // Shuffled input order gives the same plan and the same net.
          final se = expenses.toList()..shuffle(rnd);
          final ss = settlements.toList()..shuffle(rnd);
          final net2 = netBalances(expenses: se, settlements: ss);
          expect(net2, net);
          final shuffledNet = {
            for (final k in (net.keys.toList()..shuffle(rnd))) k: net[k]!,
          };
          expect(simplifyDebts(shuffledNet), plan);

          // Pairwise view is order-invariant and consistent with net.
          final pw = pairwiseDebts(
            expenses: expenses,
            settlements: settlements,
          );
          expect(pairwiseDebts(expenses: se, settlements: ss), pw);
          final fromPw = {for (final id in net.keys) id: 0};
          for (final t in pw) {
            fromPw[t.from] = fromPw[t.from]! - t.amountMinor;
            fromPw[t.to] = fromPw[t.to]! + t.amountMinor;
          }
          for (final id in net.keys) {
            expect(fromPw[id], net[id]);
          }
        }
      },
    );
  });
}
