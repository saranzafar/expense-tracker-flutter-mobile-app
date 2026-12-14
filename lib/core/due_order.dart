/// Due-date urgency, shared by Home "Up next", the Loans board, the Projects
/// board and Activity's opt-in "Due date" sort. Pure: no providers, no clock.
///
/// Tiers, most urgent first:
/// 0. [DueTier.overdue]  the due day is before today
/// 1. [DueTier.dueSoon]  today through today + [kDueSoonDays] (day 0 and day
///    14 are both in; day 15 is not)
/// 2. [DueTier.later]    dated, further out than that
/// 3. [DueTier.undated]  no due date
/// 4. [DueTier.done]     settled / delivered: never urgent, always last
library;

/// The "due soon" window, in days after today. Home's Up next reads the same
/// number (`kUpNextDueSoonDays`), so the three screens cannot disagree.
const int kDueSoonDays = 14;

enum DueTier { overdue, dueSoon, later, undated, done }

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// Which tier an item falls in. [settled] wins over any date.
DueTier dueTierOf({
  required DateTime? due,
  required bool settled,
  required DateTime now,
}) {
  if (settled) return DueTier.done;
  if (due == null) return DueTier.undated;
  final today = _day(now);
  final dueDay = _day(due);
  if (dueDay.isBefore(today)) return DueTier.overdue;
  // Calendar-day arithmetic via the constructor, not Duration: a Duration of
  // 14 * 24h lands an hour off across a DST change.
  final lastSoon = DateTime(today.year, today.month, today.day + kDueSoonDays);
  if (!dueDay.isAfter(lastSoon)) return DueTier.dueSoon;
  return DueTier.later;
}

/// Orders two items by tier, then by due date (soonest first; oldest first
/// inside overdue, so the longest-late is on top), then by the newest stamp
/// (creation or start time), so undated rows read newest first.
int compareByDue({
  required DueTier aTier,
  required DateTime? aDue,
  required DateTime aStamp,
  required DueTier bTier,
  required DateTime? bDue,
  required DateTime bStamp,
}) {
  final t = aTier.index.compareTo(bTier.index);
  if (t != 0) return t;
  if (aTier != DueTier.undated && aTier != DueTier.done) {
    if (aDue != null && bDue != null) {
      final d = aDue.compareTo(bDue);
      if (d != 0) return d;
    }
  }
  return bStamp.compareTo(aStamp);
}

/// Sorts [items] by urgency without disturbing ties: Dart's `List.sort` is
/// not stable, so equal items keep their incoming (query) order explicitly.
List<T> sortByDue<T>(
  Iterable<T> items, {
  required DateTime now,
  required DateTime? Function(T) due,
  required bool Function(T) settled,
  required DateTime Function(T) stamp,
}) {
  final decorated = [
    for (final (i, x) in items.indexed)
      (i, x, dueTierOf(due: due(x), settled: settled(x), now: now)),
  ];
  decorated.sort((a, b) {
    final c = compareByDue(
      aTier: a.$3,
      aDue: due(a.$2),
      aStamp: stamp(a.$2),
      bTier: b.$3,
      bDue: due(b.$2),
      bStamp: stamp(b.$2),
    );
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final d in decorated) d.$2];
}
