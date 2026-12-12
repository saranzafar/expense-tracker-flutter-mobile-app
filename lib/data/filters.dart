/// Filter value classes and the pure functions that apply them, for the shared
/// filter drawer (Activity, Loans, Projects, Groups). No UI, no providers: the
/// providers that hold the state are in `filter_providers.dart`.
///
/// Every class here is a family key or feeds one, so each field is in both
/// `==` and `hashCode`, and a collection field is stored sorted and compared
/// element-wise (same rule as `categoryKey` in `providers.dart`): a
/// `List`'s own `==` is identity, so two equal selections built on different
/// rebuilds would otherwise be two keys and leak a provider each.
library;

import 'package:flutter/foundation.dart' show listEquals;

import '../core/date_range.dart';
import '../core/due_order.dart';
import 'database.dart';
import 'providers.dart';
import 'screen_common.dart';

/// Marks "argument not passed" in a `copyWith` so a nullable field can be set
/// back to null.
const Object _keep = Object();

// ── Activity ─────────────────────────────────────────────────────────────────

/// What the Activity filter drawer edits. The page keeps its fields; this is
/// the value that moves in and out of the drawer.
class ActivityFilters {
  ActivityFilters({
    required this.types,
    required this.range,
    Iterable<String> categoryIds = const [],
    this.minAmountMinor,
    this.maxAmountMinor,
    this.sort = RecordSort.newest,
  }) : categoryIds = categoryKey(categoryIds.toSet());

  final RecordsFilter types;
  final DateRangeFilter range;

  /// Sorted, see the library note.
  final List<String> categoryIds;
  final int? minAmountMinor;
  final int? maxAmountMinor;
  final RecordSort sort;

  /// Fields that differ from [base] (the page's defaults), for the badge.
  /// An amount range counts once, however many of its two bounds are set.
  int activeCountVs(ActivityFilters base) =>
      (types != base.types ? 1 : 0) +
      (range != base.range ? 1 : 0) +
      (categoryIds.isNotEmpty ? 1 : 0) +
      (minAmountMinor != null || maxAmountMinor != null ? 1 : 0) +
      (sort != base.sort ? 1 : 0);

  ActivityFilters copyWith({
    RecordsFilter? types,
    DateRangeFilter? range,
    Iterable<String>? categoryIds,
    Object? minAmountMinor = _keep,
    Object? maxAmountMinor = _keep,
    RecordSort? sort,
  }) =>
      ActivityFilters(
        types: types ?? this.types,
        range: range ?? this.range,
        categoryIds: categoryIds ?? this.categoryIds,
        minAmountMinor: identical(minAmountMinor, _keep)
            ? this.minAmountMinor
            : minAmountMinor as int?,
        maxAmountMinor: identical(maxAmountMinor, _keep)
            ? this.maxAmountMinor
            : maxAmountMinor as int?,
        sort: sort ?? this.sort,
      );

  @override
  bool operator ==(Object other) =>
      other is ActivityFilters &&
      other.types == types &&
      other.range == range &&
      listEquals(other.categoryIds, categoryIds) &&
      other.minAmountMinor == minAmountMinor &&
      other.maxAmountMinor == maxAmountMinor &&
      other.sort == sort;

  @override
  int get hashCode => Object.hash(types, range, Object.hashAll(categoryIds),
      minAmountMinor, maxAmountMinor, sort);
}

// ── Loans ────────────────────────────────────────────────────────────────────

/// Loan status filter. [open] hides settled loans, [overdue] is open loans
/// past their due day, [settled] shows only settled ones.
enum LoanStatusFilter { all, open, overdue, settled }

class LoansFilter {
  const LoansFilter({
    this.direction = LoanTypeFilter.all,
    this.status = LoanStatusFilter.all,
    this.person,
    this.range = DateRangeFilter.all,
    this.minAmountMinor,
    this.maxAmountMinor,
  });

  static const none = LoansFilter();

  final LoanTypeFilter direction;
  final LoanStatusFilter status;

