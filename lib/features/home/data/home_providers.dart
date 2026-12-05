/// Home-only derived data. No UI, no schema change.
///
/// API:
/// - [weekCashFlowProvider] — net cash movement of this calendar week's
///   records (Monday onwards): the hero's "▲ x this week" chip.
/// - [homeLoansSummaryProvider] — open-loan counts for the Loans tile: how
///   many are overdue and how many are due within [kUpNextDueSoonDays].
/// - [homeGroupsSummaryProvider] — listed group count and how many distinct
///   people owe me across groups in the app currency (the Groups tile).
/// - [monthIncomeCountProvider] — income records this calendar month.
/// - [weekCashFlow], [loansSummaryOf], [groupsSummaryOf] — the pure folds,
///   for tests.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database.dart';
import '../../../data/people.dart';
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import '../../../data/up_next.dart' show kUpNextDueSoonDays;

/// Monday 00:00 of the week containing [t] (same rule as Insights' week).
DateTime weekStartOf(DateTime t) =>
    DateTime(t.year, t.month, t.day - (t.weekday - 1));

/// What [rows] did to cash in hand: income and money borrowed came in,
/// expenses and money lent went out. Mirrors the sign each record type has
/// in `DashboardStats.availableBalance`. Loan instalments and group
/// settlements are not records, so they are not in it; the chip says
/// "this week" about recorded cash flow, not a balance diff.
int weekCashFlow(Iterable<RecordRow> rows) {
  var n = 0;
  for (final r in rows) {
    switch (r.type) {
      case RecordType.income:
      case RecordType.loanTaken:
        n += r.amountMinor;
      case RecordType.expense:
      case RecordType.loanGiven:
        n -= r.amountMinor;
    }
  }
  return n;
}

final weekCashFlowProvider = StreamProvider<int>((ref) {
  final now = ref.watch(clockProvider)();
  return ref
      .watch(databaseProvider)
      .watchRecords(from: weekStartOf(now))
      .map(weekCashFlow);
});

final monthIncomeCountProvider = StreamProvider<int>((ref) {
  final now = ref.watch(clockProvider)();
  return ref
      .watch(databaseProvider)
      .watchRecords(type: RecordType.income, from: DateTime(now.year, now.month))
      .map((rows) => rows.length);
});

class HomeLoansSummary {
  const HomeLoansSummary({required this.overdue, required this.dueSoon});

  /// Open loans (either direction) whose expected return day has passed.
  final int overdue;

  /// Open loans due today through today + [kUpNextDueSoonDays].
  final int dueSoon;

  int get due => overdue + dueSoon;
}

HomeLoansSummary loansSummaryOf(PeopleLedger ledger, DateTime now) {
  final today = dayOf(now);
  final soonEnd =
      DateTime(today.year, today.month, today.day + kUpNextDueSoonDays + 1);
  var overdue = 0, soon = 0;
  for (final e in ledger.loans) {
    if (!e.isOpen) continue;
    final due = e.loan.expectedReturnAt;
    if (due == null) continue;
    if (dayOf(due).isBefore(today)) {
      overdue++;
    } else if (due.isBefore(soonEnd)) {
      soon++;
    }
  }
  return HomeLoansSummary(overdue: overdue, dueSoon: soon);
}

final homeLoansSummaryProvider = Provider<AsyncValue<HomeLoansSummary>>((ref) {
  final now = ref.watch(clockProvider)();
  return ref
      .watch(peopleLedgerProvider)
      .whenData((l) => loansSummaryOf(l, now));
});

class HomeGroupsSummary {
  const HomeGroupsSummary({required this.groupCount, required this.peopleOweYou});
  final int groupCount;

  /// Distinct people (by [personKey]) who owe me in an app-currency group.
  final int peopleOweYou;
}

HomeGroupsSummary groupsSummaryOf(PeopleLedger ledger, String appCurrencyCode) {
  final owing = <String>{};
  for (final g in ledger.groups) {
    if (!g.inCurrency(appCurrencyCode)) continue;
    for (final m in g.members) {
      if (g.netWithMe(m.id) > 0) owing.add(personKey(m.displayName));
    }
  }
  return HomeGroupsSummary(
      groupCount: ledger.groups.length, peopleOweYou: owing.length);
}

final homeGroupsSummaryProvider =
    Provider<AsyncValue<HomeGroupsSummary>>((ref) {
  final code = ref.watch(currencyProvider.select((c) => c.code));
  return ref
      .watch(peopleLedgerProvider)
      .whenData((l) => groupsSummaryOf(l, code));
});
