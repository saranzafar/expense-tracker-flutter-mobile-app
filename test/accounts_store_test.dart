import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/icons.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/features/account/data/account_providers.dart';
import 'package:xpense_traker/features/account/ui/account_tile.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xpense_traker/features/account/data/account_repo.dart';
import 'package:xpense_traker/features/account/data/accounts_repo.dart';

class FakeSecureStorage implements SecureKeyValue {
  final data = <String, String>{};
  int writes = 0;

  /// Reads throw while true, like a Keystore key that no longer matches.
  bool throwOnRead = false;
  int deletes = 0;
  @override
  Future<String?> read(String key) async {
    if (throwOnRead) throw StateError('Could not decrypt key');
    return data[key];
  }
  @override
  Future<void> write(String key, String value) async {
    writes++;
    data[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    deletes++;
    data.remove(key);
  }
}

User _user(String id, String email, {String provider = 'email', String? name}) =>
    User(
      id: id,
      appMetadata: {'provider': provider},
      userMetadata: {'full_name': ?name},
      aud: 'authenticated',
      email: email,
      createdAt: '2026-01-01T00:00:00Z',
    );

/// A tiny GoTrue: refresh tokens rotate on every use and a used or unknown
/// token is rejected. Failure handling mirrors gotrue 2.27: a rejected token
/// drops the current session, a network error leaves it alone.
class FakeAuth implements GoTrueClient {
  final _users = <String, User>{};
  final _valid = <String, String>{}; // refresh token → user id
  var _n = 0;
  Session? _current;
  bool offline = false;
  final calls = <String>[];

  /// Runs after a token is rejected (and the session dropped), so a test can
  /// take the network down before the restore that follows.
  void Function()? onReject;

  void addUser(User u) => _users[u.id] = u;

  /// Signs [userId] in as a fresh sign-in would and returns the session.
  Session signIn(String userId) => _current = _issue(userId);

  Session _issue(String userId) {
    final token = 'rt-$userId-${_n++}';
    _valid[token] = userId;
    return Session(
      accessToken: 'at',
      tokenType: 'bearer',
      refreshToken: token,
      user: _users[userId]!,
    );
  }

  /// Server-side revocation, e.g. the session expired.
  void revokeAllFor(String userId) =>
      _valid.removeWhere((_, uid) => uid == userId);

  @override
  Session? get currentSession => _current;

  @override
  Future<AuthResponse> setSession(String refreshToken,
      {String? accessToken}) async {
    calls.add('setSession:$refreshToken');
    if (offline) throw AuthRetryableFetchException();
    final uid = _valid.remove(refreshToken);
    if (uid == null) {
      _current = null;
      onReject?.call();
      throw const AuthApiException('Invalid Refresh Token',
          statusCode: '400', code: 'refresh_token_not_found');
    }
    _current = _issue(uid);
    return AuthResponse(session: _current, user: _current!.user);
  }