  /// A `personKey`, not a display name: "ali  khan" and "Ali Khan" are one
  /// person. Null = everyone.
  final String? person;
  final DateRangeFilter range;

  /// Inclusive bounds on the loan's **principal**, minor units.
  final int? minAmountMinor;
  final int? maxAmountMinor;

  int get activeCount =>
      (direction != LoanTypeFilter.all ? 1 : 0) +
      (status != LoanStatusFilter.all ? 1 : 0) +
      (person != null ? 1 : 0) +
      (!isAllTime(range) ? 1 : 0) +
      (minAmountMinor != null || maxAmountMinor != null ? 1 : 0);

  bool get isActive => activeCount > 0;

  LoansFilter copyWith({
    LoanTypeFilter? direction,
    LoanStatusFilter? status,
    Object? person = _keep,
    DateRangeFilter? range,
    Object? minAmountMinor = _keep,
    Object? maxAmountMinor = _keep,
  }) =>
      LoansFilter(
        direction: direction ?? this.direction,
        status: status ?? this.status,
        person: identical(person, _keep) ? this.person : person as String?,
        range: range ?? this.range,
        minAmountMinor: identical(minAmountMinor, _keep)
            ? this.minAmountMinor
            : minAmountMinor as int?,
        maxAmountMinor: identical(maxAmountMinor, _keep)
            ? this.maxAmountMinor
            : maxAmountMinor as int?,
      );

  /// The SQL-side half of this filter (direction, date, amount). Status and
  /// person are applied in Dart by [splitLoans].
  LoansQuery toQuery({required bool returned, String? query}) => LoansQuery(
        returned: returned,
        type: direction,
        range: range,
        query: query,
        minAmountMinor: minAmountMinor,
        maxAmountMinor: maxAmountMinor,
      );

  @override
  bool operator ==(Object other) =>
      other is LoansFilter &&
      other.direction == direction &&
      other.status == status &&
      other.person == person &&
      other.range == range &&
      other.minAmountMinor == minAmountMinor &&
      other.maxAmountMinor == maxAmountMinor;

  @override
  int get hashCode => Object.hash(
      direction, status, person, range, minAmountMinor, maxAmountMinor);
}

/// A loan's outstanding amount: `principal − repaid`, clamped at zero, zero
/// once settled. Same rule as `loanOutstanding` in the money feature and
/// `watchStats`.
int _outstanding(RecordRow loan, int repaid) {
  if (loan.returned) return 0;
  final left = loan.amountMinor - repaid;
  return left > 0 ? left : 0;
}

bool _loanOverdue(RecordRow r, DateTime now) =>
    dueTierOf(due: r.expectedReturnAt, settled: r.returned, now: now) ==
    DueTier.overdue;

/// The Loans board's three groups after filtering and due ordering.
class LoansSplit {
  const LoansSplit({
    required this.owed,
    required this.owe,
    required this.settled,
  });

  /// Open loans you lent, most urgent first.
  final List<RecordRow> owed;

  /// Open loans you borrowed, most urgent first.
  final List<RecordRow> owe;

  /// Settled (or fully repaid) loans, in query order.
  final List<RecordRow> settled;

  int get total => owed.length + owe.length + settled.length;
  bool get isEmpty => total == 0;
}

