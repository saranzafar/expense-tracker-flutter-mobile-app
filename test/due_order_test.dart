import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/due_order.dart';
import 'package:xpense_traker/data/up_next.dart';

void main() {
  // Thursday 10 Dec 2026, mid-afternoon: the time of day must not matter.
  final now = DateTime(2026, 12, 10, 15, 30);
  DueTier tier(DateTime? due, {bool settled = false}) =>
      dueTierOf(due: due, settled: settled, now: now);

  group('dueTierOf boundaries', () {
    test('yesterday is overdue', () {
      expect(tier(DateTime(2026, 12, 9, 23, 59)), DueTier.overdue);
    });

    test('day 0 (today, any hour) is due soon, not overdue', () {
      expect(tier(DateTime(2026, 12, 10)), DueTier.dueSoon);
      expect(tier(DateTime(2026, 12, 10, 1)), DueTier.dueSoon);
      expect(tier(DateTime(2026, 12, 10, 23, 59)), DueTier.dueSoon);
    });

    test('day 14 is the last due-soon day, day 15 is later', () {
      expect(tier(DateTime(2026, 12, 24)), DueTier.dueSoon);
      expect(tier(DateTime(2026, 12, 24, 23, 59)), DueTier.dueSoon);
      expect(tier(DateTime(2026, 12, 25)), DueTier.later);
    });

    test('no due date is undated', () {
      expect(tier(null), DueTier.undated);
    });

    test('settled wins over every date, and over no date', () {
      expect(tier(DateTime(2020), settled: true), DueTier.done);
      expect(tier(DateTime(2026, 12, 10), settled: true), DueTier.done);
      expect(tier(null, settled: true), DueTier.done);
    });

    test('the window is calendar days across a DST change', () {
      // Clocks change in March in many zones; day 14 must still be day 14.
      final spring = DateTime(2026, 3, 20, 12);
      expect(
        dueTierOf(due: DateTime(2026, 4, 3), settled: false, now: spring),
        DueTier.dueSoon,
      );
      expect(
        dueTierOf(due: DateTime(2026, 4, 4), settled: false, now: spring),
        DueTier.later,
      );
    });

    test('Home Up next uses the same window', () {
      expect(kUpNextDueSoonDays, kDueSoonDays);
      expect(kDueSoonDays, 14);
    });
  });

  group('sortByDue', () {
    final items = <({String id, DateTime? due, bool done, DateTime made})>[
      (id: 'undated-old', due: null, done: false, made: DateTime(2026, 1, 1)),
      (
        id: 'later',
        due: DateTime(2027, 2, 1),
        done: false,
        made: DateTime(2026, 5, 1),
      ),
      (
        id: 'done',
        due: DateTime(2026, 12, 1),
        done: true,
        made: DateTime(2026, 6, 1),
      ),
      (
        id: 'soon-b',
        due: DateTime(2026, 12, 20),
        done: false,
        made: DateTime(2026, 5, 1),
      ),
      (
        id: 'soon-a',
        due: DateTime(2026, 12, 11),
        done: false,
        made: DateTime(2026, 5, 1),
      ),
      (
        id: 'overdue-new',
        due: DateTime(2026, 12, 8),
        done: false,
        made: DateTime(2026, 5, 1),
      ),
      (
        id: 'overdue-old',
        due: DateTime(2026, 11, 1),
        done: false,
        made: DateTime(2026, 5, 1),
      ),
      (id: 'undated-new', due: null, done: false, made: DateTime(2026, 9, 1)),
    ];

    test(
      'overdue (longest late first), soon (soonest), later, undated (newest), done',
      () {
        final out = sortByDue(
          items,
          now: now,
          due: (x) => x.due,
          settled: (x) => x.done,
          stamp: (x) => x.made,
        );
        expect(
          [for (final x in out) x.id],
          [
            'overdue-old',
            'overdue-new',
            'soon-a',
            'soon-b',
            'later',
            'undated-new',
            'undated-old',
            'done',
          ],
        );
      },
    );

    test('ties keep their incoming order', () {
      final same = [
        for (var i = 0; i < 20; i++)
          (
            id: 'x$i',
            due: DateTime(2026, 12, 12),
            done: false,
            made: DateTime(2026, 5, 1),
          ),
      ];
      final out = sortByDue(
        same,
        now: now,
        due: (x) => x.due,
        settled: (x) => x.done,
        stamp: (x) => x.made,
      );
      expect([for (final x in out) x.id], [for (final x in same) x.id]);
    });
  });
}
