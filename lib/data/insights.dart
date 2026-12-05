/// Spending insights for the Insights page and the Home "December so far"
/// donut. No UI.
///
/// API:
/// - [InsightsQuery] — family key: [InsightsPeriod] + an anchor date, which the
///   constructor snaps to the period start, so any day in the same week /
///   month / year is the same key.
/// - [insightsProvider] — `StreamProvider.autoDispose.family<Insights,
///   InsightsQuery>`. autoDispose because the anchor is open-ended (the user
///   can page back through periods).
/// - [monthSoFarProvider] — `StreamProvider<MonthSoFar>`: this month's spend,
///   top 3 categories and "other".
/// - [computeInsights] — the pure fold, for tests.
///
/// What counts: **expense records only** (`RecordType.expense`). Income,
/// loans, loan instalments and settlements never count. Group-expense mirrors
/// **do** count: a mirror is my share of the bill, which is money I spent; the
/// part I fronted for others is a receivable, not spending, and is not in the
/// ledger. [Insights.groupMirrorMinor] reports how much of the total came from
/// mirrors.
///
/// Periods are calendar periods in local time: week = Monday to Sunday,
/// month, year. Buckets are per day for week and month, per month for year
/// (365 daily bars do not fit a phone); [Insights.biggestDay] is always a day.
library;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';

import 'database.dart';
import 'providers.dart';
import 'screen_common.dart';

enum InsightsPeriod { week, month, year }

extension InsightsPeriodX on InsightsPeriod {
  /// Start of the period containing [t].
  DateTime startOf(DateTime t) => switch (this) {
        InsightsPeriod.week => DateTime(t.year, t.month, t.day - (t.weekday - 1)),
        InsightsPeriod.month => DateTime(t.year, t.month, 1),
        InsightsPeriod.year => DateTime(t.year, 1, 1),
      };

  /// [n] periods after [start] (negative = before). Calendar arithmetic, so
  /// DST shifts never move a boundary off midnight.
  DateTime shift(DateTime start, int n) => switch (this) {
        InsightsPeriod.week => DateTime(start.year, start.month, start.day + 7 * n),
        InsightsPeriod.month => DateTime(start.year, start.month + n, 1),
        InsightsPeriod.year => DateTime(start.year + n, 1, 1),
      };
}

class InsightsQuery {
  InsightsQuery(this.period, DateTime anchor) : start = period.startOf(anchor);

  final InsightsPeriod period;

  /// First instant of the period (local midnight).
  final DateTime start;

  /// Exclusive end.
  DateTime get end => period.shift(start, 1);
  DateTime get previousStart => period.shift(start, -1);

  InsightsQuery get previous => InsightsQuery(period, previousStart);
  InsightsQuery get next => InsightsQuery(period, end);

  @override
  bool operator ==(Object other) =>
      other is InsightsQuery && other.period == period && other.start == start;

  @override
  int get hashCode => Object.hash(period, start);
}

class InsightsBucket {
  const InsightsBucket(this.start, this.totalMinor);

  /// Day (week/month) or first of the month (year).
  final DateTime start;
  final int totalMinor;
}

class CategorySpend {
  const CategorySpend({required this.categoryId, required this.name, required this.totalMinor});

  /// Null = uncategorised (or the category was deleted, which nulls the id).
  final String? categoryId;

  /// Null when [categoryId] is null.
  final String? name;
  final int totalMinor;
}

class Insights {
  const Insights({
    required this.query,
    required this.totalMinor,
    required this.previousTotalMinor,
    required this.previousToDateMinor,
    required this.daysInPeriod,
    required this.daysElapsed,
    required this.buckets,
    required this.categories,
    required this.groupMirrorMinor,
    required this.biggestDay,
  });

  final InsightsQuery query;
  final int totalMinor;

  /// The whole previous period.
  final int previousTotalMinor;

  /// The previous period cut at the same number of elapsed days — the fair
  /// comparison while the current period is still running. Equals
  /// [previousTotalMinor] once the current period is over.
  final int previousToDateMinor;
  final int daysInPeriod;

  /// Days of the period up to and including today; [daysInPeriod] for a past
  /// period, 0 for a future one.
  final int daysElapsed;

  /// One per day (week, month) or month (year), in order, zero-filled.
  final List<InsightsBucket> buckets;

  /// Ranked by total, largest first; ties by name, uncategorised last.
  final List<CategorySpend> categories;

  /// Part of [totalMinor] that came from group-expense mirrors (my share).
  final int groupMirrorMinor;

  /// The day with the most spending (earliest on a tie), or null when nothing
  /// was spent.
  final InsightsBucket? biggestDay;

  /// Integer minor units per elapsed day (floor); 0 before the period starts.
  int get avgPerDayMinor => daysElapsed == 0 ? 0 : totalMinor ~/ daysElapsed;

  /// 0..1. Not money, so a double is fine.
  double get groupShare => totalMinor == 0 ? 0 : groupMirrorMinor / totalMinor;

  /// Change vs [previousToDateMinor] as a fraction (0.12 = +12%); null when
  /// the previous period had no spending (no meaningful percentage).
  double? get changeVsPrevious => previousToDateMinor == 0
      ? null
      : (totalMinor - previousToDateMinor) / previousToDateMinor;
}

int _daysBetween(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day)
    .difference(DateTime.utc(a.year, a.month, a.day))
    .inDays;

