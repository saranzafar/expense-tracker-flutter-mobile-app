import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/features/groups/data/group_remote.dart';
import 'package:xpense_traker/features/groups/data/group_sync.dart';

class FakeRemote implements GroupRemote {
  final calls = <String>[];
  final params = <Map<String, dynamic>>[];
  final handlers = <String, dynamic Function(Map<String, dynamic>)>{};
  final pulls = <String, GroupPull>{};
  List<String> groupIds = [];
  DateTime? lastSince;
  void Function()? onChange;

  @override
  Future<dynamic> rpc(String fn, Map<String, dynamic> p) async {
    calls.add(fn);
    params.add(p);
    final h = handlers[fn];
    if (h == null) return null;
    return h(p);
  }

  @override
  Future<List<String>> listGroupIds() async => groupIds;

  @override
  Future<GroupPull> pull(String groupId, DateTime? since) async {
    lastSince = since;
    return pulls[groupId] ?? const GroupPull();
  }

  @override
  void Function() subscribe(String groupId, void Function() cb) {
    onChange = cb;
    return () => onChange = null;
  }
}

PostgrestException rejected(String code, String msg) =>
    PostgrestException(message: msg, code: code);

String iso(DateTime t) => t.toUtc().toIso8601String();

void main() {
  late AppDatabase db;
  late FakeRemote remote;
  late GroupSyncService sync;
  String? user = 'u1';
  var clock = DateTime.utc(2026, 6, 1, 12);

  late String gid;
  late String me;
  late String a;

  setUp(() async {
    user = 'u1';
    clock = DateTime.utc(2026, 6, 1, 12);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    remote = FakeRemote();
    sync = GroupSyncService(
      db: db,
      remote: remote,
      currentUserId: () => user,
      now: () => clock,
    );
    gid = await db.createGroupLocal(
      name: 'Trip',
      currency: 'INR',
      ownerUserId: 'u1',
      ownerDisplayName: 'Me',
      placeholderNames: ['A'],
    );
    final ms = await db.select(db.groupMembers).get();
    me = ms.firstWhere((m) => m.userId == 'u1').id;
    a = ms.firstWhere((m) => m.displayName == 'A').id;
  });
  tearDown(() => db.close());

  Future<void> addExpense(
    String id,
    int amount, {
    String paidBy = '',
    Map<String, int>? shares,
  }) => db.saveGroupExpense(
    expense: GroupExpensesCompanion.insert(
      id: id,
      groupId: gid,
      paidByMemberId: paidBy.isEmpty ? me : paidBy,
      amountMinor: amount,
      description: const Value('Dinner'),
      categoryName: const Value('Food'),
      occurredAt: DateTime.utc(2026, 5, 1),
      splitMode: 'equal',
      createdByMemberId: me,
      updatedByMemberId: me,
    ),
    shares: shares ?? {me: amount ~/ 2, a: amount - amount ~/ 2},
    myMemberId: me,
  );

  Map<String, dynamic> serverExpense(
    String id,
    int amount, {
    DateTime? at,
    DateTime? deleted,
    String desc = 'Server',
  }) => {
    'id': id,
    'group_id': gid,
    'paid_by_member_id': a,
    'amount_minor': amount,
    'description': desc,
    'category_name': null,
    'occurred_at': iso(DateTime.utc(2026, 5, 2)),
    'split_mode': 'equal',
    'created_by_member_id': a,
    'updated_by_member_id': a,
    'updated_at': iso(at ?? DateTime.utc(2026, 6, 1, 13)),
    'deleted_at': deleted == null ? null : iso(deleted),
  };

  Map<String, dynamic> serverShare(String exp, String member, int owed) => {
    'expense_id': exp,
    'member_id': member,
    'owed_minor': owed,
    'weight': null,
  };

  Future<List<RecordRow>> mirrors() =>
      (db.select(db.records)..where((r) => r.groupExpenseId.isNotNull())).get();

  group('drain', () {
    test(
      'stops, without parking, when the account changes mid-drain',
      () async {
        await addExpense('e1', 1000);
        await addExpense('e2', 400);
        // The session is swapped to u2 while the first RPC is in flight.
        remote.handlers['create_group'] = (p) {
          user = 'u2';
          return null;
        };
        final sent = await sync.drain(force: true);
        expect(sent, 1);
        expect(remote.calls, ['create_group']);
        // u1's remaining ops are untouched: not sent as u2, not parked.
        final left = await db.sendableOpsFor('u1');
        expect(left.map((o) => o.kind), ['upsertExpense', 'upsertExpense']);
        expect(
          left.every((o) => o.attempts == 0 && o.lastError == null),
          isTrue,
        );
      },
    );

    test('a rejection that lands after sign-out leaves the op queued', () async {
      remote.handlers['create_group'] = (p) {
        user = null; // signed out mid-call: anon gets 42501
        throw const PostgrestException(message: 'denied', code: '42501');
      };
      await sync.drain(force: true);
      final ops = await db.sendableOpsFor('u1');
      expect(ops.map((o) => o.kind), ['createGroup']);
      expect(ops.single.lastError, isNull);
      expect(ops.single.attempts, 0);
    });

    test('quiesce waits for an in-flight drain', () async {
      final gate = Completer<void>();
      remote.handlers['create_group'] = (p) async {
        await gate.future;
        return null;
      };
      final drained = sync.drain(force: true);
      var quiet = false;
      final q = sync.quiesce().then((_) => quiet = true);
      await Future<void>.delayed(Duration.zero);
      expect(quiet, isFalse);
      gate.complete();
      await drained;
      await q;
      expect(quiet, isTrue);
    });

    test('sends ops in enqueue order and clears the outbox', () async {
      remote.handlers['create_group'] = (p) => {
        'group': {
          'id': gid,
          'name': 'Trip',
          'currency': 'INR',
          'join_code': 'ABC123',
          'simplify_debts': false,
          'created_by': 'u1',
          'updated_at': iso(clock),
          'deleted_at': null,
        },
        'members': <dynamic>[],
        'placeholders': <dynamic>[],
      };
      await addExpense('e1', 1000);
      await addExpense('e2', 400);
      await db.recordSettlement(
        groupId: gid,
        fromMemberId: a,
        toMemberId: me,
        amountMinor: 100,
      );
      await db.deleteGroupExpense('e2');

      final sent = await sync.drain();
      expect(sent, 5);
      expect(remote.calls, [
        'create_group',
        'upsert_expense',
        'upsert_expense',
        'record_settlement',
        'delete_expense',
      ]);
      expect(await db.sendableOps(), isEmpty);
      expect((await db.groupById(gid))!.joinCode, 'ABC123');
      // RPC argument shapes follow the server contract.
      expect(remote.params[1].keys, containsAll(['p_expense', 'p_shares']));
      expect(remote.params[1]['p_expense']['amount_minor'], 1000);
      expect(remote.params[4], {'p_id': 'e2'});
    });

    test(
      'a transient failure stops the drain, keeps every op, then backs off',
      () async {
        await addExpense('e1', 1000);
        await addExpense('e2', 400);
        var failing = true;
        remote.handlers['create_group'] = (_) => null;
        remote.handlers['upsert_expense'] = (p) {
          if (failing) throw const SocketException('offline');
          return {'id': p['p_expense']['id'], 'updated_at': iso(clock)};
        };

        expect(await sync.drain(), 1); // createGroup passes, e1 fails
        var ops = await db.sendableOps();
        expect(ops.map((o) => o.kind), ['upsertExpense', 'upsertExpense']);
        expect(ops.first.attempts, 1);
        expect(ops.first.lastError, isNull); // transient is not an error mark
        expect(remote.calls, [
          'create_group',
          'upsert_expense',
        ]); // e2 not tried

        // Inside the backoff window nothing is sent...
        remote.calls.clear();
        expect(await sync.drain(), 0);
        expect(remote.calls, isEmpty);

        // ...a forced drain (reconnect) ignores it and finishes the job.
        failing = false;
        expect(await sync.drain(force: true), 2);
        expect(await db.sendableOps(), isEmpty);
      },
    );

    test(
      'a validation failure marks lastError, keeps the row, moves on',
      () async {
        await addExpense('e1', 1000);
        await addExpense('e2', 400);
        remote.handlers['upsert_expense'] = (p) {
          if (p['p_expense']['id'] == 'e1') {
            throw rejected('22023', 'shares_sum_mismatch');
          }
          return {'id': 'e2', 'updated_at': iso(clock)};
        };
        await sync.drain();
        // createGroup + e2 went through; e1 is parked.
        final left = await db.select(db.pendingOps).get();
        expect(left, hasLength(1));
        expect(left.single.entityId, 'e1');
        expect(left.single.lastError, contains('shares_sum_mismatch'));
        expect(await db.sendableOps(), isEmpty);
        expect(await db.watchPendingOpsCount().first, 0);
        expect((await db.watchFailedOps().first), hasLength(1));
        // The local expense and its mirror survive.
        final e1 = await (db.select(
          db.groupExpenses,
        )..where((e) => e.id.equals('e1'))).getSingle();
        expect(e1.deletedAt, isNull);
        expect((await mirrors()).map((r) => r.groupExpenseId), contains('e1'));

        // Parked ops are not retried by later drains...
        remote.calls.clear();
        await sync.drain();
        expect(remote.calls, isEmpty);
        // ...until explicitly retried.
        await db.retryFailedOps();
        expect(await db.sendableOps(), hasLength(1));
      },
    );

    test(
      'permission and conflict codes are permanent; 5xx and 429 are not',
      () {
        for (final c in ['22023', '42501', '23505', 'PT409']) {
          expect(
            classifySyncError(rejected(c, 'x')),
            SyncFailure.permanent,
            reason: c,
          );
        }
        for (final c in ['PT429', '500', '503', '28000', 'PGRST301']) {
          expect(
            classifySyncError(rejected(c, 'x')),
            SyncFailure.transient,
            reason: c,
          );
        }
        expect(
          classifySyncError(const SocketException('x')),
          SyncFailure.transient,
        );
        expect(classifySyncError(TimeoutException('x')), SyncFailure.transient);
      },
    );

    test('a refused leave is rolled back by re-reading the group', () async {
      await db.select(db.pendingOps).get(); // createGroup queued
      remote.handlers['create_group'] = (_) => null;
      await sync.drain();
      await db.leaveGroup(gid);
      expect(
        (await (db.select(
          db.groupMembers,
        )..where((m) => m.id.equals(me))).getSingle()).leftAt,
        isNotNull,
      );
      remote.handlers['leave_group'] = (_) =>
          throw rejected('PT409', 'balance_not_settled');
      remote.pulls[gid] = GroupPull(
        members: [
          {
            'id': me,
            'group_id': gid,
            'user_id': 'u1',
            'display_name': 'Me',
            'role': 'owner',
            'updated_at': iso(DateTime.utc(2026, 5, 1)),
            'left_at': null,
          },
        ],
      );
      remote.groupIds = [gid];
      await sync.drain();
      expect(
        (await (db.select(
          db.groupMembers,
        )..where((m) => m.id.equals(me))).getSingle()).leftAt,
        isNull,
      );
      expect((await db.watchFailedOps().first).single.kind, 'leaveGroup');
    });

    test('is a no-op when signed out or Supabase is off', () async {
      await addExpense('e1', 1000);
      user = null;
      expect(await sync.drain(), 0);
      await sync.syncAll();
      expect(remote.calls, isEmpty);
      expect(await db.sendableOps(), isNotEmpty);

      final off = GroupSyncService(
        db: db,
        remote: null,
        currentUserId: () => 'u1',
      );
      expect(await off.drain(), 0);
      expect(off.enabled, isFalse);
    });
  });

  group('pull', () {
    setUp(() async {
      await db.deleteOp((await db.sendableOps()).first.id); // drop createGroup
    });

    test(
      'a newer server row overwrites the local one and the mirror follows',
      () async {
        await addExpense('e1', 1000); // local: me 500 / a 500
        await db.deleteOp((await db.sendableOps()).first.id); // pretend sent
        expect((await mirrors()).single.amountMinor, 500);

        remote.groupIds = [gid];
        remote.pulls[gid] = GroupPull(
          expenses: [serverExpense('e1', 1200)],
          shares: [serverShare('e1', me, 300), serverShare('e1', a, 900)],
        );
        await sync.pullAll();

        final row = await (db.select(db.groupExpenses)).getSingle();
        expect(row.amountMinor, 1200);
        expect(row.description, 'Server');
        expect(row.updatedAt.toUtc(), DateTime.utc(2026, 6, 1, 13));
        final shares = await db.select(db.expenseShares).get();
        expect(
          {for (final s in shares) s.memberId: s.owedMinor},
          {me: 300, a: 900},
        );
        final m = await mirrors();
        expect(m, hasLength(1));
        expect(m.single.amountMinor, 300);
        expect(m.single.description, 'Server');
      },
    );

    test(
      'a server expense I am in creates my mirror (and learns my member id)',
      () async {
        await db.setMyMemberId(gid, null);
        remote.groupIds = [gid];
        remote.pulls[gid] = GroupPull(
          members: [
            {
              'id': me,
              'group_id': gid,
              'user_id': 'u1',
              'display_name': 'Me',
              'role': 'owner',
              'updated_at': iso(DateTime.utc(2026, 6, 1)),
              'left_at': null,
            },
          ],
          expenses: [serverExpense('e9', 600)],
          shares: [serverShare('e9', me, 200), serverShare('e9', a, 400)],
        );
        await sync.pullAll();
        expect((await db.groupById(gid))!.myMemberId, me);
        expect((await mirrors()).single.amountMinor, 200);
      },
    );

    test(
      'a tombstone removes the mirror and the expense from the list',
      () async {
        await addExpense('e1', 1000);
        await db.deleteOp((await db.sendableOps()).first.id);
        expect(await mirrors(), hasLength(1));

        remote.groupIds = [gid];
        remote.pulls[gid] = GroupPull(
          expenses: [
            serverExpense('e1', 1000, deleted: DateTime.utc(2026, 6, 1, 14)),
          ],
        );
        await sync.pullAll();
        expect(await mirrors(), isEmpty);
        expect(await db.watchGroupExpenses(gid).first, isEmpty);
        // Still stored, as a tombstone, so it can never be resurrected.
        expect(
          (await db.select(db.groupExpenses).getSingle()).deletedAt,
          isNotNull,
        );
      },
    );

    test('a row with a local edit still queued is not overwritten', () async {
      await addExpense('e1', 1000);
      remote.groupIds = [gid];
      remote.pulls[gid] = GroupPull(
        expenses: [serverExpense('e1', 777)],
        shares: [serverShare('e1', me, 777)],
      );
      await sync.pullAll();
      expect((await db.select(db.groupExpenses).getSingle()).amountMinor, 1000);
      expect((await mirrors()).single.amountMinor, 500);
    });

    test(
      'the cursor advances and the next pull overlaps it by 5 seconds',
      () async {
        remote.groupIds = [gid];
        remote.pulls[gid] = GroupPull(
          expenses: [
            serverExpense('e1', 1000, at: DateTime.utc(2026, 6, 1, 13)),
          ],
          shares: [serverShare('e1', me, 500), serverShare('e1', a, 500)],
        );
        await sync.pullAll();
        expect(remote.lastSince, isNull); // first pull is a full one
        expect(
          (await db.lastPulledAt(gid))!.toUtc(),
          DateTime.utc(2026, 6, 1, 13),
        );

        await sync.pullAll();
        expect(remote.lastSince!.toUtc(), DateTime.utc(2026, 6, 1, 12, 59, 55));
      },
    );

    test('pulling the same rows twice is idempotent', () async {
      remote.groupIds = [gid];
      remote.pulls[gid] = GroupPull(
        expenses: [serverExpense('e1', 1000)],
        shares: [serverShare('e1', me, 500), serverShare('e1', a, 500)],
      );
      await sync.pullAll();
      await sync.pullAll();
      expect(await db.select(db.groupExpenses).get(), hasLength(1));
      expect(await db.select(db.expenseShares).get(), hasLength(2));
      expect(await mirrors(), hasLength(1));
    });

    test('a realtime event triggers a re-pull', () async {
      remote.groupIds = [gid];
      final close = sync.openGroup(gid);
      remote.pulls[gid] = GroupPull(
        expenses: [serverExpense('e1', 1000)],
        shares: [serverShare('e1', me, 500), serverShare('e1', a, 500)],
      );
      remote.onChange!();
      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(await db.select(db.groupExpenses).get(), hasLength(1));
      close();
      expect(remote.onChange, isNull);
    });
  });

  test(
    'joinGroup applies the payload, learns my member id and pulls',
    () async {
      final other = 'g-other';
      remote.handlers['join_group'] = (p) => {
        'group': {
          'id': other,
          'name': 'Flat',
          'currency': 'INR',
          'join_code': 'ZZZ999',
          'simplify_debts': false,
          'created_by': 'u9',
          'updated_at': iso(clock),
          'deleted_at': null,
        },
        'members': [
          {
            'id': p['p_member_id'],
            'group_id': other,
            'user_id': 'u1',
            'display_name': 'Me',
            'role': 'member',
            'updated_at': iso(clock),
            'left_at': null,
          },
        ],
        'placeholders': <dynamic>[],
      };
      final id = await sync.joinGroup('zzz999');
      expect(id, other);
      final g = await db.groupById(other);
      expect(g!.joinCode, 'ZZZ999');
      expect(g.myMemberId, remote.params.single['p_member_id']);
      expect(remote.params.single['p_code'], 'zzz999');
    },
  );

  test('joinGroup returns null for an unknown code', () async {
    expect(await sync.joinGroup('nope'), isNull);
  });
}
