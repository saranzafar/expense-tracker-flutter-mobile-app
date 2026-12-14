/// Turns a tab's filtered rows into a [ReportModel]. Pure: rows in, model out.
///
/// The totals are computed by the same functions the screens use
/// (`recordsTotalsOf`, `splitLoans` + `summarizeLoans`, `summarizeProjects`),
/// so a report can never disagree with the strip above the list it came from.
library;

import 'package:intl/intl.dart';

import '../../../core/due_order.dart';
import '../../../core/report_model.dart';
import '../../../data/database.dart';
import '../../../data/filters.dart';
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../groups/ui/group_ledger.dart';
import '../../projects/data/project_providers.dart';

typedef MoneyFmt = String Function(int minor);

/// How many bars a "top" list shows.
const int kReportTopN = 5;

final _dayMonth = DateFormat('d MMM');

ReportTone _toneOf(int v) => v > 0
    ? ReportTone.positive
    : v < 0
    ? ReportTone.negative
    : ReportTone.neutral;

/// The [n] largest entries of [totals] as bars. A bar's share is of the sum of
/// **all** entries, not just the shown ones. Empty when the sum is zero.
List<ReportBar> topBars(
  Map<String, int> totals,
  MoneyFmt fmt, {
  int n = kReportTopN,
}) {
  final sum = totals.values.fold<int>(0, (a, b) => a + b);
  if (sum <= 0) return const [];
  final entries = totals.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.compareTo(b.key);
    });
  return [
    for (final e in entries.take(n))
      ReportBar(e.key, e.value, fmt(e.value), e.value / sum),
  ];
}

String _signed(int minor, MoneyFmt fmt) =>
    minor < 0 ? '- ${fmt(-minor)}' : '+ ${fmt(minor)}';

// ── Activity ─────────────────────────────────────────────────────────────────

String _recordTitle(RecordRow r) {
  final isLoan =
      r.type == RecordType.loanGiven || r.type == RecordType.loanTaken;
  final s = (isLoan ? r.counterparty : r.description)?.trim();
  if (s != null && s.isNotEmpty) return s;
  return switch (r.type) {
    RecordType.income => 'Income',
    RecordType.expense => 'Expense',
    RecordType.loanGiven => 'Loan given',
    RecordType.loanTaken => 'Loan taken',
  };
}

String _typeLabel(RecordType t) => switch (t) {
  RecordType.income => 'Income',
  RecordType.expense => 'Expense',
  RecordType.loanGiven => 'Loan given',
  RecordType.loanTaken => 'Loan taken',
};

/// Cash direction of a record, as the Activity list signs it: money in is
/// positive, money out is negative.
int _cash(RecordRow r) => switch (r.type) {
  RecordType.income || RecordType.loanTaken => r.amountMinor,
  RecordType.expense || RecordType.loanGiven => -r.amountMinor,
};

