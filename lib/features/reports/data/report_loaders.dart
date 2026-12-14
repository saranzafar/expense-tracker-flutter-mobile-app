/// Fetches the **unfiltered-by-page** rows a report needs: one-shot queries
/// with no `limit`, so a report covers everything the filter matches, not the
/// 50 rows Activity has scrolled so far.
///
/// Each loader is called with the filter values the screen is showing, so the
/// numbers come from the same functions and the same SQL as the screen.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/date_range.dart';
import '../../../core/report_model.dart';
import '../../../data/database.dart';
import '../../../data/filter_providers.dart';
import '../../../data/filters.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../groups/data/group_feed_filter.dart';
import '../../groups/ui/group_ledger.dart';
import '../../records/data/activity_data.dart';
import 'filter_summaries.dart';
import 'report_builders.dart';

/// The window of the same length directly before [range], or null when
/// [range] has no start (all time). A whole calendar month compares with the
/// month before it and a calendar year with the year before, not with a
/// 31-day slice that straddles two months.
({DateTime from, DateTime to})? previousWindow(
  DateRangeFilter range,
  DateTime now,
) {
  final r = range.resolveOrNull(now);
  if (r == null) return null;
  final year = calendarYearOf(range);
  if (year != null) {
    return (
      from: DateTime(year - 1),
      to: DateTime(year).subtract(const Duration(microseconds: 1)),
    );
  }
  final s = r.start;
  final endsOnMonthEnd =
      r.end ==
      DateTime(
        s.year,
        s.month + 1,
        1,
      ).subtract(const Duration(microseconds: 1));
  if (isCustomRange(range) && s.day == 1 && endsOnMonthEnd) {
    final prev = activityMonthOf(s.year, s.month - 1).resolve(now);
    return (from: prev.start, to: prev.end);
  }
  final len = r.end.difference(r.start);
  return (
    from: r.start.subtract(len),
    to: r.start.subtract(const Duration(microseconds: 1)),
  );
}

List<String> _categoryIdsMatching(WidgetRef ref, String? query) {
  if (query == null || query.isEmpty) return const [];
  final needle = query.toLowerCase();
  return [
    for (final c
        in ref.read(categoriesProvider).valueOrNull ?? const <CategoryRow>[])
      if (c.name.toLowerCase().contains(needle)) c.id,
  ];
}

String? Function(String?) _categoryNamer(WidgetRef ref) {
  final map = ref.read(categoryMapProvider);
  return (id) => id == null ? null : map[id]?.name;
}

Future<ReportModel> loadActivityReport(
  WidgetRef ref, {
  required ActivityFilters filters,
  required String? query,
  required DateTime now,
}) async {
  final db = ref.read(databaseProvider);
  final currency = ref.read(currencyProvider);
  String fmt(int m) => formatMoney(m, currency);
  final name = _categoryNamer(ref);
  // Every ref read happens before the first await: the sheet can close (and
  // the ref die) while the queries run.
  final matchingIds = _categoryIdsMatching(ref, query);

  Future<List<RecordRow>> rowsIn(DateTime? from, DateTime? to) => db
      .watchRecords(
        typesIn: filters.types.types,
        from: from,
        to: to,
        categoryIds: filters.categoryIds,
        query: query,
        categoryIdsIn: matchingIds,
        minAmountMinor: filters.minAmountMinor,
        maxAmountMinor: filters.maxAmountMinor,
        sort: filters.sort,
      )
      .first;

  final r = filters.range.resolveOrNull(now);
  final rows = await rowsIn(r?.start, r?.end);
  final prevWindow = previousWindow(filters.range, now);
  final prevRows = prevWindow == null
      ? null
      : await rowsIn(prevWindow.from, prevWindow.to);

  final catNames = [
    for (final id in filters.categoryIds)
      if (name(id) != null) name(id)!,
  ];
  return buildActivityReport(
    rows: rows,
    previousRows: prevRows,
    categoryName: name,
    fmt: fmt,
    currencyCode: currency.code,
    periodLabel: activityRangeLabel(filters.range, now),
    now: now,
    filterSummary: activityFilterSummary(
      filters,
      query: query,
      categoryNames: catNames,
      fmt: fmt,
      now: now,
    ),
  );
}

