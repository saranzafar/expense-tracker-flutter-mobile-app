import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xpense_traker/features/account/data/account_repo.dart';
import 'package:xpense_traker/features/backup/data/google_auth.dart';

/// Only the calls AccountRepo makes are implemented; anything else is a test
/// bug and fails loudly through noSuchMethod.
class FakeAuth implements GoTrueClient {
  final calls = <String>[];
  Object? sendError;
  Object? verifyError;
  bool verifyReturnsSession = true;
  String? lastEmail;
  String? lastToken;
  bool signedOut = false;
  Object? signOutError;
  Session? session = Session(accessToken: 'a', tokenType: 'bearer', user: user('u1'));

  @override
  Session? get currentSession => session;

  static User user(String id) => User(
        id: id,
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );

  @override
  Future<void> signInWithOtp({
    String? email,
    String? phone,
    String? emailRedirectTo,
    bool? shouldCreateUser,
    Map<String, dynamic>? data,
    String? captchaToken,
    OtpChannel channel = OtpChannel.sms,
  }) async {
    calls.add('send:$email');
    lastEmail = email;
    if (sendError != null) throw sendError!;
  }

  @override
  Future<AuthResponse> verifyOTP({
    String? email,
    String? phone,
    String? token,
    required OtpType type,
    String? redirectTo,
    String? captchaToken,
    String? tokenHash,
  }) async {
    calls.add('verify:$email:$token:${type.name}');
    lastToken = token;
    if (verifyError != null) throw verifyError!;
    if (!verifyReturnsSession) return AuthResponse();
    return AuthResponse(
      user: user('u1'),
      session: Session(
          accessToken: 'a', tokenType: 'bearer', user: user('u1')),
    );
  }

