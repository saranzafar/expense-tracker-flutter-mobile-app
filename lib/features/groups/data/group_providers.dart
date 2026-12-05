import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/balances.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../account/data/account_providers.dart';
import 'group_remote.dart';
import 'group_sync.dart';

/// Null remote (Supabase off) or no signed-in user makes every method a no-op.
final groupSyncServiceProvider = Provider<GroupSyncService>((ref) {
  final client = ref.watch(supabaseClientProvider);
  final service = GroupSyncService(
    db: ref.watch(databaseProvider),
    remote: client == null ? null : SupabaseGroupRemote(client),
    currentUserId: () => client?.auth.currentUser?.id,
    appCurrency: () => ref.read(currencyProvider).code,
  );
  ref.onDispose(service.dispose);
  // Account switch / sign-out waits for an in-flight drain before swapping
  // the session (the drain also re-checks the user per op).
  final accounts = client == null ? null : ref.read(accountsRepoProvider);
  if (accounts != null) {
    accounts.beforeSessionChange = service.quiesce;
    ref.onDispose(() {
      if (accounts.beforeSessionChange == service.quiesce) {
        accounts.beforeSessionChange = null;
      }
    });
  }
  return service;
});

/// Cached groups, alphabetical. Readable offline and while signed out.
final groupsProvider = StreamProvider<List<GroupRow>>(
  (ref) => ref.watch(databaseProvider).watchGroups(),
);

final groupByIdProvider = StreamProvider.autoDispose.family<GroupRow?, String>(
  (ref, id) => ref.watch(databaseProvider).watchGroup(id),
);

final groupMembersProvider = StreamProvider.autoDispose
    .family<List<GroupMemberRow>, String>(
      (ref, groupId) => ref.watch(databaseProvider).watchGroupMembers(groupId),
    );

/// Family key for a paginated expense list. Same shape as `RecordsQuery`: both
/// fields are in `==` and `hashCode`.
class GroupExpensesQuery {
  const GroupExpensesQuery(this.groupId, {this.limit = pageSize});

  static const pageSize = 50;
  final String groupId;
  final int limit;

  @override
  bool operator ==(Object other) =>
      other is GroupExpensesQuery &&
      other.groupId == groupId &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(groupId, limit);
}

final groupExpensesProvider = StreamProvider.autoDispose
    .family<List<GroupExpenseRow>, GroupExpensesQuery>(
      (ref, q) => ref
          .watch(databaseProvider)
          .watchGroupExpenses(q.groupId, limit: q.limit),
    );

/// One expense row (including a tombstoned one), for the edit form.
final groupExpenseByIdProvider = FutureProvider.autoDispose
    .family<GroupExpenseRow?, String>(
      (ref, id) => ref.watch(databaseProvider).groupExpenseById(id),
    );

final groupSharesForExpenseProvider = StreamProvider.autoDispose
    .family<List<ExpenseShareRow>, String>(
      (ref, expenseId) =>
          ref.watch(databaseProvider).watchSharesForExpense(expenseId),
    );

final groupSettlementsProvider = StreamProvider.autoDispose
    .family<List<SettlementRow>, String>(
      (ref, groupId) =>
          ref.watch(databaseProvider).watchGroupSettlements(groupId),
    );

/// My `GroupMembers.id` in the group, or null until the group is synced.
final myMemberIdProvider = StreamProvider.autoDispose.family<String?, String>(
  (ref, groupId) => ref.watch(databaseProvider).watchMyMemberId(groupId),
);

/// Who owes what in one group.
class GroupBalances {
  const GroupBalances({required this.net, required this.transfers});

  /// memberId → net minor units. Positive = is owed. Sums to 0.
  final Map<String, int> net;

  /// "Settle up" suggestions: simplified when the group asks for it, otherwise
  /// the plain pairwise debts.
  final List<Transfer> transfers;

  @override
  bool operator ==(Object other) =>
      other is GroupBalances &&
      other.net.length == net.length &&
      other.net.entries.every((e) => net[e.key] == e.value) &&
      listEquals(other.transfers, transfers);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(
      net.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAll(transfers),
  );
}