Future<ReportModel> loadLoansReport(
  WidgetRef ref, {
  required LoansFilter filter,
  required String? query,
  required DateTime now,
}) async {
  final db = ref.read(databaseProvider);
  final currency = ref.read(currencyProvider);
  String fmt(int m) => formatMoney(m, currency);
  final r = filter.range.resolveOrNull(now);
  // Read before the first await (the sheet may close mid-load).
  final matchingIds = _categoryIdsMatching(ref, query);
  final people = ref.read(loanPeopleProvider);
  final categoryName = _categoryNamer(ref);

  Future<List<RecordRow>> rows(bool returned) => db
      .watchRecords(
        typesIn: filter.direction.types,
        loanReturned: returned,
        from: r?.start,
        to: r?.end,
        query: query,
        categoryIdsIn: matchingIds,
        minAmountMinor: filter.minAmountMinor,
        maxAmountMinor: filter.maxAmountMinor,
      )
      .first;

  final repaid = await db.watchRepaidTotals().first;
  final split = splitLoans(
    openRows: await rows(false),
    settledRows: await rows(true),
    repaid: repaid,
    filter: filter,
    now: now,
  );
  String? personName;
  if (filter.person != null) {
    for (final p in people) {
      if (p.key == filter.person) personName = p.name;
    }
  }
  return buildLoansReport(
    split: split,
    repaid: repaid,
    categoryName: categoryName,
    fmt: fmt,
    currencyCode: currency.code,
    periodLabel: isAllTime(filter.range)
        ? ''
        : activityRangeLabel(filter.range, now),
    now: now,
    filterSummary: loansFilterSummary(
      filter,
      personName: personName,
      query: query,
      fmt: fmt,
      now: now,
    ),
  );
}

Future<ReportModel> loadProjectsReport(
  WidgetRef ref, {
  required ProjectsFilter filter,
  required String? query,
  required DateTime now,
}) async {
  final db = ref.read(databaseProvider);
  final currency = ref.read(currencyProvider);
  String fmt(int m) => formatMoney(m, currency);
  final name = _categoryNamer(ref);
  final received = await db.watchReceivedByProject().first;
  final needle = query?.toLowerCase();
  final projects = [
    for (final p in applyProjectsFilter(
      await db.watchProjects().first,
      received,
      filter,
      now,
    ))
      if (needle == null ||
          '${p.name} ${p.description ?? ''}'.toLowerCase().contains(needle))
        p,
  ];
  return buildProjectsReport(
    projects: projects,
    received: received,
    categoryName: name,
    fmt: fmt,
    currencyCode: currency.code,
    periodLabel: isAllTime(filter.range)
        ? ''
        : activityRangeLabel(filter.range, now),
    now: now,
    filterSummary: projectsFilterSummary(
      filter,
      categoryNames: [
        for (final id in filter.categoryIds)
          if (name(id) != null) name(id)!,
      ],
      query: query,
      now: now,
    ),
  );
}

Future<ReportModel> loadGroupsReport(
  WidgetRef ref, {
  required GroupsFilter filter,
  required DateTime now,
}) async {
  final db = ref.read(databaseProvider);
  final currency = ref.read(currencyProvider);
  final positions = await db.watchGroupPositions().first;
  final groups = applyGroupsFilter(
    await db.watchGroups().first,
    positions,
    filter,
  );
  return buildGroupsReport(
    groups: groups,
    positions: positions,
    appCurrencyCode: currency.code,
    fmtIn: (m, code) => formatMoney(m, currencyByCode(code)),
    filterSummary: groupsFilterSummary(filter),
    now: now,
  );
}

Future<ReportModel> loadGroupFeedReport(
  WidgetRef ref, {
  required String groupId,
  required GroupFeedFilter filter,
  required DateTime now,
}) async {
  final db = ref.read(databaseProvider);
  final appCurrencyCode = ref.read(currencyProvider).code;
  final ledgerFuture = ref.read(groupLedgerProvider(groupId).future);
  final group = await db.watchGroup(groupId).first;
  final currency = currencyByCode(group?.currency ?? appCurrencyCode);
  final members = {
    for (final m in await db.watchGroupMembers(groupId).first) m.id: m,
  };
  final me = await db.watchMyMemberId(groupId).first;
  String memberName(String id) =>
      id == me ? 'You' : (members[id]?.displayName ?? 'Someone');
  String fmt(int m) => formatMoney(m, currency);
  final ledger = applyGroupFeedFilter(
    await ledgerFuture,
    filter,
    now,
  );
  return buildGroupFeedReport(
    groupName: group?.name ?? 'Group',
    ledger: ledger,
    memberName: memberName,
    fmt: fmt,
    currencyCode: currency.code,
    now: now,
    filterSummary: groupFeedFilterSummary(
      filter,
      memberName: filter.memberId == null ? null : memberName(filter.memberId!),
      fmt: fmt,
      now: now,
    ),
  );
}
