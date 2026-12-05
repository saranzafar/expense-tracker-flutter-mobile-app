// End-to-end proof that AccountsRepo switches between two real accounts on
// one Supabase client, against the local stack (supabase/README.md). Skipped
// unless the defines are passed, so the default `flutter test` stays offline:
//
//   flutter test test/integration/account_switch_integration_test.dart \
//     --dart-define=SUPABASE_URL=http://127.0.0.1:54321 \
//     --dart-define=SUPABASE_ANON_KEY=<anon key from `supabase status`>
//
// env/dev.json points at the Android emulator (10.0.2.2), which the host
// can't reach; pass the same key with the 127.0.0.1 URL.
//
// Users are signed up with email + password on throwaway clients (the local
// stack auto-confirms), then signed in on the one client the repo watches,
// the way "+ Add account" signs a second account in over the first.
import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/features/account/data/account_repo.dart';
import 'package:xpense_traker/features/account/data/accounts_repo.dart';
import 'package:xpense_traker/features/groups/data/group_remote.dart';
import 'package:xpense_traker/features/groups/data/group_sync.dart';

const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_ANON_KEY');

class _MemoryStorage implements SecureKeyValue {
  final data = <String, String>{};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
  @override
  Future<void> delete(String key) async => data.remove(key);
}

SupabaseClient _client() => SupabaseClient(
  _url,
  _key,
  authOptions: const AuthClientOptions(authFlowType: AuthFlowType.implicit),
);

class _Creds {
  const _Creds(this.email, this.password, this.userId);
  final String email;
  final String password;
  final String userId;
}

/// Creates a confirmed user on a throwaway client, so its sign-up session
/// never touches the client under test.
Future<_Creds> _newUser(String name) async {
  final c = _client();
  try {
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final email = '$name-$stamp@example.test';
    final password = 'pw-$stamp-xyz';
    final res = await c.auth.signUp(
      email: email,
      password: password,
      data: {'full_name': name},
    );
    expect(
      res.user,
      isNotNull,
      reason: 'local stack should auto-confirm email sign-ups',
    );
    return _Creds(email, password, res.user!.id);
  } finally {
    await c.dispose();
  }
}

/// The app's wiring from `authSessionProvider`: every auth event, in order,
/// into the repo.
class _Device {
  _Device() {
    _sub = client.auth.onAuthStateChange.listen(
      (e) => accounts.onAuthEvent(e.event, e.session, reason: e.signOutReason),
      onError: (_) {}, // a rejected refresh also surfaces as a stream error
    );
    sync = GroupSyncService(
      db: db,
      remote: SupabaseGroupRemote(client),
      currentUserId: () => client.auth.currentUser?.id,
    );
  }

  final client = _client();
  final storage = _MemoryStorage();
  late final accounts = AccountsRepo(storage: storage, auth: client.auth);
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  late final GroupSyncService sync;
  late final StreamSubscription<AuthState> _sub;

  String? get sessionUser => client.auth.currentSession?.user.id;

  /// Waits until every auth event delivered so far has gone through the
  /// repo's lock. `forget` of an unknown id is a no-op that queues behind it.
  Future<void> settle() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await accounts.forget('__settle__');
  }

  Future<void> signIn(_Creds c) async {
    await client.auth.signInWithPassword(email: c.email, password: c.password);
    await settle();
  }

  String storedToken(String userId) =>
      accounts.state.byId(userId)!.refreshToken;

  /// What is actually in secure storage, not the in-memory copy.
  Map<String, Object?> persisted() =>
      jsonDecode(storage.data[AccountsRepo.storageKey]!)
          as Map<String, Object?>;

  Future<void> dispose() async {
    await _sub.cancel();
    accounts.dispose();
    await db.close();
    await client.dispose();
  }
}

