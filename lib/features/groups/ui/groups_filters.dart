import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../../../data/filter_providers.dart';
import '../../../data/filters.dart';
import '../../../data/screen_common.dart';
import '../../reports/data/report_loaders.dart';
import '../../reports/ui/report_sheet.dart';
import '../../shared/filters/filter_drawer.dart';
import '../../shared/filters/filter_widgets.dart';

/// "Filters" and "Report" for the Groups list. The drawer holds a name search
/// and the status (owes me, I owe, settled).
class GroupsFilterBar extends ConsumerWidget {
  const GroupsFilterBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(groupsFilterProvider.select((f) => f.activeCount));
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          FiltersChip(
            count: count,
            onTap: () => openGroupsFilters(context, ref),
          ),
          const SizedBox(width: AppSpacing.sm),
          ReportChip(
            onTap: () {
              final f = ref.read(groupsFilterProvider);
              final now = ref.read(clockProvider)();
              showReportSheet(
                context,
                title: 'Groups report',
                load: (r) => loadGroupsReport(r, filter: f, now: now),
              );
            },
          ),
        ],
      ),
    );
  }
}

Future<void> openGroupsFilters(BuildContext context, WidgetRef ref) async {
  final result = await showFilterDrawer<GroupsFilter>(
    context,
    title: 'Group filters',
    initial: ref.read(groupsFilterProvider),
    reset: GroupsFilter.none,
    finalize: (f) {
      final q = f.query?.trim().toLowerCase();
      return f.copyWith(query: (q == null || q.isEmpty) ? null : q);
    },
    sections: (context, d, set) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilterSection(
          title: 'Name',
          child: TextSearchSection(
            text: d.query ?? '',
            hint: 'Search groups',
            onChanged: (v) => set(d.copyWith(query: v)),
          ),
        ),
        FilterSection(
          title: 'Balance',
          child: ChoiceChips<GroupStatusFilter>(
            options: const [
              ('All', GroupStatusFilter.all),
              ('Owes me', GroupStatusFilter.owesMe),
              ('I owe', GroupStatusFilter.iOwe),
              ('Settled', GroupStatusFilter.settled),
            ],
            value: d.status,
            onChanged: (v) => set(d.copyWith(status: v)),
          ),
        ),
      ],
    ),
  );
  if (result == null || !context.mounted) return;
  ref.read(groupsFilterProvider.notifier).state = result;
}