/// Filters and orders the board's rows.
///
/// [openRows] / [settledRows] are the two SQL results (`returned` false /
/// true) for the filter's direction, date and amount. A loan with nothing left
/// but no settled mark reads as settled, like the board always did.
LoansSplit splitLoans({
  required List<RecordRow> openRows,
  required List<RecordRow> settledRows,
  required Map<String, int> repaid,
  required LoansFilter filter,
  required DateTime now,
}) {
  bool personOk(RecordRow r) =>
      filter.person == null ||
      personKey(r.counterparty ?? '') == filter.person;

  int left(RecordRow r) => _outstanding(r, repaid[r.id] ?? 0);
  final showOpen = filter.status != LoanStatusFilter.settled;
  final showDone = filter.status == LoanStatusFilter.all ||
      filter.status == LoanStatusFilter.settled;

  bool openOk(RecordRow r) =>
      personOk(r) &&
      left(r) > 0 &&
      (filter.status != LoanStatusFilter.overdue || _loanOverdue(r, now));

  List<RecordRow> urgent(RecordType t) => sortByDue(
        [
          for (final r in openRows)
            if (showOpen && r.type == t && openOk(r)) r,
        ],
        now: now,
        due: (r) => r.expectedReturnAt,
        settled: (_) => false,
        stamp: (r) => r.occurredAt,
      );

  return LoansSplit(
    owed: urgent(RecordType.loanGiven),
    owe: urgent(RecordType.loanTaken),
    settled: showDone
        ? [
            for (final r in settledRows)
              if (personOk(r)) r,
            for (final r in openRows)
              if (personOk(r) && left(r) == 0) r,
          ]
        : const [],
  );
}

/// Totals over a [LoansSplit]: what the board's filtered strip and the Loans
/// report both show.
class LoansSummary {
  const LoansSummary({
    required this.count,
    required this.owedOutstandingMinor,
    required this.oweOutstandingMinor,
    required this.overdueCount,
    required this.settledCount,
  });

  /// Open + settled loans in the filter.
  final int count;
  final int owedOutstandingMinor;
  final int oweOutstandingMinor;
  final int overdueCount;
  final int settledCount;
}

LoansSummary summarizeLoans(
  LoansSplit s,
  Map<String, int> repaid,
  DateTime now,
) {
  int sum(List<RecordRow> rows) => rows.fold(
      0, (a, r) => a + _outstanding(r, repaid[r.id] ?? 0));
  return LoansSummary(
    count: s.total,
    owedOutstandingMinor: sum(s.owed),
    oweOutstandingMinor: sum(s.owe),
    overdueCount:
        [...s.owed, ...s.owe].where((r) => _loanOverdue(r, now)).length,
    settledCount: s.settled.length,
  );
}

// ── Projects ─────────────────────────────────────────────────────────────────

class ProjectsFilter {
  ProjectsFilter({
    this.status = ProjectStatusFilter.all,
    this.unpaidOnly = false,
    Iterable<String> categoryIds = const [],
    this.range = DateRangeFilter.all,
  }) : categoryIds = categoryKey(categoryIds.toSet());

  static final none = ProjectsFilter();

  final ProjectStatusFilter status;

  /// Only projects with money still to receive (`total > received`).
  final bool unpaidOnly;

  /// Sorted, see the library note.
  final List<String> categoryIds;

  /// Matched against the project's start date.
  final DateRangeFilter range;

  int get activeCount =>
      (status != ProjectStatusFilter.all ? 1 : 0) +
      (unpaidOnly ? 1 : 0) +
      (categoryIds.isNotEmpty ? 1 : 0) +
      (!isAllTime(range) ? 1 : 0);

  bool get isActive => activeCount > 0;

  ProjectsFilter copyWith({
    ProjectStatusFilter? status,
    bool? unpaidOnly,
    Iterable<String>? categoryIds,
    DateRangeFilter? range,
  }) =>
      ProjectsFilter(
        status: status ?? this.status,
        unpaidOnly: unpaidOnly ?? this.unpaidOnly,
        categoryIds: categoryIds ?? this.categoryIds,
        range: range ?? this.range,
      );

  @override
  bool operator ==(Object other) =>
      other is ProjectsFilter &&
      other.status == status &&
      other.unpaidOnly == unpaidOnly &&
      listEquals(other.categoryIds, categoryIds) &&
      other.range == range;

  @override
  int get hashCode =>
      Object.hash(status, unpaidOnly, Object.hashAll(categoryIds), range);
}

/// Keeps the projects that pass [filter]. Order is unchanged.
List<ProjectRow> applyProjectsFilter(
  List<ProjectRow> projects,
  Map<String, int> received,
  ProjectsFilter filter,
  DateTime now,
) {
  final r = filter.range.resolveOrNull(now);
  return [
    for (final p in projects)
      if (_projectOk(p, received[p.id] ?? 0, filter, r?.start, r?.end)) p,
  ];
}