ReportModel buildActivityReport({
  required List<RecordRow> rows,
  List<RecordRow>? previousRows,
  required String? Function(String? categoryId) categoryName,
  required MoneyFmt fmt,
  required String currencyCode,
  required List<String> filterSummary,
  required String periodLabel,
  required DateTime now,
}) {
  final totals = recordsTotalsOf(rows);

  final byCategory = <String, int>{};
  final byPerson = <String, int>{};
  final personName = <String, String>{};
  for (final r in rows) {
    if (r.type == RecordType.expense) {
      final name = categoryName(r.categoryId) ?? 'Uncategorised';
      byCategory[name] = (byCategory[name] ?? 0) + r.amountMinor;
    }
    if (r.type == RecordType.loanGiven || r.type == RecordType.loanTaken) {
      final key = personKey(r.counterparty ?? '');
      if (key.isNotEmpty) {
        personName.putIfAbsent(key, () => r.counterparty!.trim());
        byPerson[key] = (byPerson[key] ?? 0) + r.amountMinor;
      }
    }
  }

  final prev = previousRows == null ? null : recordsTotalsOf(previousRows);

  return ReportModel(
    title: 'Activity report',
    periodLabel: periodLabel,
    generatedAt: now,
    currencyCode: currencyCode,
    filterSummary: filterSummary,
    stats: [
      ReportStat(
        'Income',
        totals.incomeMinor,
        fmt(totals.incomeMinor),
        tone: totals.incomeMinor > 0 ? ReportTone.positive : ReportTone.neutral,
      ),
      ReportStat('Spent', totals.expenseMinor, fmt(totals.expenseMinor)),
      ReportStat(
        'Net',
        totals.netMinor,
        _signed(totals.netMinor, fmt),
        tone: _toneOf(totals.netMinor),
      ),
      ReportStat('Records', totals.count, '${totals.count}', isCount: true),
    ],
    categoriesTitle: 'Top categories (spent)',
    categories: topBars(byCategory, fmt),
    peopleTitle: 'Top people (loans)',
    people: topBars({
      for (final e in byPerson.entries) personName[e.key]!: e.value,
    }, fmt),
    comparisons: [
      if (prev != null) ...[
        ReportComparison(
          label: 'Spent',
          currentMinor: totals.expenseMinor,
          previousMinor: prev.expenseMinor,
          currentText: fmt(totals.expenseMinor),
          previousText: fmt(prev.expenseMinor),
        ),
        ReportComparison(
          label: 'Income',
          currentMinor: totals.incomeMinor,
          previousMinor: prev.incomeMinor,
          currentText: fmt(totals.incomeMinor),
          previousText: fmt(prev.incomeMinor),
        ),
      ],
    ],
    rowsTitle: 'Records',
    rows: [
      for (final r in rows)
        ReportRow(
          date: r.occurredAt,
          title: _recordTitle(r),
          detail: [_typeLabel(r.type), ?categoryName(r.categoryId)].join(' | '),
          amountMinor: _cash(r),
          amountText: _signed(_cash(r), fmt),
          tone: r.type == RecordType.income
              ? ReportTone.positive
              : ReportTone.neutral,
        ),
    ],
  );
}

// ── Loans ────────────────────────────────────────────────────────────────────

ReportModel buildLoansReport({
  required LoansSplit split,
  required Map<String, int> repaid,
  required String? Function(String? categoryId) categoryName,
  required MoneyFmt fmt,
  required String currencyCode,
  required List<String> filterSummary,
  required String periodLabel,
  required DateTime now,
}) {
  final s = summarizeLoans(split, repaid, now);
  int left(RecordRow r) {
    if (r.returned) return 0;
    final l = r.amountMinor - (repaid[r.id] ?? 0);
    return l > 0 ? l : 0;
  }

  String who(RecordRow r) {
    final cp = r.counterparty?.trim();
    if (cp != null && cp.isNotEmpty) return cp;
    return r.type == RecordType.loanGiven ? 'Loan given' : 'Loan taken';
  }

  final open = [...split.owed, ...split.owe];
  final byCategory = <String, int>{};
  final byPerson = <String, int>{};
  final display = <String, String>{};
  for (final r in open) {
    final c = categoryName(r.categoryId) ?? 'Uncategorised';
    byCategory[c] = (byCategory[c] ?? 0) + left(r);
    final key = personKey(r.counterparty ?? '');
    if (key.isNotEmpty) {
      display.putIfAbsent(key, () => r.counterparty!.trim());
      byPerson[key] = (byPerson[key] ?? 0) + left(r);
    }
  }

  ReportRow row(RecordRow r, {required bool settled}) {
    final lent = r.type == RecordType.loanGiven;
    final due = r.expectedReturnAt;
    final detail = settled
        ? '${lent ? 'You lent' : 'You borrowed'} | settled'
        : [
            lent ? 'You lent' : 'You borrowed',
            if (due != null)
              dueTierOf(due: due, settled: false, now: now) == DueTier.overdue
                  ? 'overdue since ${_dayMonth.format(due)}'
                  : 'due ${_dayMonth.format(due)}',
          ].join(' | ');
    final amount = settled ? r.amountMinor : left(r);
    return ReportRow(
      date: r.occurredAt,
      title: who(r),
      detail: detail,
      amountMinor: settled ? 0 : (lent ? amount : -amount),
      amountText: settled ? fmt(amount) : _signed(lent ? amount : -amount, fmt),
      tone: settled
          ? ReportTone.neutral
          : (lent ? ReportTone.positive : ReportTone.negative),
    );
  }

  return ReportModel(
    title: 'Loans report',
    periodLabel: periodLabel,
    generatedAt: now,
    currencyCode: currencyCode,
    filterSummary: filterSummary,
    stats: [
      ReportStat(
        'Owed to you',
        s.owedOutstandingMinor,
        fmt(s.owedOutstandingMinor),
        tone: s.owedOutstandingMinor > 0
            ? ReportTone.positive
            : ReportTone.neutral,
      ),
      ReportStat(
        'You owe',
        s.oweOutstandingMinor,
        fmt(s.oweOutstandingMinor),
        tone: s.oweOutstandingMinor > 0
            ? ReportTone.negative
            : ReportTone.neutral,
      ),
      ReportStat('Overdue', s.overdueCount, '${s.overdueCount}', isCount: true),
      ReportStat('Loans', s.count, '${s.count}', isCount: true),
    ],
    categoriesTitle: 'Outstanding by category',
    categories: topBars(byCategory, fmt),
    peopleTitle: 'Top people (outstanding)',
    people: topBars({
      for (final e in byPerson.entries) display[e.key]!: e.value,
    }, fmt),
    rowsTitle: 'Loans',
    rows: [
      for (final r in split.owed) row(r, settled: false),
      for (final r in split.owe) row(r, settled: false),
      for (final r in split.settled) row(r, settled: true),
    ],
  );
}

