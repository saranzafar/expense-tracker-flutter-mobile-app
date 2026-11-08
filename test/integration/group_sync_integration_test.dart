// End-to-end proof that drain + pull work against the real local Supabase
// stack (supabase/README.md). Skipped unless the defines are passed, so the
// default `flutter test` stays offline:
//
//   flutter test test/integration/group_sync_integration_test.dart \
//     --dart-define=SUPABASE_URL=http://127.0.0.1:54321 \
//     --dart-define=SUPABASE_ANON_KEY=<anon key from `supabase status`>
//
// Two real users are signed up with email + password (the local stack
// auto-confirms). No server SQL is touched.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/features/groups/data/group_remote.dart';
import 'package:xpense_traker/features/groups/data/group_sync.dart';

const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_ANON_KEY');

class _Device {
  _Device(this.client, this.db, this.sync);
  final SupabaseClient client;
  final AppDatabase db;
  final GroupSyncService sync;
  String get userId => client.auth.currentUser!.id;

  static Future<_Device> signUp(String name) async {
    final client = SupabaseClient(
      _url,
      _key,
      authOptions: const AuthClientOptions(authFlowType: AuthFlowType.implicit),
    );
    final stamp = DateTime.now().microsecondsSinceEpoch;
    await client.auth.signUp(
      email: '$name-$stamp@example.test',
      password: 'pw-$stamp-xyz',
      data: {'full_name': name},
    );
    expect(client.auth.currentUser, isNotNull,
        reason: 'local stack should auto-confirm email sign-ups');
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final sync = GroupSyncService(
      db: db,
      remote: SupabaseGroupRemote(client),
      currentUserId: () => client.auth.currentUser?.id,
    );
    return _Device(client, db, sync);
  }

  Future<String> myMember(String gid) async =>
      (await db.groupById(gid))!.myMemberId!;

  Future<List<RecordRow>> mirrors() => (db.select(db.records)
        ..where((r) => r.groupExpenseId.isNotNull()))
      .get();
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true; // two devices
  final skip = (_url.isEmpty || _key.isEmpty)
      ? 'pass --dart-define=SUPABASE_URL and SUPABASE_ANON_KEY'
      : false;

  test('two users: create, join, add, pull, delete over the real stack',
      () async {
    final a = await _Device.signUp('alice');
    final b = await _Device.signUp('bob');
    addTearDown(() async {
      await a.db.close();
      await b.db.close();
    });

    // A creates a group offline-first, then the outbox drains.
    final gid = await a.db.createGroupLocal(
      name: 'Integration trip',
      currency: 'INR',
      ownerUserId: a.userId,
      ownerDisplayName: 'alice',
      placeholderNames: ['Carol'],
    );
    expect(await a.sync.drain(), 1);
    final code = (await a.db.groupById(gid))!.joinCode;
    expect(code, isNotNull, reason: 'server-made join code comes back');

    // B joins by code and gets the group, members and (empty) history.
    expect(await b.sync.joinGroup(code!), gid);
    expect((await b.db.groupById(gid))!.myMemberId, isNotNull);
    expect(await b.db.select(b.db.groupMembers).get(), hasLength(3));

    // A learns about B, then adds a 900 expense split three ways. A fresh id
    // per run: the stack is not reset between runs, and reusing an id that
    // already lives in an older group is (correctly) refused as a cross-group
    // move.
    final expenseId = const Uuid().v4();
    await a.sync.pull(gid);
    final aMe = await a.myMember(gid);
    final bMe = await b.myMember(gid);
    final carol = (await a.db.select(a.db.groupMembers).get())
        .firstWhere((m) => m.displayName == 'Carol')
        .id;
    await a.db.saveGroupExpense(
      expense: GroupExpensesCompanion.insert(
        id: expenseId,
        groupId: gid,
        paidByMemberId: aMe,
        amountMinor: 900,
        description: const Value('Dinner'),
        occurredAt: DateTime.now(),
        splitMode: 'equal',
        createdByMemberId: aMe,
        updatedByMemberId: aMe,
      ),
      shares: {aMe: 300, carol: 300, bMe: 300},
      myMemberId: aMe,
    );
    expect((await a.mirrors()).single.amountMinor, 300);
    expect(await a.sync.drain(), 1);
    expect(await a.db.sendableOps(), isEmpty);

    // The server row is exactly what A wrote.
    final serverRow = await a.client
        .from('group_expenses')
        .select()
        .eq('id', expenseId)
        .single();
    expect(serverRow['amount_minor'], 900);

    // B pulls: the expense arrives and B's own mirror is created.
    await b.sync.pull(gid);
    expect(await b.db.watchGroupExpenses(gid).first, hasLength(1));
    expect((await b.mirrors()).single.amountMinor, 300);

    // B adds a 600 expense paid by B, split with A. A pulls it back.
    final taxiId = const Uuid().v4();
    await b.db.saveGroupExpense(
      expense: GroupExpensesCompanion.insert(
        id: taxiId,
        groupId: gid,
        paidByMemberId: bMe,
        amountMinor: 600,
        description: const Value('Taxi'),
        occurredAt: DateTime.now(),
        splitMode: 'equal',
        createdByMemberId: bMe,
        updatedByMemberId: bMe,
      ),
      shares: {aMe: 300, bMe: 300},
      myMemberId: bMe,
    );
    expect(await b.sync.drain(), 1);
    await a.sync.pull(gid);
    final aMirrors = await a.mirrors();
    expect(aMirrors, hasLength(2));
    expect(aMirrors.map((r) => r.amountMinor), everyElement(300));

    // Re-pulling with the overlap window changes nothing.
    await a.sync.pull(gid);
    expect(await a.mirrors(), hasLength(2));

    // A deletes the dinner; B sees the tombstone and loses that mirror.
    await a.db.deleteGroupExpense(expenseId);
    expect(await a.sync.drain(), 1);
    await b.sync.pull(gid);
    final bMirrors = await b.mirrors();
    expect(bMirrors.map((r) => r.groupExpenseId),
        [taxiId]);

    // Balances agree on both devices: B paid 600, owes 300 -> A owes B 300.
    final aPos = await a.db.watchGroupPositions(currencyCode: 'INR').first;
    final bPos = await b.db.watchGroupPositions(currencyCode: 'INR').first;
    expect(aPos[gid], -300);
    expect(bPos[gid], 300);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));
}
