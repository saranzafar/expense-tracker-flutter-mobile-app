import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart'
    show GoogleSignInException, GoogleSignInExceptionCode;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:xpense_traker/features/account/data/account_repo.dart';
import 'package:xpense_traker/features/backup/data/google_auth.dart';

import 'support/fake_google_platform.dart';

/// Only signInWithIdToken, in the order it happens relative to the Drive grant.
class _Auth implements GoTrueClient {
  _Auth(this.log);
  final List<String> log;
  Object? error;

  @override
  Session? get currentSession => null;

  @override
  Future<AuthResponse> signInWithIdToken({
    required OAuthProvider provider,
    required String idToken,
    String? accessToken,
    String? nonce,
    String? captchaToken,
  }) async {
    log.add('supabase');
    if (error != null) throw error!;
    final user = User(
      id: 'u1',
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
    );
    return AuthResponse(
      user: user,
      session: Session(accessToken: 'a', tokenType: 'bearer', user: user),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _Profiles implements ProfileStore {
  @override
  Future<void> createIfMissing({
    required String userId,
    required String displayName,
  }) async {}
}

void main() {
  late FakeGooglePlatform platform;
  late List<String> log;
  late _Auth auth;
  late AccountRepo repo;

  setUp(() {
    platform = FakeGooglePlatform()..install();
    log = [];
    auth = _Auth(log);
    repo = AccountRepo(
      auth: auth,
      profiles: _Profiles(),
      google: GoogleIdentity(),
    );
  });

  test('plain Google sign-in does not touch Drive', () async {
    String? linked;
    expect(
      await repo.signInWithGoogle(onDriveConnected: (e, n) => linked = e),
      isTrue,
    );
    expect(platform.authorizations, isEmpty);
    expect(linked, isNull);
    expect(log, ['supabase']);
  });

  test('alsoDrive: one gesture, Drive granted before the session is made',
      () async {
    String? linked;
    String? name;
    final ok = await repo.signInWithGoogle(
      alsoDrive: true,
      onDriveConnected: (e, n) {
        log.add('drive');
        linked = e;
        name = n;
      },
    );
    expect(ok, isTrue);
    expect(linked, 'ada@gmail.com');
    expect(name, 'Ada');
    // A silent check first, then the consent prompt.
    expect(platform.authorizations.last.promptIfUnauthorized, isTrue);
    expect(platform.authenticateCalls, 1);
    // The consent happened before the session was created (the Drive callback
    // is reported once Groups is also in).
    expect(log, ['supabase', 'drive']);
    expect(platform.lightweightCalls, 0);
  });

  test('declining the Drive consent still signs in for Groups', () async {
    platform.cancelOnPrompt = true;
    var linked = false;
    final ok = await repo.signInWithGoogle(
      alsoDrive: true,
      onDriveConnected: (e, n) => linked = true,
    );
    expect(ok, isTrue);
    expect(linked, isFalse);
    expect(log, ['supabase']);
  });

  test('a Drive grant that blows up never fails the sign-in', () async {
    platform.authorizeError = PlatformException(code: 'x', message: 'odd');
    var linked = false;
    expect(
      await repo.signInWithGoogle(
        alsoDrive: true,
        onDriveConnected: (e, n) => linked = true,
      ),
      isTrue,
    );
    expect(linked, isFalse);
    expect(log, ['supabase']);
  });

  test('cancelling the account chooser returns false, cleanly', () async {
    platform.authenticateError = const GoogleSignInException(
      code: GoogleSignInExceptionCode.canceled,
    );
    expect(await repo.signInWithGoogle(alsoDrive: true), isFalse);
    expect(log, isEmpty);
    expect(platform.authorizations, isEmpty);
  });

  test('a native crash in the chooser becomes an AccountException', () async {
    platform.authenticateError =
        PlatformException(code: 'channel-error', message: 'NPE');
    await expectLater(
      repo.signInWithGoogle(alsoDrive: true),
      throwsA(isA<AccountException>()),
    );
    expect(log, isEmpty);
  });

  test('a raw PlatformException from Supabase becomes an AccountException',
      () async {
    auth.error = PlatformException(code: 'x', message: 'odd');
    await expectLater(
      repo.signInWithGoogle(),
      throwsA(isA<AccountException>()),
    );
  });
}