// ── Projects ─────────────────────────────────────────────────────────────────

ReportModel buildProjectsReport({
  required List<ProjectRow> projects,
  required Map<String, int> received,
  required String? Function(String? categoryId) categoryName,
  required MoneyFmt fmt,
  required String currencyCode,
  required List<String> filterSummary,
  required String periodLabel,
  required DateTime now,
}) {
  final s = summarizeProjects(projects, received);
  final byCategory = <String, int>{};
  for (final p in projects) {
    final c = categoryName(p.categoryId) ?? 'Uncategorised';
    byCategory[c] = (byCategory[c] ?? 0) + p.totalAmountMinor;
  }
  final ordered = orderOngoingProjects([
    for (final p in projects)
      if (p.completedAt == null) p,
  ], now);
  final delivered = [
    for (final p in projects)
      if (p.completedAt != null) p,
  ];

  ReportRow row(ProjectRow p) {
    final got = received[p.id] ?? 0;
    final left = p.totalAmountMinor - got;
    final state = projectState(
      completedAt: p.completedAt,
      endDate: p.endDate,
      now: now,
    );
    final end = p.endDate;
    return ReportRow(
      date: p.startDate,
      title: p.name,
      detail: [
        '${fmt(got)} of ${fmt(p.totalAmountMinor)}',
        switch (state) {
          ProjectState.delivered => 'delivered',
          ProjectState.overdue => 'overdue',
          ProjectState.ongoing =>
            end == null ? 'ongoing' : 'due ${_dayMonth.format(end)}',
        },
      ].join(' | '),
      amountMinor: left > 0 ? left : 0,
      amountText: fmt(left > 0 ? left : 0),
      tone: left > 0 ? ReportTone.positive : ReportTone.neutral,
    );
  }

  return ReportModel(
    title: 'Projects report',
    periodLabel: periodLabel,
    generatedAt: now,
    currencyCode: currencyCode,
    filterSummary: filterSummary,
    stats: [
      ReportStat('Billed', s.billedMinor, fmt(s.billedMinor)),
      ReportStat('Received', s.receivedMinor, fmt(s.receivedMinor)),
      ReportStat(
        'To receive',
        s.outstandingMinor,
        fmt(s.outstandingMinor),
        tone: s.outstandingMinor > 0 ? ReportTone.positive : ReportTone.neutral,
      ),
      ReportStat('Projects', s.count, '${s.count}', isCount: true),
    ],
    categoriesTitle: 'Billed by category',
    categories: topBars(byCategory, fmt),
    rowsTitle: 'Projects (amount still to receive)',
    rows: [for (final p in ordered) row(p), for (final p in delivered) row(p)],
  );
}

// ── Groups list ──────────────────────────────────────────────────────────────