  @override
  Future<void> signOut({SignOutScope scope = SignOutScope.local}) async {
    calls.add('signOut');
    // gotrue removes the local session before the logout request.
    session = null;
    signedOut = true;
    if (signOutError != null) throw signOutError!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class FakeProfiles implements ProfileStore {
  final created = <(String, String)>[];
  bool fail = false;

  @override
  Future<void> createIfMissing(
      {required String userId, required String displayName}) async {
    if (fail) throw StateError('table missing');
    created.add((userId, displayName));
  }
}

class FakeDeleter implements AccountDeleter {
  Object? error;
  int calls = 0;

  @override
  Future<void> deleteMyAccount() async {
    calls++;
    if (error != null) throw error!;
  }
}

class _NoGoogle extends GoogleIdentity {
  _NoGoogle() : super();
  @override
  Future<void> ensureInitialized() async {}
}

void main() {
  late FakeAuth auth;
  late FakeProfiles profiles;
  late AccountRepo repo;

  setUp(() {
    auth = FakeAuth();
    profiles = FakeProfiles();
    repo = AccountRepo(auth: auth, profiles: profiles, google: _NoGoogle());
  });

  group('send', () {
    test('normalizes the email and requests a code', () async {
      await repo.sendEmailCode('  Ada@Example.COM ');
      expect(auth.calls, ['send:ada@example.com']);
    });

    test('rejects a malformed email without a network call', () async {
      await expectLater(
          repo.sendEmailCode('nope'), throwsA(isA<AccountException>()));
      expect(auth.calls, isEmpty);
    });

    test('maps the rate limit to a readable message', () async {
      auth.sendError = const AuthException('x',
          statusCode: '429', code: 'over_email_send_rate_limit');
      await expectLater(
        repo.sendEmailCode('a@b.co'),
        throwsA(isA<AccountException>()
            .having((e) => e.message, 'message', contains('Too many'))),
      );
    });

    test('maps offline errors to a network message', () async {
      auth.sendError = const SocketException('down');
      await expectLater(
        repo.sendEmailCode('a@b.co'),
        throwsA(isA<AccountException>()
            .having((e) => e.message, 'message', contains('Network'))),
      );
    });
  });

  group('verify', () {
    test('a good code verifies as an email OTP and creates the profile',
        () async {
      await repo.sendEmailCode('ada.lovelace@example.com');
      await repo.verifyEmailCode('ada.lovelace@example.com', '123456');
      expect(auth.calls.last,
          'verify:ada.lovelace@example.com:123456:email');
      // No Google name for email sign-in, so the local part is used.
      expect(profiles.created, [('u1', 'ada.lovelace')]);
    });

    test('rejects anything but six digits before calling the server',
        () async {
      for (final bad in ['12345', '1234567', '12a456', '']) {
        await expectLater(repo.verifyEmailCode('a@b.co', bad),
            throwsA(isA<AccountException>()));
      }
      expect(auth.calls, isEmpty);
    });

    test('an expired code surfaces a request-a-new-one message', () async {
      auth.verifyError =
          const AuthException('Token has expired', code: 'otp_expired');
      await expectLater(
        repo.verifyEmailCode('a@b.co', '123456'),
        throwsA(isA<AccountException>()
            .having((e) => e.message, 'message', contains('expired'))),
      );
      expect(profiles.created, isEmpty);
    });

    test('a response without a session is a failure', () async {
      auth.verifyReturnsSession = false;
      await expectLater(repo.verifyEmailCode('a@b.co', '123456'),
          throwsA(isA<AccountException>()));
    });

    test('a failing profiles write does not fail the sign-in', () async {
      profiles.fail = true;
      await repo.verifyEmailCode('a@b.co', '123456');
      expect(auth.calls, contains('verify:a@b.co:123456:email'));
    });

    test('can retry after a failure: the repo holds no stale state', () async {
      auth.verifyError = const AuthException('invalid');
      await expectLater(repo.verifyEmailCode('a@b.co', '000000'),
          throwsA(isA<AccountException>()));
      auth.verifyError = null;
      await repo.verifyEmailCode('a@b.co', '123456');
      expect(profiles.created.length, 1);
    });
  });

  test('signOut ends the Supabase session only', () async {
    await repo.signOut();
    expect(auth.signedOut, isTrue);
  });

  test('an offline sign-out succeeds: the local session is already gone',
      () async {
    auth.signOutError = AuthRetryableFetchException();
    await repo.signOut();
    expect(auth.currentSession, isNull);

    auth
      ..session = Session(accessToken: 'a', tokenType: 'bearer', user: FakeAuth.user('u1'))
      ..signOutError = const SocketException('offline');
    await repo.signOut();
    expect(auth.currentSession, isNull);
  });

  test('a sign-out that fails with the session still held is an error',
      () async {
    auth.signOutError = const AuthApiException('boom', statusCode: '500');
    await expectLater(repo.signOut(), throwsA(isA<AccountException>()));
  });

  group('deleteAccount', () {
    AccountRepo withDeleter(FakeDeleter d) => AccountRepo(
        auth: auth, profiles: profiles, google: _NoGoogle(), deleter: d);

    test('deletes server-side, then ends the session locally', () async {
      final d = FakeDeleter();
      await withDeleter(d).deleteAccount();
      expect(d.calls, 1);
      expect(auth.signedOut, isTrue);
    });

    test('a failed delete keeps the session and surfaces a message',
        () async {
      final d = FakeDeleter()
        ..error = const FunctionException(status: 500, details: 'boom');
      await expectLater(
          withDeleter(d).deleteAccount(), throwsA(isA<AccountException>()));
      expect(auth.signedOut, isFalse);
    });

    test('an expired session asks the user to sign in again', () async {
      final d = FakeDeleter()
        ..error = const FunctionException(status: 401, details: 'jwt');
      await expectLater(
        withDeleter(d).deleteAccount(),
        throwsA(isA<AccountException>()
            .having((e) => e.message, 'message', contains('Sign in again'))),
      );
    });

    test('without a deleter it refuses', () async {
      await expectLater(
          repo.deleteAccount(), throwsA(isA<AccountException>()));
    });
  });
}
