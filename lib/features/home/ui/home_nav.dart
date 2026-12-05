import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/date_range.dart';
import '../../../core/haptics.dart';
import '../../../core/routes.dart';
import '../../../data/activity_filter.dart';
import '../../../data/people.dart';
import '../../../data/providers.dart';
import '../../../data/up_next.dart';
import '../../../shell/home_shell.dart';
import '../../groups/ui/group_detail_page.dart';
import '../../insights/ui/insights_page.dart';
import '../../loans/ui/loan_detail_page.dart';
import '../../people/ui/person_page.dart';
import '../../projects/ui/project_detail_page.dart';

/// Where Home's tiles and rows lead. One place, so the shell's tab layout
/// (Activity / Groups / Money) is named once for this feature.

/// Switches to the Activity tab, optionally pre-filtered. Pops pushed pages
/// first (Insights), so the tab is what the user sees.
void openActivity(BuildContext context, WidgetRef ref, {ActivityFilter? filter}) {
  if (filter != null) {
    ref.read(activityFilterProvider.notifier).request(filter);
  }
  Navigator.of(context).popUntil((r) => r.isFirst);
  ref.read(shellNavProvider.notifier).goToTab(ShellTab.records);
}

/// Loans and Projects are the two halves of the Money tab; goToTab picks the
/// half through moneySectionProvider.
void openMoney(WidgetRef ref) =>
    ref.read(shellNavProvider.notifier).goToTab(ShellTab.loans);

void openGroups(WidgetRef ref) =>
    ref.read(shellNavProvider.notifier).goToTab(ShellTab.groups);

void openProjects(WidgetRef ref) =>
    ref.read(shellNavProvider.notifier).goToTab(ShellTab.projects);

void openInsights(BuildContext context) {
  AppHaptics.light();
  AppRoute.push<void>(context, const InsightsPage());
}

/// "Income · month" → Activity, income only, this month.
ActivityFilter monthIncomeFilter(DateTime now) => ActivityFilter(
      type: RecordsFilter.incomeOnly,
      range: DateRangeFilter.custom(
        DateTime(now.year, now.month),
        DateTime(now.year, now.month + 1)
            .subtract(const Duration(microseconds: 1)),
      ),
    );

/// Opens what an "Up next" row is about.
///
/// Person-scoped items (a loan with a counterparty, a group member) open the
/// Person page; the rest open the loan, group or project.
void openUpNextTarget(BuildContext context, WidgetRef ref, UpNextItem item) {
  AppHaptics.light();
  final t = item.target;
  if (t.personName != null) {
    AppRoute.push<void>(context, PersonPage(name: t.personName!));
    return;
  }
  if (t.loanId != null) {
    final ledger = ref.read(peopleLedgerProvider).valueOrNull;
    final entry = ledger?.loans.where((e) => e.loan.id == t.loanId).firstOrNull;
    if (entry != null) {
      AppRoute.push<void>(context, LoanDetailPage(initialLoan: entry.loan));
      return;
    }
    openMoney(ref);
    return;
  }
  if (t.groupId != null) {
    AppRoute.push<void>(context, GroupDetailPage(groupId: t.groupId!));
    return;
  }
  if (t.projectId != null) {
    final projects = ref.read(projectsProvider).valueOrNull;
    final p = projects?.where((p) => p.id == t.projectId).firstOrNull;
    if (p != null) {
      AppRoute.push<void>(context, ProjectDetailPage(initialProject: p));
      return;
    }
    openProjects(ref);
  }
}