/// [rows] should be expense records from [InsightsQuery.previousStart] to
/// [InsightsQuery.end]; anything else is ignored.
Insights computeInsights({
  required InsightsQuery query,
  required List<RecordRow> rows,
  required Map<String, CategoryRow> categories,
  required DateTime now,
}) {
  final start = query.start, end = query.end, prevStart = query.previousStart;
  final days = _daysBetween(start, end);
  final today = dayOf(now);
  final elapsed = today.isBefore(start)
      ? 0
      : (!today.isBefore(end) ? days : _daysBetween(start, today) + 1);
  final prevDays = _daysBetween(prevStart, start);
  final prevCut = DateTime(prevStart.year, prevStart.month,
      prevStart.day + (elapsed < prevDays ? elapsed : prevDays));

  final byDay = <DateTime, int>{};
  final byCat = <String?, int>{};
  var total = 0, prev = 0, prevToDate = 0, mirror = 0;
  for (final r in rows) {
    if (r.type != RecordType.expense) continue;
    final t = r.occurredAt;
    if (!t.isBefore(prevStart) && t.isBefore(start)) {
      prev += r.amountMinor;
      if (t.isBefore(prevCut)) prevToDate += r.amountMinor;
      continue;
    }
    if (t.isBefore(start) || !t.isBefore(end)) continue;
    total += r.amountMinor;
    if (r.groupExpenseId != null) mirror += r.amountMinor;
    final d = dayOf(t);
    byDay[d] = (byDay[d] ?? 0) + r.amountMinor;
    final cid = categories.containsKey(r.categoryId) ? r.categoryId : null;
    byCat[cid] = (byCat[cid] ?? 0) + r.amountMinor;
  }

  final buckets = <InsightsBucket>[];
  if (query.period == InsightsPeriod.year) {
    final byMonth = <int, int>{};
    byDay.forEach((d, v) => byMonth[d.month] = (byMonth[d.month] ?? 0) + v);
    for (var m = 1; m <= 12; m++) {
      buckets.add(InsightsBucket(DateTime(start.year, m, 1), byMonth[m] ?? 0));
    }
  } else {
    for (var i = 0; i < days; i++) {
      final d = DateTime(start.year, start.month, start.day + i);
      buckets.add(InsightsBucket(d, byDay[d] ?? 0));
    }
  }

  InsightsBucket? biggest;
  final dayKeys = byDay.keys.toList()..sort();
  for (final d in dayKeys) {
    final v = byDay[d]!;
    if (v > 0 && (biggest == null || v > biggest.totalMinor)) {
      biggest = InsightsBucket(d, v);
    }
  }

  final cats = [
    for (final e in byCat.entries)
      CategorySpend(
        categoryId: e.key,
        name: e.key == null ? null : categories[e.key]!.name,
        totalMinor: e.value,
      ),
  ]..sort((a, b) {
      final c = b.totalMinor.compareTo(a.totalMinor);
      if (c != 0) return c;
      if (a.name == null) return b.name == null ? 0 : 1;
      if (b.name == null) return -1;
      return a.name!.compareTo(b.name!);
    });

  return Insights(
    query: query,
    totalMinor: total,
    previousTotalMinor: prev,
    previousToDateMinor: elapsed >= prevDays ? prev : prevToDate,
    daysInPeriod: days,
    daysElapsed: elapsed,
    buckets: buckets,
    categories: cats,
    groupMirrorMinor: mirror,
    biggestDay: biggest,
  );
}

extension InsightsQueries on AppDatabase {
  /// Expense records with `from <= occurredAt < to`, plus the category table.
  Stream<(List<RecordRow>, List<CategoryRow>)> watchExpensesWithCategories(
      DateTime from, DateTime to) {
    final rows = (select(records)
          ..where((r) =>
              r.type.equalsValue(RecordType.expense) &
              r.occurredAt.isBiggerOrEqualValue(from) &
              r.occurredAt.isSmallerThanValue(to)))
        .watch();
    return Rx.combineLatest2(rows, watchCategories(), (a, b) => (a, b));
  }
}

Map<String, CategoryRow> _catMap(List<CategoryRow> cs) => {for (final c in cs) c.id: c};

final insightsProvider =
    StreamProvider.autoDispose.family<Insights, InsightsQuery>((ref, q) {
  final now = ref.watch(clockProvider);
  return ref
      .watch(databaseProvider)
      .watchExpensesWithCategories(q.previousStart, q.end)
      .map((d) => computeInsights(
          query: q, rows: d.$1, categories: _catMap(d.$2), now: now()));
});

/// Home donut: this month's spend, the top three categories and the rest.
class MonthSoFar {
  const MonthSoFar({
    required this.monthStart,
    required this.totalMinor,
    required this.top,
    required this.otherMinor,
  });

  final DateTime monthStart;
  final int totalMinor;

  /// Up to three, largest first. May include the uncategorised bucket
  /// (`categoryId == null`).
  final List<CategorySpend> top;

  /// Everything outside [top]; `Σ top + otherMinor == totalMinor`.
  final int otherMinor;
}

MonthSoFar monthSoFarFrom(Insights i) {
  final top = i.categories.take(3).toList();
  final topSum = top.fold(0, (a, c) => a + c.totalMinor);
  return MonthSoFar(
    monthStart: i.query.start,
    totalMinor: i.totalMinor,
    top: top,
    otherMinor: i.totalMinor - topSum,
  );
}

/// The month is read from [clockProvider] when the provider builds; it does
/// not roll over at midnight on the 1st until something rebuilds it.
final monthSoFarProvider = StreamProvider<MonthSoFar>((ref) {
  final now = ref.watch(clockProvider);
  final q = InsightsQuery(InsightsPeriod.month, now());
  return ref
      .watch(databaseProvider)
      .watchExpensesWithCategories(q.start, q.end)
      .map((d) => monthSoFarFrom(computeInsights(
          query: q, rows: d.$1, categories: _catMap(d.$2), now: now())));
});
