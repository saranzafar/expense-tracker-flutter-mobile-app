import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme.dart';
import '../../../data/filter_providers.dart';
import '../../../data/filters.dart';
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import '../../reports/data/report_loaders.dart';
import '../../reports/ui/report_sheet.dart';
import '../../shared/category_filter_sheet.dart';
import '../../shared/filters/filter_drawer.dart';
import '../../shared/filters/filter_widgets.dart';

/// The row under the Money segment: one "Filters" chip with its active count,
/// and "Report". Both act on whichever half (Loans or Projects) is showing,
/// and share the scoped search text so a report covers what the list shows.
class MoneyFilterBar extends ConsumerWidget {
  const MoneyFilterBar({super.key, required this.loans, this.query});

  final bool loans;

  /// Normalised scoped-search text, or null.
  final String? query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = loans
        ? ref.watch(loansFilterProvider.select((f) => f.activeCount))
        : ref.watch(projectsFilterProvider.select((f) => f.activeCount));
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.lg,
        0,
      ),
      child: Row(
        children: [
          FiltersChip(
            count: count,
            onTap: () => loans
                ? openLoansFilters(context, ref)
                : openProjectsFilters(context, ref),
          ),
          const SizedBox(width: AppSpacing.sm),
          ReportChip(
            onTap: () {
              final now = ref.read(clockProvider)();
              final q = query;
              if (loans) {
                final f = ref.read(loansFilterProvider);
                showReportSheet(
                  context,
                  title: 'Loans report',
                  load: (r) =>
                      loadLoansReport(r, filter: f, query: q, now: now),
                );
              } else {
                final f = ref.read(projectsFilterProvider);
                showReportSheet(
                  context,
                  title: 'Projects report',
                  load: (r) =>
                      loadProjectsReport(r, filter: f, query: q, now: now),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}

Future<void> openLoansFilters(BuildContext context, WidgetRef ref) async {
  final currency = ref.read(currencyProvider);
  final now = ref.read(clockProvider)();
  final result = await showFilterDrawer<LoansFilter>(
    context,
    title: 'Loan filters',
    initial: ref.read(loansFilterProvider),
    reset: LoansFilter.none,
    finalize: (f) {
      final (lo, hi) = normalizeAmountRange(f.minAmountMinor, f.maxAmountMinor);
      return f.copyWith(minAmountMinor: lo, maxAmountMinor: hi);
    },
    sections: (context, d, set) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilterSection(
          title: 'Direction',
          child: ChoiceChips<LoanTypeFilter>(
            options: const [
              ('All', LoanTypeFilter.all),
              ('You lent', LoanTypeFilter.lent),
              ('You borrowed', LoanTypeFilter.borrowed),
            ],
            value: d.direction,
            onChanged: (v) => set(d.copyWith(direction: v)),
          ),
        ),
        FilterSection(
          title: 'Status',
          child: ChoiceChips<LoanStatusFilter>(
            options: const [
              ('All', LoanStatusFilter.all),
              ('Open', LoanStatusFilter.open),
              ('Overdue', LoanStatusFilter.overdue),
              ('Settled', LoanStatusFilter.settled),
            ],
            value: d.status,
            onChanged: (v) => set(d.copyWith(status: v)),
          ),
        ),
        FilterSection(
          title: 'Person',
          child: PersonSection(
            person: d.person,
            onChanged: (v) => set(d.copyWith(person: v)),
          ),
        ),
        FilterSection(
          title: 'Lent or borrowed on',
          child: DateRangeSection(
            value: d.range,
            now: now,
            onChanged: (v) => set(d.copyWith(range: v)),
          ),
        ),
        FilterSection(
          title: 'Amount lent or borrowed',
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
  if (result == null || !context.mounted) return;
  ref.read(loansFilterProvider.notifier).state = result;
}

Future<void> openProjectsFilters(BuildContext context, WidgetRef ref) async {
  final now = ref.read(clockProvider)();
  final result = await showFilterDrawer<ProjectsFilter>(
    context,
    title: 'Project filters',
    initial: ref.read(projectsFilterProvider),
    reset: ProjectsFilter.none,
    sections: (context, d, set) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilterSection(
          title: 'Status',
          child: ChoiceChips<ProjectStatusFilter>(
            options: const [
              ('All', ProjectStatusFilter.all),
              ('Ongoing', ProjectStatusFilter.ongoing),
              ('Delivered', ProjectStatusFilter.completed),
            ],
            value: d.status,
            onChanged: (v) => set(d.copyWith(status: v)),
          ),
        ),
        FilterSection(
          title: 'Payment',
          child: ChoiceChips<bool>(
            options: const [('Any', false), ('Still to receive', true)],
            value: d.unpaidOnly,
            onChanged: (v) => set(d.copyWith(unpaidOnly: v)),
          ),
        ),
        CategoryFilterSection(
          selected: d.categoryIds.toSet(),
          hint: 'e.g. Design, Web',
          onChanged: (ids) => set(d.copyWith(categoryIds: ids)),
        ),
        const SizedBox(height: AppSpacing.lg),
        FilterSection(
          title: 'Started',
          child: DateRangeSection(
            value: d.range,
            now: now,
            onChanged: (v) => set(d.copyWith(range: v)),
          ),
        ),
      ],
    ),
  );
  if (result == null || !context.mounted) return;
  ref.read(projectsFilterProvider.notifier).state = result;
}
