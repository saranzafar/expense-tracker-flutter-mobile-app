/// Home "Up next": what needs the user's attention, most urgent first. No UI.
///
/// API:
/// - [upNextProvider] — `Provider<AsyncValue<List<UpNextItem>>>`, the full
///   sorted list ("See all"). Home shows the first [kUpNextHomeLimit].
/// - [buildUpNext] — the pure function behind it, for tests.
///
/// Sources and urgency tiers (lower tier first):
/// 0. Overdue — open loans (either direction) whose expected return day is
///    before today; projects whose end date passed with money still unpaid.
///    Oldest due date first.
/// 1. Due soon — the same, due today through today + [kUpNextDueSoonDays].
///    Soonest first.
/// 2. Group members who owe me, one item per (group, member), from the same
///    settle-up transfers the group screen shows. Largest first. Only groups
///    in the app currency (the amount is formatted in it; no FX).
/// 3. Other unpaid projects (total > paid) due later or with no end date.
///    Soonest first, undated last.
/// Loans due later than the window, or with no due date, are not listed.
/// Settled / forgiven loans (`returned`) and fully repaid loans never appear.
/// A project is listed whenever total > paid, completed or not: completion is
/// an explicit mark independent of payments, and a delivered-but-unpaid
/// project is exactly what needs chasing. The schema has no milestones, so the
/// "next milestone" is the unpaid remainder, due at the project's end date.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/due_order.dart';
import 'database.dart';
import 'features.dart';
import 'people.dart';
import 'providers.dart';
import 'screen_common.dart';
import 'settings_repo.dart';

const kUpNextHomeLimit = 2;
const kUpNextDueSoonDays = kDueSoonDays;

enum UpNextKind { overdueLoan, loanDueSoon, groupOwesYou, projectMilestone }

/// Where tapping an item goes. Exactly the ids that apply are set: a loan
/// carries [loanId] and [personName] (when it has a counterparty), a group
/// item [groupId] and [personName], a project [projectId].
class UpNextTarget {
  const UpNextTarget({this.personName, this.groupId, this.loanId, this.projectId});
  final String? personName;
  final String? groupId;
  final String? loanId;
  final String? projectId;
}

class UpNextItem {
  const UpNextItem({
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.amountMinor,
    required this.direction,
    required this.dueAt,
    required this.target,
    required this.overdue,
  });

  final UpNextKind kind;

  /// Person or project name.
  final String title;

  /// Plain English context ("You lent · overdue", "Owes you in Flat 4B").
  /// The UI may compose its own from [kind] / [dueAt] instead.
  final String subtitle;

  /// Unsigned, minor units, app currency. Sign comes from [direction].
  final int amountMinor;
  final MoneyDirection direction;

  /// Null for group balances and undated projects.
  final DateTime? dueAt;
  final UpNextTarget target;

  /// Due before today. Render in the negative colour.
  final bool overdue;
}

List<UpNextItem> buildUpNext({
  required PeopleLedger ledger,
  required List<ProjectRow> projects,
  required Map<String, int> receivedByProject,
  required String appCurrencyCode,
  required DateTime now,
  bool showLoans = true,
  bool showGroups = true,
  bool showProjects = true,
}) {
  final today = dayOf(now);
  final soonEnd = DateTime(today.year, today.month, today.day + kUpNextDueSoonDays + 1);
  final ranked = <(int tier, UpNextItem item)>[];

  for (final e in showLoans ? ledger.loans : const <LoanLedgerEntry>[]) {
    if (!e.isOpen) continue;
    final due = e.loan.expectedReturnAt;
    if (due == null || !due.isBefore(soonEnd)) continue;
    final overdue = dayOf(due).isBefore(today);
    final lent = e.direction == MoneyDirection.toYou;
    final name = e.loan.counterparty?.trim();
    ranked.add((
      overdue ? 0 : 1,
      UpNextItem(
        kind: overdue ? UpNextKind.overdueLoan : UpNextKind.loanDueSoon,
        title: (name == null || name.isEmpty) ? (lent ? 'Loan given' : 'Loan taken') : name,
        subtitle: '${lent ? 'You lent' : 'You borrowed'} · ${overdue ? 'overdue' : 'due soon'}',
        amountMinor: e.outstandingMinor,
        direction: e.direction,
        dueAt: due,
        overdue: overdue,
        target: UpNextTarget(
          loanId: e.loan.id,
          personName: (name == null || name.isEmpty) ? null : name,
        ),
      ),
    ));
  }

  for (final g in showGroups ? ledger.groups : const <GroupLedger>[]) {
    if (!g.inCurrency(appCurrencyCode) || g.myMemberId == null) continue;
    for (final m in g.members) {
      final owed = g.netWithMe(m.id);
      if (owed <= 0) continue;
      ranked.add((
        2,
        UpNextItem(
          kind: UpNextKind.groupOwesYou,
          title: m.displayName.trim(),
          subtitle: 'Owes you in ${g.group.name}',
          amountMinor: owed,
          direction: MoneyDirection.toYou,
          dueAt: null,
          overdue: false,
          target: UpNextTarget(groupId: g.group.id, personName: m.displayName.trim()),
        ),
      ));
    }
  }

  for (final p in showProjects ? projects : const <ProjectRow>[]) {
    final left = p.totalAmountMinor - (receivedByProject[p.id] ?? 0);
    if (left <= 0) continue;
    final due = p.endDate;
    final overdue = due != null && dayOf(due).isBefore(today);
    final soon = due != null && !overdue && due.isBefore(soonEnd);
    ranked.add((
      overdue ? 0 : (soon ? 1 : 3),
      UpNextItem(
        kind: UpNextKind.projectMilestone,
        title: p.name,
        subtitle: overdue ? 'Project payment · overdue' : 'Project payment due',
        amountMinor: left,
        direction: MoneyDirection.toYou,
        dueAt: due,
        overdue: overdue,
        target: UpNextTarget(projectId: p.id),
      ),
    ));
  }

  int byDue(UpNextItem a, UpNextItem b) {
    final da = a.dueAt, db = b.dueAt;
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return da.compareTo(db);
  }

  ranked.sort((a, b) {
    final t = a.$1.compareTo(b.$1);
    if (t != 0) return t;
    final d = a.$1 == 2 ? 0 : byDue(a.$2, b.$2);
    if (d != 0) return d;
    final amt = b.$2.amountMinor.compareTo(a.$2.amountMinor);
    if (amt != 0) return amt;
    return a.$2.title.compareTo(b.$2.title);
  });
  return [for (final r in ranked) r.$2];
}

final upNextProvider = Provider<AsyncValue<List<UpNextItem>>>((ref) {
  final code = ref.watch(currencyProvider.select((c) => c.code));
  final now = ref.watch(clockProvider)();
  final features = ref.watch(featureAvailabilityProvider);
  return combineAsync(
    [
      ref.watch(peopleLedgerProvider),
      ref.watch(projectsProvider),
      ref.watch(receivedByProjectProvider),
    ],
    (d) => buildUpNext(
      ledger: d[0] as PeopleLedger,
      projects: d[1] as List<ProjectRow>,
      receivedByProject: d[2] as Map<String, int>,
      appCurrencyCode: code,
      now: now,
      showLoans: features.loans,
      // The stored choice: cached groups only exist where accounts do.
      showGroups: ref.watch(featuresProvider.select((f) => f.groups)),
      showProjects: features.projects,
    ),
  );
});