bool _projectOk(
  ProjectRow p,
  int received,
  ProjectsFilter f,
  DateTime? from,
  DateTime? to,
) {
  switch (f.status) {
    case ProjectStatusFilter.all:
      break;
    case ProjectStatusFilter.ongoing:
      if (p.completedAt != null) return false;
    case ProjectStatusFilter.completed:
      if (p.completedAt == null) return false;
  }
  if (f.unpaidOnly && p.totalAmountMinor - received <= 0) return false;
  if (f.categoryIds.isNotEmpty && !f.categoryIds.contains(p.categoryId)) {
    return false;
  }
  if (from != null && p.startDate.isBefore(from)) return false;
  if (to != null && p.startDate.isAfter(to)) return false;
  return true;
}

/// Ongoing projects most urgent first: overdue, due within 14 days (soonest
/// first), later, undated. Ties keep their incoming (newest-first) order.
List<ProjectRow> orderOngoingProjects(List<ProjectRow> ongoing, DateTime now) =>
    sortByDue(
      ongoing,
      now: now,
      due: (p) => p.endDate,
      settled: (p) => p.completedAt != null,
      stamp: (p) => p.startDate,
    );

class ProjectsSummary {
  const ProjectsSummary({
    required this.count,
    required this.billedMinor,
    required this.receivedMinor,
    required this.outstandingMinor,
  });

  final int count;

  /// Σ project totals.
  final int billedMinor;
  final int receivedMinor;

  /// Σ `max(total − received, 0)`, like the board's "To receive" tile.
  final int outstandingMinor;
}

ProjectsSummary summarizeProjects(
  List<ProjectRow> projects,
  Map<String, int> received,
) {
  var billed = 0, got = 0, left = 0;
  for (final p in projects) {
    final r = received[p.id] ?? 0;
    billed += p.totalAmountMinor;
    got += r;
    final l = p.totalAmountMinor - r;
    if (l > 0) left += l;
  }
  return ProjectsSummary(
    count: projects.length,
    billedMinor: billed,
    receivedMinor: got,
    outstandingMinor: left,
  );
}

// ── Groups ───────────────────────────────────────────────────────────────────

enum GroupStatusFilter { all, owesMe, iOwe, settled }

class GroupsFilter {
  const GroupsFilter({this.query, this.status = GroupStatusFilter.all});

  static const none = GroupsFilter();

  /// Normalised search text (trimmed, lower-cased by the caller) or null.
  final String? query;
  final GroupStatusFilter status;

  int get activeCount =>
      ((query ?? '').isNotEmpty ? 1 : 0) +
      (status != GroupStatusFilter.all ? 1 : 0);

  bool get isActive => activeCount > 0;

  GroupsFilter copyWith({Object? query = _keep, GroupStatusFilter? status}) =>
      GroupsFilter(
        query: identical(query, _keep) ? this.query : query as String?,
        status: status ?? this.status,
      );

  @override
  bool operator ==(Object other) =>
      other is GroupsFilter && other.query == query && other.status == status;

  @override
  int get hashCode => Object.hash(query, status);
}

/// [positions] is groupId → my net position (positive: others owe me).
/// A group with no entry is settled. Order is unchanged.
List<GroupRow> applyGroupsFilter(
  List<GroupRow> groups,
  Map<String, int> positions,
  GroupsFilter f,
) {
  final needle = f.query?.trim().toLowerCase();
  return [
    for (final g in groups)
      if ((needle == null || needle.isEmpty ||
              g.name.toLowerCase().contains(needle)) &&
          switch (f.status) {
            GroupStatusFilter.all => true,
            GroupStatusFilter.owesMe => (positions[g.id] ?? 0) > 0,
            GroupStatusFilter.iOwe => (positions[g.id] ?? 0) < 0,
            GroupStatusFilter.settled => (positions[g.id] ?? 0) == 0,
          })
        g,
  ];
}