void main() {
  final skip = (_url.isEmpty || _key.isEmpty)
      ? 'pass --dart-define=SUPABASE_URL and SUPABASE_ANON_KEY'
      : false;

  late _Creds a;
  late _Creds b;
  late _Device d;

  setUp(() async {
    a = await _newUser('alice');
    b = await _newUser('bob');
    d = _Device();
    addTearDown(d.dispose);
    // Sign in A, then add B over it: B becomes active, A stays remembered.
    await d.signIn(a);
    expect(d.accounts.state.activeUserId, a.userId);
    await d.signIn(b);
    expect(d.sessionUser, b.userId);
    expect(d.accounts.state.activeUserId, b.userId);
    expect(d.accounts.state.accounts.map((x) => x.userId), [
      a.userId,
      b.userId,
    ]);
  });

  test(
    'switching back to A restores its session; B\'s ops stay parked',
    () async {
      // B queues a group create, offline-first.
      final gid = await d.db.createGroupLocal(
        name: 'Switch test',
        currency: 'INR',
        ownerUserId: b.userId,
        ownerDisplayName: 'bob',
        placeholderNames: const [],
      );
      expect(await d.db.sendableOpsFor(b.userId), hasLength(1));

      final switched = await d.accounts.switchTo(a.userId);
      await d.settle();
      expect(switched.userId, a.userId);
      expect(d.sessionUser, a.userId);
      expect(d.accounts.state.activeUserId, a.userId);
      // The server agrees on who this is, not just the cached session.
      expect((await d.client.auth.getUser()).user!.id, a.userId);

      // Under A nothing of B's is sendable, and a drain sends nothing.
      expect(await d.db.sendableOpsFor(a.userId), isEmpty);
      expect(await d.sync.drain(force: true), 0);
      final parked = await d.db.select(d.db.pendingOps).get();
      expect(parked.single.userId, b.userId);
      expect(
        parked.single.lastError,
        isNull,
        reason: 'parked by owner, not failed',
      );
      final seenByA = await d.client.from('groups').select('id').eq('id', gid);
      expect(seenByA, isEmpty, reason: 'the group was never created as A');

      // Back to B: the same op drains under its own identity.
      await d.accounts.switchTo(b.userId);
      await d.settle();
      expect(d.sessionUser, b.userId);
      expect(await d.sync.drain(force: true), 1);
      expect(await d.db.select(d.db.pendingOps).get(), isEmpty);
      final row = await d.client
          .from('groups')
          .select('id')
          .eq('id', gid)
          .single();
      expect(row['id'], gid);
    },
    skip: skip,
  );

  test(
    'rotation keeps every stored token usable across repeated switches',
    () async {
      final aFirst = d.storedToken(a.userId);
      final bFirst = d.storedToken(b.userId);

      // B -> A -> B -> A: each switch spends the stored token and must keep
      // the rotated one, or the next switch would replay a used token.
      await d.accounts.switchTo(a.userId);
      await d.settle();
      final aSecond = d.storedToken(a.userId);
      expect(aSecond, isNot(aFirst), reason: 'refresh rotated A\'s token');
      expect(aSecond, d.client.auth.currentSession!.refreshToken);

      await d.accounts.switchTo(b.userId);
      await d.settle();
      expect(d.sessionUser, b.userId);
      expect(d.storedToken(b.userId), isNot(bFirst));
      expect(
        d.storedToken(a.userId),
        aSecond,
        reason: 'switching away keeps A\'s newest token',
      );

      await d.accounts.switchTo(a.userId);
      await d.settle();
      expect(d.sessionUser, a.userId);
      expect(d.storedToken(a.userId), isNot(aSecond));
      expect(d.accounts.state.accounts.any((x) => x.needsReauth), isFalse);

      // Secure storage holds the same newest tokens as memory.
      final saved = d.persisted();
      expect(saved['active'], a.userId);
      final byId = {
        for (final j in saved['accounts']! as List)
          (j as Map)['userId']: j['refreshToken'],
      };
      expect(byId[a.userId], d.storedToken(a.userId));
      expect(byId[b.userId], d.storedToken(b.userId));

      // And B's stored token still works after all that.
      await d.accounts.switchTo(b.userId);
      expect(d.sessionUser, b.userId);
    },
    skip: skip,
  );

  test(
    'a revoked token marks the account needsReauth and keeps B signed in',
    () async {
      // Revoke every A session server-side from another device.
      final other = _client();
      await other.auth.signInWithPassword(email: a.email, password: a.password);
      await other.auth.signOut(scope: SignOutScope.global);
      await other.dispose();

      await expectLater(
        d.accounts.switchTo(a.userId),
        throwsA(isA<AccountException>()),
      );
      await d.settle();
      expect(d.accounts.state.byId(a.userId)!.needsReauth, isTrue);
      expect(d.sessionUser, b.userId, reason: 'B is put back');
      expect(d.accounts.state.activeUserId, b.userId);
      expect((await d.client.auth.getUser()).user!.id, b.userId);
      final saved = (d.persisted()['accounts']! as List).cast<Map>().firstWhere(
        (j) => j['userId'] == a.userId,
      );
      expect(saved['needsReauth'], isTrue);

      // A second attempt refuses locally, without spending anything.
      await expectLater(
        d.accounts.switchTo(a.userId),
        throwsA(isA<AccountException>()),
      );
      expect(d.sessionUser, b.userId);
    },
    skip: skip,
  );
}
