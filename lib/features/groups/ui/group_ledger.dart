import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';

import '../../../data/database.dart';
import '../../../data/providers.dart';

/// Everything the group screen draws from, in one stream: every live expense
/// (newest first) with its shares, and every live settlement.
///
/// Presentation-only. The balance maths stays in `groupBalancesProvider`;
/// this exists so the activity feed, the hero's "spent · you paid · your
/// share" line, the member filter and the expense drawer read shares from one
/// map instead of opening a stream per row.
class GroupLedger {
  const GroupLedger({
    required this.expenses,
    required this.shares,
    required this.settlements,
  });

  final List<GroupExpenseRow> expenses;

  /// expenseId → memberId → owed minor units.
  final Map<String, Map<String, int>> shares;
  final List<SettlementRow> settlements;

  static const empty = GroupLedger(expenses: [], shares: {}, settlements: []);

  /// Total of every live expense.
  int get spent => expenses.fold(0, (a, e) => a + e.amountMinor);

  /// What [memberId] paid for, across every expense.
  int paidBy(String? memberId) => memberId == null
      ? 0
      : expenses
            .where((e) => e.paidByMemberId == memberId)
            .fold(0, (a, e) => a + e.amountMinor);

  /// [memberId]'s share across every expense.
  int shareOf(String? memberId) {
    if (memberId == null) return 0;
    var total = 0;
    for (final e in expenses) {
      total += shares[e.id]?[memberId] ?? 0;
    }
    return total;
  }

  /// What one expense did to [memberId]'s position: positive = they lent
  /// (paid more than their share), negative = they borrowed.
  int effectOn(GroupExpenseRow e, String? memberId) {
    if (memberId == null) return 0;
    final paid = e.paidByMemberId == memberId ? e.amountMinor : 0;
    return paid - (shares[e.id]?[memberId] ?? 0);
  }

  /// Whether [memberId] paid for or shares in [e].
  bool involves(GroupExpenseRow e, String memberId) =>
      e.paidByMemberId == memberId ||
      (shares[e.id]?.containsKey(memberId) ?? false);
}

final groupLedgerProvider = StreamProvider.autoDispose
    .family<GroupLedger, String>((ref, groupId) {
      final db = ref.watch(databaseProvider);
      final expenses =
          (db.select(db.groupExpenses)
                ..where((e) => e.groupId.equals(groupId) & e.deletedAt.isNull())
                ..orderBy([
                  (e) => OrderingTerm.desc(e.occurredAt),
                  (e) => OrderingTerm.desc(e.updatedAt),
                ]))
              .watch();
      final shares = db.select(db.expenseShares).watch();
      final settlements = db.watchGroupSettlements(groupId);
      return Rx.combineLatest3(expenses, shares, settlements, (e, sh, st) {
        final ids = {for (final x in e) x.id};
        final byExpense = <String, Map<String, int>>{};
        for (final s in sh) {
          if (!ids.contains(s.expenseId)) continue;
          (byExpense[s.expenseId] ??= {})[s.memberId] = s.owedMinor;
        }
        return GroupLedger(expenses: e, shares: byExpense, settlements: st);
      });
    });

/// Group ids with an op still waiting in the outbox (not parked). Drives the
/// clock glyph on a group row.
final queuedGroupIdsProvider = StreamProvider.autoDispose<Set<String>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(
    db.pendingOps,
  )..where((o) => o.lastError.isNull())).watch().map(
    (ops) => {
      for (final o in ops)
        if (o.groupId != null) o.groupId!,
    },
  );
});