  @override
  Future<void> signOut({SignOutScope scope = SignOutScope.local}) async {
    calls.add('signOut');
    final s = _current;
    if (s != null) _valid.remove(s.refreshToken);
    _current = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

void main() {
  late FakeSecureStorage storage;
  late FakeAuth auth;
  late AccountsRepo repo;

  /// What authSessionProvider does on each event.
  Future<void> event(AuthChangeEvent e, {SignOutReason? reason}) =>
      repo.onAuthEvent(e, auth.currentSession, reason: reason);

  Future<void> signIn(String id) async {
    auth.signIn(id);
    await event(AuthChangeEvent.signedIn);
  }

  setUp(() {
    storage = FakeSecureStorage();
    auth = FakeAuth()
      ..addUser(_user('ada', 'ada@example.com',
          provider: 'google', name: 'Ada Lovelace'))
      ..addUser(_user('bob', 'bob@example.com'));
    repo = AccountsRepo(storage: storage, auth: auth);
  });

  group('add', () {
    test('a sign-in is remembered with its profile and refresh token',
        () async {
      await signIn('ada');
      final s = await repo.load();
      expect(s.activeUserId, 'ada');
      final a = s.byId('ada')!;
      expect(a.email, 'ada@example.com');
      expect(a.displayName, 'Ada Lovelace');
      expect(a.provider, 'google');
      expect(a.refreshToken, auth.currentSession!.refreshToken);
      expect(a.needsReauth, isFalse);
    });

    test('email sign-in falls back to the local part for the name', () async {
      await signIn('bob');
      expect(repo.state.byId('bob')!.displayName, 'bob');
      expect(repo.state.byId('bob')!.provider, 'email');
    });

    test('adding a second account keeps the first, newest is active',
        () async {
      await signIn('ada');
      await signIn('bob');
      expect(repo.state.accounts.map((a) => a.userId), ['ada', 'bob']);
      expect(repo.state.activeUserId, 'bob');
    });

    test('persists to secure storage and reloads', () async {
      await signIn('ada');
      await signIn('bob');
      final raw = jsonDecode(storage.data[AccountsRepo.storageKey]!) as Map;
      expect(raw['active'], 'bob');
      final again = AccountsRepo(storage: storage, auth: auth);
      final s = await again.load();
      expect(s, repo.state);
    });

    test('a token refresh rotates the stored token', () async {
      await signIn('ada');
      final before = repo.state.byId('ada')!.refreshToken;
      await auth.setSession(before); // what auto-refresh does
      await event(AuthChangeEvent.tokenRefreshed);
      expect(repo.state.byId('ada')!.refreshToken,
          isNot(before));
      expect(repo.state.byId('ada')!.refreshToken,
          auth.currentSession!.refreshToken);
    });

    test('an unreadable store starts empty instead of throwing', () async {
      storage.data[AccountsRepo.storageKey] = '{not json';
      expect((await repo.load()).accounts, isEmpty);
    });
  });

  group('undecryptable store', () {
    test('a read that throws is empty, clears the key, and saves again',
        () async {
      storage.data[AccountsRepo.storageKey] = 'ciphertext-from-another-keystore';
      storage.throwOnRead = true;
      expect((await repo.load()).accounts, isEmpty);
      expect(storage.deletes, 1);
      expect(storage.data.containsKey(AccountsRepo.storageKey), isFalse);

      storage.throwOnRead = false;
      await signIn('ada'); // the live session re-adds itself
      expect(repo.state.byId('ada'), isNotNull);
      final raw = jsonDecode(storage.data[AccountsRepo.storageKey]!) as Map;
      expect(raw['active'], 'ada');
    });

    test('garbage that is not a map is cleared too', () async {
      storage.data[AccountsRepo.storageKey] = '[1,2]';
      expect((await repo.load()).accounts, isEmpty);
      expect(storage.data.containsKey(AccountsRepo.storageKey), isFalse);
    });

    test('the current account is rewritten even when nothing else changed',
        () async {
      storage.throwOnRead = true;
      await signIn('bob');
      expect(repo.state.activeUserId, 'bob');
      expect(storage.data[AccountsRepo.storageKey], isNotNull);
    });
  });

  group('switch', () {
    test('switches with setSession and keeps both tokens current', () async {
      await signIn('ada');
      await signIn('bob');
      final bobToken = auth.currentSession!.refreshToken!;

      final a = await repo.switchTo('ada');
      expect(a.userId, 'ada');
      expect(auth.currentSession!.user.id, 'ada');
      expect(repo.state.activeUserId, 'ada');
      expect(repo.state.byId('ada')!.refreshToken,
          auth.currentSession!.refreshToken);
      // The outgoing account's token is untouched and still works.
      expect(repo.state.byId('bob')!.refreshToken, bobToken);

      await repo.switchTo('bob');
      expect(auth.currentSession!.user.id, 'bob');
      await repo.switchTo('ada');
      expect(auth.currentSession!.user.id, 'ada');
    });

    test('switching to the active account is a no-op', () async {
      await signIn('ada');
      auth.calls.clear();
      await repo.switchTo('ada');
      expect(auth.calls, isEmpty);
    });

    test('a late event from the previous account does not steal active',
        () async {
      await signIn('ada');
      final stale = auth.currentSession!;
      await signIn('bob');
      await repo.switchTo('ada');
      await repo.switchTo('bob');
      // An Ada event delivered after the switch.
      await repo.onAuthEvent(AuthChangeEvent.tokenRefreshed, stale);
      expect(repo.state.activeUserId, 'bob');
      expect(repo.state.byId('ada')!.refreshToken, isNot(stale.refreshToken));
    });

    test('offline: fails with a network message and changes nothing',
        () async {
      await signIn('ada');
      await signIn('bob');
      final before = repo.state;
      auth.offline = true;
      await expectLater(
        repo.switchTo('ada'),
        throwsA(isA<AccountException>()
            .having((e) => e.message, 'message', contains('Network'))),
      );
      expect(auth.currentSession!.user.id, 'bob');
      expect(repo.state, before);
    });
  });

  group('refresh failure', () {
    test('a network failure while restoring keeps the previous account '
        'switchable', () async {
      await signIn('ada');
      await signIn('bob');
      auth.revokeAllFor('ada');
      auth.onReject = () => auth.offline = true;

      await expectLater(
          repo.switchTo('ada'), throwsA(isA<AccountException>()));
      expect(auth.currentSession, isNull);
      expect(repo.state.activeUserId, isNull);
      expect(repo.state.byId('bob')!.needsReauth, isFalse);

      // Back online, a tap on Bob gets him back without a sign-in.
      auth
        ..offline = false
        ..onReject = null;
      await repo.switchTo('bob');
      expect(repo.state.activeUserId, 'bob');
    });

    test('a rejected token marks the target "sign in again" and restores '
        'the previous account', () async {
      await signIn('ada');
      await signIn('bob');
      auth.revokeAllFor('ada');

      await expectLater(
        repo.switchTo('ada'),
        throwsA(isA<AccountException>()
            .having((e) => e.message, 'message', contains('Sign in again'))),
      );
      expect(repo.state.byId('ada')!.needsReauth, isTrue);
      // gotrue dropped Bob's session on the failed refresh; it was put back.
      expect(auth.currentSession!.user.id, 'bob');
      expect(repo.state.activeUserId, 'bob');

      // The signedOut that gotrue emitted arrives late and is ignored.
      await repo.onAuthEvent(AuthChangeEvent.signedOut, null,
          reason: SignOutReason.sessionExpired);
      expect(repo.state.activeUserId, 'bob');
      expect(repo.state.byId('bob')!.needsReauth, isFalse);

      // And a "sign in again" account refuses to switch without a network call.
      auth.calls.clear();
      await expectLater(
          repo.switchTo('ada'), throwsA(isA<AccountException>()));
      expect(auth.calls, isEmpty);
    });

    test('the live session expiring marks it "sign in again"', () async {
      await signIn('ada');
      // gotrue drops the session when an auto-refresh is rejected.
      await auth.signOut();
      await event(AuthChangeEvent.signedOut,
          reason: SignOutReason.sessionExpired);
      expect(repo.state.activeUserId, isNull);
      expect(repo.state.byId('ada')!.needsReauth, isTrue);
    });

    test('signing in again clears the flag', () async {
      await signIn('ada');
      await auth.signOut();
      await event(AuthChangeEvent.signedOut,
          reason: SignOutReason.sessionExpired);
      await signIn('ada');
      expect(repo.state.byId('ada')!.needsReauth, isFalse);
      expect(repo.state.activeUserId, 'ada');
      expect(repo.state.accounts, hasLength(1));
    });
  });

  group('remove', () {
    test('sign out removes the current account only', () async {
      await signIn('ada');
      await signIn('bob');
      await repo.signOutCurrent(auth.signOut);
      expect(repo.state.accounts.map((a) => a.userId), ['ada']);
      expect(repo.state.activeUserId, isNull);
      expect(auth.currentSession, isNull);
      // The user-initiated signedOut event that follows is harmless.
      await event(AuthChangeEvent.signedOut,
          reason: SignOutReason.userInitiated);
      expect(repo.state.byId('ada')!.needsReauth, isFalse);
      // The remaining account can still be switched to.
      await repo.switchTo('ada');
      expect(auth.currentSession!.user.id, 'ada');
    });

    test('a failed sign-out (or delete) keeps the account', () async {
      await signIn('ada');
      await expectLater(
        repo.signOutCurrent(() async =>
            throw const AccountException('Could not delete the account.')),
        throwsA(isA<AccountException>()),
      );
      expect(repo.state.activeUserId, 'ada');
      expect(repo.state.accounts, hasLength(1));
    });

    test('a user sign-out from elsewhere also forgets the account', () async {
      await signIn('ada');
      await auth.signOut();
      await event(AuthChangeEvent.signedOut,
          reason: SignOutReason.userInitiated);
      expect(repo.state.accounts, isEmpty);
    });

    test('forget removes a signed-out account, never the active one',
        () async {
      await signIn('ada');
      await signIn('bob');
      await expectLater(repo.forget('bob'), throwsA(isA<AccountException>()));
      await repo.forget('ada');
      expect(repo.state.accounts.map((a) => a.userId), ['bob']);
    });
  });

  group('AccountTile', () {
    Future<void> pump(WidgetTester t, AccountsState s, Session? live) async {
      await t.pumpWidget(ProviderScope(
        overrides: [
          supabaseEnabledProvider.overrideWithValue(true),
          authSessionProvider.overrideWith((ref) => Stream.value(live)),
          rememberedAccountsProvider.overrideWith((ref) => Stream.value(s)),
          accountsRepoProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: AccountTile()),
        ),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('lists remembered accounts, ticks the active one, offers '
        'Add account', (t) async {
      await t.runAsync(() async {
        await signIn('ada');
        await signIn('bob');
      });
      final s = AccountsState(accounts: [
        repo.state.byId('ada')!.copyWith(needsReauth: true),
        repo.state.byId('bob')!,
      ], activeUserId: 'bob');
      await pump(t, s, auth.currentSession);
      expect(find.text('Ada Lovelace'), findsOneWidget);
      expect(find.text('Sign in again'), findsOneWidget);
      expect(find.text('bob@example.com'), findsOneWidget);
      expect(find.byIcon(AppIcons.check), findsOneWidget);
      expect(find.text('Add account'), findsOneWidget);
    });

    testWidgets('nothing remembered and signed out is the plain Sign in row',
        (t) async {
      await pump(t, AccountsState.empty, null);
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Add account'), findsNothing);
    });
  });
}