final groupBalancesProvider = StreamProvider.autoDispose
    .family<GroupBalances, String>((ref, groupId) {
      final db = ref.watch(databaseProvider);
      final simplify = ref.watch(
        groupByIdProvider(
          groupId,
        ).select((g) => g.valueOrNull?.simplifyDebts ?? false),
      );
      return db.watchGroupBalanceInputs(groupId).map((i) {
        final net = netBalances(
          expenses: i.expenses,
          settlements: i.settlements,
        );
        final transfers = simplify
            ? simplifyDebts(net)
            : pairwiseDebts(expenses: i.expenses, settlements: i.settlements);
        return GroupBalances(net: net, transfers: transfers);
      });
    });

/// Ops waiting to be sent. Drives the "syncing…" indicator; parked (rejected)
/// ops are counted by [failedOpsProvider] instead.
final pendingOpsCountProvider = StreamProvider<int>(
  (ref) => ref.watch(databaseProvider).watchPendingOpsCount(),
);

/// Ops the signed-in account will send ([AppDatabase.sendableOpsFor]), 0 when
/// signed out. Use this, not [pendingOpsCountProvider], for anything that
/// tells the user their changes are waiting: another account's parked ops
/// never sync under this one.
final myPendingOpsCountProvider = StreamProvider<int>((ref) {
  final user = ref.watch(currentUserIdProvider);
  if (user == null) return Stream.value(0);
  return ref.watch(databaseProvider).watchPendingOpsCountFor(user);
});

/// Ops the server rejected permanently ("couldn't sync" badge).
final failedOpsProvider = StreamProvider<List<PendingOpRow>>(
  (ref) => ref.watch(databaseProvider).watchFailedOps(),
);

/// Keeps a realtime channel open while something watches it:
/// `ref.watch(groupRealtimeProvider(id))` from the group screen.
final groupRealtimeProvider = Provider.autoDispose.family<void, String>(
  (ref, groupId) =>
      ref.onDispose(ref.read(groupSyncServiceProvider).openGroup(groupId)),
);

/// The signed-in user's id, or null. Overridable in tests.
final currentUserIdProvider = Provider<String?>(
  (ref) => ref.watch(authSessionProvider.select((s) => s.valueOrNull?.user.id)),
);

/// Groups the signed-in account can write to: it has an active membership
/// row there. A switched-to account still sees the previous account's cached
/// groups (readable), but adding, settling, editing or leaving there would be
/// queued under a user who is not a member and parked by the server (42501).
final writableGroupIdsProvider = StreamProvider<Set<String>>((ref) {
  final uid = ref.watch(currentUserIdProvider);
  if (uid == null) return Stream.value(const <String>{});
  return ref.watch(databaseProvider).watchGroupIdsForUser(uid);
});

/// Whether the signed-in account is an active member of [groupId].
final canWriteGroupProvider = Provider.autoDispose.family<bool, String>(
  (ref, groupId) =>
      ref.watch(writableGroupIdsProvider).valueOrNull?.contains(groupId) ??
      false,
);

/// groupId → my net position (minor units, in that group's own currency).
final groupPositionsProvider = StreamProvider<Map<String, int>>(
  (ref) => ref.watch(databaseProvider).watchGroupPositions(),
);

/// Positions in groups whose currency is NOT the app currency, summed per
/// currency code. Never folded into the main figure (no FX conversion).
final foreignGroupPositionsProvider =
    Provider<Map<String, ({int owed, int owe})>>((ref) {
      final code = ref.watch(currencyProvider.select((c) => c.code));
      final groups = ref.watch(groupsProvider).valueOrNull ?? const [];
      final pos = ref.watch(groupPositionsProvider).valueOrNull ?? const {};
      final out = <String, ({int owed, int owe})>{};
      for (final g in groups) {
        final cur = g.currency.toUpperCase();
        if (cur == code.toUpperCase()) continue;
        final n = pos[g.id] ?? 0;
        if (n == 0) continue;
        final prev = out[cur] ?? (owed: 0, owe: 0);
        out[cur] = n > 0
            ? (owed: prev.owed + n, owe: prev.owe)
            : (owed: prev.owed, owe: prev.owe - n);
      }
      return out;
    });
