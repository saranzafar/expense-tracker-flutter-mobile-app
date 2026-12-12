import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart'
    show GoogleSignInException, GoogleSignInExceptionCode;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/features/backup/data/backup_prefs.dart';
import 'package:xpense_traker/features/backup/data/google_auth.dart';

import 'support/fake_google_platform.dart';

/// Overrides the prefs notifier with a starting value, like main.dart does.
class _Prefs extends BackupPrefsNotifier {
  _Prefs(this.initial);
  final BackupPrefs initial;
  @override
  BackupPrefs build() => initial;
}

ProviderContainer _container(
  BackupPrefs prefs, {
  GoogleIdentity? identity,
}) {
  final c = ProviderContainer(overrides: [
    backupPrefsProvider.overrideWith(() => _Prefs(prefs)),
    if (identity != null) googleIdentityProvider.overrideWithValue(identity),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  late FakeGooglePlatform platform;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    platform = FakeGooglePlatform()..install();
  });

  group('sign-in never crashes and cancel is clean', () {
    test('cancel returns null', () async {
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
      );
      expect(await GoogleIdentity().signIn(), isNull);
    });

    test('a native PlatformException becomes a readable failure', () async {
      platform.authenticateError =
          PlatformException(code: 'channel-error', message: 'NPE in plugin');
      await expectLater(
        GoogleIdentity().signIn(),
        throwsA(
          isA<GoogleSignInFailure>().having(
            (e) => e.message,
            'message',
            isNot(contains('NPE')),
          ),
        ),
      );
    });

    test('a PlatformException that means cancel returns null', () async {
      platform.authenticateError =
          PlatformException(code: 'sign_in_canceled');
      expect(await GoogleIdentity().signIn(), isNull);
    });

    test('an unexpected error type is still a GoogleSignInFailure', () async {
      platform.authenticateError = StateError('boom');
      await expectLater(
        GoogleIdentity().signIn(),
        throwsA(isA<GoogleSignInFailure>()),
      );
    });

    test('a configuration error keeps its actionable text', () async {
      platform.authenticateError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.clientConfigurationError,
      );
      await expectLater(
        GoogleIdentity().signIn(),
        throwsA(
          isA<GoogleSignInFailure>().having(
            (e) => e.message,
            'message',
            contains('SETUP.md'),
          ),
        ),
      );
    });

    test('success returns the account and its ID token', () async {
      final id = GoogleIdentity();
      final acc = await id.signIn();
      expect(acc!.email, 'ada@gmail.com');
      expect(id.idToken(acc), 'id-token');
    });
  });

  group('Drive headers', () {
    test('silent with no grant returns null and never prompts', () async {
      final h = await GoogleIdentity().driveHeaders();
      expect(h, isNull);
      expect(platform.authorizations.single.promptIfUnauthorized, isFalse);
    });

    test('silent with a grant returns bearer headers', () async {
      platform.accessToken = 'tok';
      final h = await GoogleIdentity().driveHeaders();
      expect(h!['Authorization'], 'Bearer tok');
    });

    test('silent: any Google error means "reconnect", not a crash', () async {
      platform.silentError = PlatformException(code: 'x', message: 'odd');
      expect(await GoogleIdentity().driveHeaders(), isNull);
      platform.silentError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.uiUnavailable,
      );
      expect(await GoogleIdentity().driveHeaders(), isNull);
      platform.silentError = StateError('boom');
      expect(await GoogleIdentity().driveHeaders(), isNull);
    });

    test('silent: a network failure is a SocketException, not "reconnect"',
        () async {
      platform.silentError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.unknownError,
        description: 'Network error',
      );
      await expectLater(
        GoogleIdentity().driveHeaders(),
        throwsA(isA<SocketException>()),
      );
    });

    test('interactive grants once, then silent calls succeed', () async {
      final id = GoogleIdentity();
      expect(await id.authorizeDrive(), isTrue);
      expect(platform.authorizations.last.promptIfUnauthorized, isTrue);
      expect(await id.driveHeaders(), isNotNull);
    });

    test('interactive cancel returns false', () async {
      platform.cancelOnPrompt = true;
      expect(await GoogleIdentity().authorizeDrive(), isFalse);
    });

    test('interactive failure is a GoogleSignInFailure', () async {
      platform.authorizeError =
          PlatformException(code: 'x', message: 'odd');
      await expectLater(
        GoogleIdentity().authorizeDrive(),
        throwsA(isA<GoogleSignInFailure>()),
      );
    });

    test('sign-out failure never throws', () async {
      // The fake cannot throw from signOut; this just pins the happy path and
      // that the platform was asked.
      await GoogleIdentity().signOut();
      expect(platform.signOutCalls, 1);
    });
  });

  test('nothing here ever calls the lightweight (account-chooser) path',
      () async {
    final id = GoogleIdentity();
    await id.signIn();
    await id.authorizeDrive();
    await id.driveHeaders();
    await id.signOut();
    expect(platform.lightweightCalls, 0);
  });

  group('launch', () {
    test('a remembered Drive account is restored with zero Google calls',
        () async {
      final c = _container(const BackupPrefs(
        enabled: true,
        wifiOnly: true,
        lastBackupAtMs: 0,
        pendingRestoreChecked: false,
        googleEmail: 'ada@gmail.com',
      ));
      expect(c.read(googleAuthProvider)!.email, 'ada@gmail.com');
      expect(c.read(driveStatusProvider), DriveStatus.connected);
      expect(platform.initCalls, 0);
      expect(platform.lightweightCalls, 0);
      expect(platform.authenticateCalls, 0);
      expect(platform.authorizations, isEmpty);
    });

    test('a pre-2.1 backup (enabled, no email) is "reconnect", still silent',
        () async {
      final c = _container(const BackupPrefs(
        enabled: true,
        wifiOnly: true,
        lastBackupAtMs: 0,
        pendingRestoreChecked: false,
      ));
      expect(c.read(googleAuthProvider), isNull);
      expect(c.read(driveStatusProvider), DriveStatus.needsReconnect);
      expect(platform.authenticateCalls + platform.lightweightCalls, 0);
    });

    test('never connected is simply off', () {
      final c = _container(BackupPrefs.defaults);
      expect(c.read(driveStatusProvider), DriveStatus.off);
    });
  });

  group('GoogleAuthNotifier', () {
    BackupPrefs connected() => const BackupPrefs(
          enabled: true,
          wifiOnly: true,
          lastBackupAtMs: 0,
          pendingRestoreChecked: false,
          googleEmail: 'ada@gmail.com',
        );

    test('no grant: flags Reconnect and throws DriveAuthRequired', () async {
      final c = _container(connected(), identity: GoogleIdentity());
      await expectLater(
        c.read(googleAuthProvider.notifier).driveHeaders(),
        throwsA(isA<DriveAuthRequired>()),
      );
      expect(c.read(driveStatusProvider), DriveStatus.needsReconnect);
      // And it never showed UI to find out.
      expect(platform.authorizations.every((r) => !r.promptIfUnauthorized),
          isTrue);
    });

    test('a later grant clears the Reconnect flag', () async {
      final c = _container(connected(), identity: GoogleIdentity());
      final n = c.read(googleAuthProvider.notifier);
      await expectLater(n.driveHeaders(), throwsA(isA<DriveAuthRequired>()));
      platform.accessToken = 'back';
      expect(await n.driveHeaders(), isNotNull);
      expect(c.read(driveStatusProvider), DriveStatus.connected);
    });

    test('revoked access shows Reconnect, not an exception', () async {
      platform.accessToken = 'ok';
      final c = _container(connected(), identity: GoogleIdentity());
      final n = c.read(googleAuthProvider.notifier);
      expect(await n.driveHeaders(), isNotNull);
      platform.accessToken = null; // revoked in the Google account page
      await expectLater(n.driveHeaders(), throwsA(isA<DriveAuthRequired>()));
      expect(c.read(driveStatusProvider), DriveStatus.needsReconnect);
    });

    test('connect with an unknown account signs in, then asks for Drive',
        () async {
      final c = _container(BackupPrefs.defaults, identity: GoogleIdentity());
      final link = await c.read(googleAuthProvider.notifier).connect();
      expect(link!.email, 'ada@gmail.com');
      final p = c.read(backupPrefsProvider);
      expect(p.enabled, isTrue);
      expect(p.googleEmail, 'ada@gmail.com');
      expect(c.read(driveStatusProvider), DriveStatus.connected);
    });

    test('reconnect with a known account is scope-only: no chooser',
        () async {
      final c = _container(connected(), identity: GoogleIdentity());
      final link = await c.read(googleAuthProvider.notifier).connect();
      expect(link, isNotNull);
      expect(platform.authenticateCalls, 0);
      expect(platform.authorizations.last.promptIfUnauthorized, isTrue);
    });

    test('cancelling connect changes nothing', () async {
      platform.cancelOnPrompt = true;
      final c = _container(BackupPrefs.defaults, identity: GoogleIdentity());
      expect(await c.read(googleAuthProvider.notifier).connect(), isNull);
      expect(c.read(backupPrefsProvider).enabled, isFalse);
      expect(c.read(backupPrefsProvider).googleEmail, isNull);
    });

    test('disconnect forgets the account and turns backup off', () async {
      final c = _container(connected(), identity: GoogleIdentity());
      await c.read(googleAuthProvider.notifier).disconnect();
      expect(c.read(googleAuthProvider), isNull);
      expect(c.read(backupPrefsProvider).enabled, isFalse);
      expect(c.read(backupPrefsProvider).googleEmail, isNull);
      expect(c.read(driveStatusProvider), DriveStatus.off);
    });

    test('auto-backup switch off keeps the account connected', () async {
      final c = _container(connected(), identity: GoogleIdentity());
      await c.read(backupPrefsProvider.notifier).setEnabled(false);
      expect(c.read(googleAuthProvider), isNotNull);
      expect(c.read(driveStatusProvider), DriveStatus.connected);
    });
  });

  test('googleEmail round-trips through SharedPreferences (three-place wiring)',
      () async {
    final repo = BackupPrefsRepo();
    expect((await repo.read()).googleEmail, isNull);
    await repo.writeGoogleEmail('ada@gmail.com');
    expect((await repo.read()).googleEmail, 'ada@gmail.com');
    await repo.writeGoogleEmail(null);
    expect((await repo.read()).googleEmail, isNull);
  });
}
