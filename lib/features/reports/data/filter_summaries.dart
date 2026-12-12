/// One readable line per active filter, printed on the report sheet and at
/// the top of the PDF. A filter that silently hides rows is the classic way a
/// report misleads, so these always say what is in force.
library;

import '../../../core/date_range.dart';
import '../../../data/database.dart';
import '../../../data/filters.dart';
import '../../../data/providers.dart';
import '../../groups/data/group_feed_filter.dart';
import '../../records/data/activity_data.dart';

typedef MoneyFmt = String Function(int minor);

String? _amountLine(int? min, int? max, MoneyFmt fmt) {
  if (min == null && max == null) return null;
  if (min != null && max != null) return 'Amount: ${fmt(min)} to ${fmt(max)}';
  return min != null ? 'Amount: at least ${fmt(min)}' : 'Amount: up to ${fmt(max!)}';
}

String _typesLabel(RecordsFilter f) {
  const order = [
    (RecordType.expense, 'Expenses'),
    (RecordType.income, 'Income'),
    (RecordType.loanGiven, 'Loans given'),
    (RecordType.loanTaken, 'Loans taken'),
  ];
  return [
    for (final (t, label) in order)
      if (f.types.contains(t)) label,
  ].join(', ');
}

String sortLabel(RecordSort s) => switch (s) {
      RecordSort.newest => 'Newest first',
      RecordSort.oldest => 'Oldest first',
      RecordSort.largest => 'Largest first',
      RecordSort.smallest => 'Smallest first',
      RecordSort.dueDate => 'Due date first',
    };

List<String> activityFilterSummary(
  ActivityFilters f, {
  required String? query,
  required List<String> categoryNames,
  required MoneyFmt fmt,
  required DateTime now,
}) =>
    [
      'Date: ${activityRangeLabel(f.range, now)}',
      'Types: ${_typesLabel(f.types)}',
      if (categoryNames.isNotEmpty) 'Categories: ${categoryNames.join(', ')}',
      ?_amountLine(f.minAmountMinor, f.maxAmountMinor, fmt),
      'Sort: ${sortLabel(f.sort)}',
      if (query != null && query.isNotEmpty) 'Search: "$query"',
    ];

List<String> loansFilterSummary(
  LoansFilter f, {
  required String? personName,
  required String? query,
  required MoneyFmt fmt,
  required DateTime now,
}) =>
    [
      if (f.direction != LoanTypeFilter.all)
        'Direction: ${f.direction == LoanTypeFilter.lent ? 'You lent' : 'You borrowed'}',
      if (f.status != LoanStatusFilter.all)
        'Status: ${switch (f.status) {
          LoanStatusFilter.open => 'Open',
          LoanStatusFilter.overdue => 'Overdue',
          LoanStatusFilter.settled => 'Settled',
          LoanStatusFilter.all => 'All',
        }}',
      if (f.person != null) 'Person: ${personName ?? f.person}',
      if (!isAllTime(f.range)) 'Date: ${activityRangeLabel(f.range, now)}',
      ?_amountLine(f.minAmountMinor, f.maxAmountMinor, fmt),
      if (query != null && query.isNotEmpty) 'Search: "$query"',
    ];

List<String> projectsFilterSummary(
  ProjectsFilter f, {
  required List<String> categoryNames,
  required String? query,
  required DateTime now,
}) =>
    [
      if (f.status != ProjectStatusFilter.all)
        'Status: ${f.status == ProjectStatusFilter.ongoing ? 'Ongoing' : 'Delivered'}',
      if (f.unpaidOnly) 'Only projects with money still to receive',
      if (categoryNames.isNotEmpty) 'Categories: ${categoryNames.join(', ')}',
      if (!isAllTime(f.range)) 'Started: ${activityRangeLabel(f.range, now)}',
      if (query != null && query.isNotEmpty) 'Search: "$query"',
    ];

List<String> groupsFilterSummary(GroupsFilter f) => [
      if ((f.query ?? '').isNotEmpty) 'Search: "${f.query}"',
      if (f.status != GroupStatusFilter.all)
        'Status: ${switch (f.status) {
          GroupStatusFilter.owesMe => 'Owes me',
          GroupStatusFilter.iOwe => 'I owe',
          GroupStatusFilter.settled => 'Settled',
          GroupStatusFilter.all => 'All',
        }}',
    ];

List<String> groupFeedFilterSummary(
  GroupFeedFilter f, {
  required String? memberName,
  required MoneyFmt fmt,
  required DateTime now,
}) =>
    [
      if (f.memberId != null) 'Member: ${memberName ?? 'Someone'}',
      if (f.kind != GroupFeedKind.all)
        'Showing: ${f.kind == GroupFeedKind.expenses ? 'Expenses only' : 'Settlements only'}',
      if (!isAllTime(f.range)) 'Date: ${activityRangeLabel(f.range, now)}',
      ?_amountLine(f.minAmountMinor, f.maxAmountMinor, fmt),
    ];

