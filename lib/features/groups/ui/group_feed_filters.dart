import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import '../../reports/data/report_loaders.dart';
import '../../reports/ui/report_sheet.dart';
import '../../../core/theme.dart';
import '../../shared/filters/filter_drawer.dart';
import '../../shared/filters/filter_widgets.dart';
import '../../../data/database.dart';
import '../data/group_feed_filter.dart';
import '../data/group_providers.dart';
import 'group_widgets.dart' show nameOf;

/// "Filters" and "Report" for one group's Activity feed.
class GroupFeedFilterBar extends ConsumerWidget {
  const GroupFeedFilterBar({
    super.key,
    required this.groupId,
    required this.filter,
    required this.onChanged,
  });

  final String groupId;
  final GroupFeedFilter filter;
  final ValueChanged<GroupFeedFilter> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.xs,
      ),
      child: Row(
        children: [
          FiltersChip(
            count: filter.activeCount,
            onTap: () async {
              final next = await openGroupFeedFilters(
                context,
                ref,
                groupId: groupId,
                current: filter,
              );
              if (next != null) onChanged(next);
            },
          ),
          const SizedBox(width: AppSpacing.sm),
          ReportChip(
            onTap: () {
              final now = ref.read(clockProvider)();
              final f = filter;
              showReportSheet(
                context,
                title: 'Group report',
                load: (r) => loadGroupFeedReport(
                  r,
                  groupId: groupId,
                  filter: f,
                  now: now,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

Future<GroupFeedFilter?> openGroupFeedFilters(
  BuildContext context,
  WidgetRef ref, {
  required String groupId,
  required GroupFeedFilter current,
}) {
  final group = ref.read(groupByIdProvider(groupId)).valueOrNull;
  final currency = currencyByCode(
    group?.currency ?? ref.read(currencyProvider).code,
  );
  final members = <String, GroupMemberRow>{
    for (final m
        in ref.read(groupMembersProvider(groupId)).valueOrNull ??
            const <GroupMemberRow>[])
      m.id: m,
  };
  final me = ref.read(myMemberIdProvider(groupId)).valueOrNull;
  final now = ref.read(clockProvider)();
  return showFilterDrawer<GroupFeedFilter>(
    context,
    title: 'Filters',
    initial: current,
    reset: GroupFeedFilter.none,
    finalize: (f) {
      final (lo, hi) = normalizeAmountRange(f.minAmountMinor, f.maxAmountMinor);
      return f.copyWith(minAmountMinor: lo, maxAmountMinor: hi);
    },
    sections: (context, d, set) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilterSection(
          title: 'Member',
          child: ChoiceChips<String?>(
            options: [
              ('Everyone', null),
              for (final id in members.keys) (nameOf(id, members, me: me), id),
            ],
            value: d.memberId,
            onChanged: (v) => set(d.copyWith(memberId: v)),
          ),
        ),
        FilterSection(
          title: 'Show',
          child: ChoiceChips<GroupFeedKind>(
            options: const [
              ('All', GroupFeedKind.all),
              ('Expenses', GroupFeedKind.expenses),
              ('Settlements', GroupFeedKind.settlements),
            ],
            value: d.kind,
            onChanged: (v) => set(d.copyWith(kind: v)),
          ),
        ),
        FilterSection(
          title: 'Date',
          child: DateRangeSection(
            value: d.range,
            now: now,
            onChanged: (v) => set(d.copyWith(range: v)),
          ),
        ),
        FilterSection(
          title: 'Amount',
          child: AmountRangeSection(
            currency: currency,
            min: d.minAmountMinor,
            max: d.maxAmountMinor,
            onChanged: (lo, hi) =>
                set(d.copyWith(minAmountMinor: lo, maxAmountMinor: hi)),
          ),
        ),
      ],
    ),
  );
}