ReportModel buildGroupsReport({
  required List<GroupRow> groups,
  required Map<String, int> positions,
  required String appCurrencyCode,
  required String Function(int minor, String currencyCode) fmtIn,
  required List<String> filterSummary,
  required DateTime now,
}) {
  final code = appCurrencyCode.toUpperCase();
  var owed = 0, owe = 0;
  final byGroup = <String, int>{};
  for (final g in groups) {
    final n = positions[g.id] ?? 0;
    if (g.currency.toUpperCase() != code) continue;
    if (n > 0) owed += n;
    if (n < 0) owe -= n;
    if (n != 0) byGroup[g.name] = n.abs();
  }
  String f(int v) => fmtIn(v, appCurrencyCode);
  final net = owed - owe;
  return ReportModel(
    title: 'Groups report',
    periodLabel: '',
    generatedAt: now,
    currencyCode: appCurrencyCode,
    filterSummary: filterSummary,
    stats: [
      ReportStat(
        'Owed to you',
        owed,
        f(owed),
        tone: owed > 0 ? ReportTone.positive : ReportTone.neutral,
      ),
      ReportStat(
        'You owe',
        owe,
        f(owe),
        tone: owe > 0 ? ReportTone.negative : ReportTone.neutral,
      ),
      ReportStat('Net', net, _signed(net, f), tone: _toneOf(net)),
      ReportStat('Groups', groups.length, '${groups.length}', isCount: true),
    ],
    categoriesTitle: 'Biggest balances by group',
    categories: topBars(byGroup, f),
    rowsTitle: 'Groups (your net, in the group currency)',
    rows: [
      for (final g in groups)
        ReportRow(
          date: null,
          title: g.name,
          detail: g.currency,
          amountMinor: positions[g.id] ?? 0,
          amountText: (positions[g.id] ?? 0) == 0
              ? 'Settled'
              : _signed(positions[g.id]!, (m) => fmtIn(m, g.currency)),
          tone: _toneOf(positions[g.id] ?? 0),
        ),
    ],
  );
}

// ── One group's feed ─────────────────────────────────────────────────────────

/// A group's expenses and settlements after its feed filter. [memberName] maps
/// a member id to a display name.
ReportModel buildGroupFeedReport({
  required String groupName,
  required GroupLedger ledger,
  required String Function(String memberId) memberName,
  required MoneyFmt fmt,
  required String currencyCode,
  required List<String> filterSummary,
  required DateTime now,
}) {
  final spent = ledger.expenses.fold<int>(0, (a, e) => a + e.amountMinor);
  final settled = ledger.settlements.fold<int>(0, (a, s) => a + s.amountMinor);
  final byCategory = <String, int>{};
  final byPayer = <String, int>{};
  for (final e in ledger.expenses) {
    final c = e.categoryName?.trim();
    final name = (c == null || c.isEmpty) ? 'Uncategorised' : c;
    byCategory[name] = (byCategory[name] ?? 0) + e.amountMinor;
    final payer = memberName(e.paidByMemberId);
    byPayer[payer] = (byPayer[payer] ?? 0) + e.amountMinor;
  }
  final items = <({DateTime at, ReportRow row})>[
    for (final e in ledger.expenses)
      (
        at: e.occurredAt,
        row: ReportRow(
          date: e.occurredAt,
          title: (e.description?.trim().isNotEmpty ?? false)
              ? e.description!.trim()
              : 'Expense',
          detail: 'Paid by ${memberName(e.paidByMemberId)}',
          amountMinor: e.amountMinor,
          amountText: fmt(e.amountMinor),
        ),
      ),
    for (final s in ledger.settlements)
      (
        at: s.occurredAt,
        row: ReportRow(
          date: s.occurredAt,
          title: 'Settlement',
          detail:
              '${memberName(s.fromMemberId)} paid ${memberName(s.toMemberId)}',
          amountMinor: s.amountMinor,
          amountText: fmt(s.amountMinor),
        ),
      ),
  ]..sort((a, b) => b.at.compareTo(a.at));
  return ReportModel(
    title: '$groupName report',
    periodLabel: '',
    generatedAt: now,
    currencyCode: currencyCode,
    filterSummary: filterSummary,
    stats: [
      ReportStat('Spent', spent, fmt(spent)),
      ReportStat('Settled up', settled, fmt(settled)),
      ReportStat(
        'Expenses',
        ledger.expenses.length,
        '${ledger.expenses.length}',
        isCount: true,
      ),
      ReportStat(
        'Settlements',
        ledger.settlements.length,
        '${ledger.settlements.length}',
        isCount: true,
      ),
    ],
    categoriesTitle: 'Top categories',
    categories: topBars(byCategory, fmt),
    peopleTitle: 'Who paid most',
    people: topBars(byPayer, fmt),
    rowsTitle: 'Expenses and settlements',
    rows: [for (final i in items) i.row],
  );
}
