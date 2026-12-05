import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/groups/data/group_sync.dart';

import 'group_sync_test.dart' show FakeRemote;

void main() {
  late AppDatabase db;
  late String gid;
  late String me;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    gid = await db.createGroupLocal(
      name: 'Trip',
      currency: 'EUR',
      ownerUserId: 'u1',
      ownerDisplayName: 'Me',
      placeholderNames: ['A'],
    );
    final ms = await db.select(db.groupMembers).get();
    me = ms.firstWhere((m) => m.userId == 'u1').id;
  });
  tearDown(() => db.close());

  GroupExpensesCompanion expense(String id) => GroupExpensesCompanion.insert(
        id: id,
        groupId: gid,
        paidByMemberId: me,
        amountMinor: 1000,
        occurredAt: DateTime(2026, 5, 1),
        splitMode: 'equal',
        createdByMemberId: me,
        updatedByMemberId: me,
      );

  Future<List<RecordRow>> mirrors() =>
      (db.select(db.records)..where((r) => r.groupExpenseId.isNotNull())).get();

  group('mirror currency (6a)', () {
    test('a group in another currency creates no mirror', () async {
      await db.saveGroupExpense(
        expense: expense('e1'),
        shares: {me: 1000},
        myMemberId: me,
        appCurrencyCode: 'PKR',
      );
      expect(await mirrors(), isEmpty);
      // The expense itself is kept and queued.
      expect(await db.select(db.groupExpenses).get(), hasLength(1));
    });

    test('same currency still mirrors; null skips the check', () async {
      await db.saveGroupExpense(
        expense: expense('e1'),
        shares: {me: 1000},
        myMemberId: me,
        appCurrencyCode: 'EUR',
      );
      expect(await mirrors(), hasLength(1));
      await db.saveGroupExpense(
        expense: expense('e2'),
        shares: {me: 1000},
        myMemberId: me,
      );
      expect(await mirrors(), hasLength(2));
    });

    test('re-applying under a different app currency drops the mirror',
        () async {
      await db.saveGroupExpense(
          expense: expense('e1'), shares: {me: 1000}, myMemberId: me);
      expect(await mirrors(), hasLength(1));
      await db.applyGroupExpense(expense('e1'), {me: 1000},
          myMemberId: me, appCurrencyCode: 'PKR');
      expect(await mirrors(), isEmpty);
    });
  });

  group('outbox owner (6b)', () {
    test('ops are stamped with the user and drain skips other accounts',
        () async {
      String? user = 'u1';
      final remote = FakeRemote();
      final sync = GroupSyncService(
        db: db,
        remote: remote,
        currentUserId: () => user,
      );
      // createGroup was queued with ownerUserId u1; this one via the resolver.
      await db.saveGroupExpense(
          expense: expense('e1'), shares: {me: 1000}, myMemberId: me);
      final ops = await db.sendableOps();
      expect(ops.map((o) => o.userId), everyElement('u1'));

      // A different account signs in on the same device: nothing is sent.
      user = 'u2';
      expect(await sync.drain(force: true), 0);
      expect(remote.calls, isEmpty);
      expect(await db.sendableOps(), hasLength(2));

      // The original account returns: its queue goes out.
      user = 'u1';
      await sync.drain(force: true);
      expect(remote.calls, ['create_group', 'upsert_expense']);
    });

    test('the per-user pending count ignores other and unknown users',
        () async {
      // setUp queued createGroup under u1.
      await db.into(db.pendingOps).insert(PendingOpsCompanion.insert(
          kind: 'leaveGroup',
          payloadJson: '{}',
          userId: const Value('u2')));
      await db.into(db.pendingOps).insert(
          PendingOpsCompanion.insert(kind: 'leaveGroup', payloadJson: '{}'));
      expect(await db.watchPendingOpsCount().first, 3);
      expect(await db.watchPendingOpsCountFor('u1').first, 1);
      expect(await db.watchPendingOpsCountFor('u2').first, 1);
      expect(await db.watchPendingOpsCountFor('u3').first, 0);
    });

    test('an op with no known user is never sent', () async {
      final remote = FakeRemote();
      final sync =
          GroupSyncService(db: db, remote: remote, currentUserId: () => 'u1');
      await db.into(db.pendingOps).insert(PendingOpsCompanion.insert(
          kind: 'leaveGroup', payloadJson: '{"p_group_id":"$gid"}'));
      await db.deleteOp((await db.sendableOps()).first.id); // drop createGroup
      await sync.drain(force: true);
      expect(remote.calls, isEmpty);
    });

    test('writable groups: only where the account is an active member',
        () async {
      expect(await db.watchGroupIdsForUser('u1').first, {gid});
      // Another account on the same phone sees the cache but can't write.
      expect(await db.watchGroupIdsForUser('u2').first, isEmpty);
    });

    test('databaseProvider binds the op user itself', () {
      // After a restore, invalidate(databaseProvider) builds a new database.
      // Its ops must carry the user even if the sync service is never read.
      String? who = 'u9';
      final c = ProviderContainer(overrides: [
        opUserIdProvider.overrideWithValue(() => who),
      ]);
      addTearDown(c.dispose);
      final fresh = c.read(databaseProvider); // lazy: never opened here
      expect(fresh.opUserId?.call(), 'u9');
      c.invalidate(databaseProvider);
      who = 'u7';
      expect(c.read(databaseProvider).opUserId?.call(), 'u7');
    });
  });
}
