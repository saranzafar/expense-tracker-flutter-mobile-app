import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/features/backup/data/backup_prefs.dart';
import 'package:xpense_traker/core/haptics.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/features/account/data/account_providers.dart';
import 'package:xpense_traker/features/account/data/account_repo.dart';
import 'package:xpense_traker/features/account/ui/sign_in_sheet.dart';
import 'package:xpense_traker/features/shared/island/island.dart';

/// Only the calls the sign-in drawer makes; anything else fails loudly.
class _FakeRepo implements AccountRepo {
  final calls = <String>[];
  bool googleResult = true;
  Object? googleError;

  /// What the drawer asked for, and whether the fake "Google" grants Drive.
  bool? lastAlsoDrive;
  bool grantDrive = true;
  Object? sendError;

  /// Thrown by the next verify only, so a retry can succeed.
  Object? verifyError;

  @override
  Future<bool> signInWithGoogle({
    bool alsoDrive = false,
    void Function(String email, String? displayName)? onDriveConnected,
  }) async {
    calls.add('google');
    lastAlsoDrive = alsoDrive;
    if (googleError != null) throw googleError!;
    if (googleResult && alsoDrive && grantDrive) {
      onDriveConnected?.call('ada@gmail.com', 'Ada');
    }
    return googleResult;
  }

  @override
  Future<void> sendEmailCode(String email) async {
    calls.add('send:$email');
    if (sendError != null) throw sendError!;
  }

  @override
  Future<void> verifyEmailCode(String email, String code) async {
    calls.add('verify:$email:$code');
    final err = verifyError;
    verifyError = null;
    if (err != null) throw err;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Harness {
  _Harness(this.repo);
  final _FakeRepo repo;
  Future<bool?>? result;
  bool? value;
  bool completed = false;
  late ProviderContainer container;
}

Future<_Harness> _open(
  WidgetTester t, {
  bool offerBackup = false,
  _FakeRepo? repo,
  ThemeData? theme,
  double textScale = 1,
  List<Override> overrides = const [],
}) async {
  t.view.physicalSize = const Size(360 * 3, 780 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final h = _Harness(repo ?? _FakeRepo());
  await t.pumpWidget(
    ProviderScope(
      overrides: [accountRepoProvider.overrideWithValue(h.repo), ...overrides],
      child: MaterialApp(
        theme: theme ?? buildAppTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () {
                  h.container = ProviderScope.containerOf(context);
                  h.result = showSignInSheet(context, offerBackup: offerBackup)
                    ..then((v) {
                      h.completed = true;
                      h.value = v;
                    });
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  return h;
}

bool _enabled(WidgetTester t, String label) =>
    t
        .widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text(label),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        )
        .onPressed !=
    null;

Future<void> _toCodeStep(
  WidgetTester t, {
  String email = 'ada@example.com',
}) async {
  await t.tap(find.text('Use email'));
  await t.pumpAndSettle();
  await t.enterText(find.byType(TextField), email);
  await t.pump();
  await t.tap(find.text('Send code'));
  await t.pumpAndSettle();
}

/// Lets the island's message (and any countdown) time out, so no timer is
/// left pending when the test ends.
Future<void> _drainTimers(WidgetTester t) =>
    t.pump(const Duration(seconds: kResendSeconds + 5));

void main() {
  setUp(() => AppHaptics.enabled = false);
  tearDown(() => AppHaptics.enabled = true);

  testWidgets('method step: Google first, then email', (t) async {
    await _open(t);
    expect(find.text('Sign in for Groups'), findsOneWidget);
    final google = t.getTopLeft(find.text('Continue with Google')).dy;
    final email = t.getTopLeft(find.text('Use email')).dy;
    expect(google, lessThan(email));
  });

  testWidgets('email → code → verify signs in, closes, and shows the island', (
    t,
  ) async {
    final h = await _open(t);
    await t.tap(find.text('Use email'));
    await t.pumpAndSettle();
    expect(find.text('Continue with email'), findsOneWidget);
    expect(_enabled(t, 'Send code'), isFalse);

    await t.enterText(find.byType(TextField), 'not-an-email');
    await t.pump();
    expect(_enabled(t, 'Send code'), isFalse);

    await t.enterText(find.byType(TextField), ' Ada@Example.com ');
    await t.pump();
    expect(_enabled(t, 'Send code'), isTrue);
    await t.tap(find.text('Send code'));
    await t.pumpAndSettle();

    expect(h.repo.calls, ['send: Ada@Example.com ']);
    expect(find.text('Enter the code'), findsOneWidget);
    expect(find.text('Sent to ada@example.com'), findsOneWidget);
    expect(find.text('Resend in ${kResendSeconds}s'), findsOneWidget);
    expect(_enabled(t, 'Verify'), isFalse);

    await t.enterText(find.byType(TextField), '12345');
    await t.pump();
    expect(_enabled(t, 'Verify'), isFalse);
    await t.enterText(find.byType(TextField), '123456');
    await t.pump();
    expect(_enabled(t, 'Verify'), isTrue);

    await t.tap(find.text('Verify'));
    await t.pumpAndSettle();
    expect(h.repo.calls.last, 'verify: Ada@Example.com :123456');
    expect(h.completed, isTrue);
    expect(h.value, isTrue);
    expect(find.text('Enter the code'), findsNothing);

    final island = h.container.read(islandProvider);
    expect(island, isA<IslandSaved>());
    expect(island.semanticsLabel, 'Signed in. Groups unlocked');
    await _drainTimers(t);
  });

  testWidgets('a wrong code stays inline; the retry signs in', (t) async {
    final h = await _open(t);
    h.repo.verifyError = const AccountException('That code is not right.');
    await _toCodeStep(t);
    await t.enterText(find.byType(TextField), '111111');
    await t.pump();
    await t.tap(find.text('Verify'));
    await t.pumpAndSettle();

    expect(find.text('That code is not right.'), findsOneWidget);
    expect(find.text('Enter the code'), findsOneWidget);
    expect(h.completed, isFalse);

    // Typing clears the error; the code step's error never leaks back to the
    // email step.
    await t.enterText(find.byType(TextField), '222222');
    await t.pump();
    expect(find.text('That code is not right.'), findsNothing);

    await t.tap(find.text('Verify'));
    await t.pumpAndSettle();
    expect(h.value, isTrue);
    await _drainTimers(t);
  });

  testWidgets('Change email goes back with the address kept', (t) async {
    final h = await _open(t);
    await _toCodeStep(t);
    await t.tap(find.text('Change email'));
    await t.pumpAndSettle();
    expect(find.text('Continue with email'), findsOneWidget);
    expect(find.text('ada@example.com'), findsOneWidget);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(h.completed, isTrue);
    expect(h.value, isNull);
    expect(h.container.read(islandProvider), isA<IslandIdle>());
    await _drainTimers(t);
  });

  testWidgets('a failed send keeps the email step with the error', (t) async {
    final repo = _FakeRepo()
      ..sendError = const AccountException('No connection.');
    await _open(t, repo: repo);
    await t.tap(find.text('Use email'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'ada@example.com');
    await t.pump();
    await t.tap(find.text('Send code'));
    await t.pumpAndSettle();
    expect(find.text('No connection.'), findsOneWidget);
    expect(find.text('Continue with email'), findsOneWidget);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
  });

  testWidgets('Google: cancelled stays open, success closes', (t) async {
    final h = await _open(t);
    h.repo.googleResult = false;
    await t.tap(find.text('Continue with Google'));
    await t.pumpAndSettle();
    expect(h.completed, isFalse);
    expect(find.text('Sign in for Groups'), findsOneWidget);

    h.repo.googleResult = true;
    await t.tap(find.text('Continue with Google'));
    await t.pumpAndSettle();
    expect(h.value, isTrue);
    expect(h.repo.calls, ['google', 'google']);
    await _drainTimers(t);
  });

  testWidgets('Google error shows inline on the method step', (t) async {
    final repo = _FakeRepo()
      ..googleError = const AccountException('Google sign-in failed.');
    final h = await _open(t, repo: repo);
    await t.tap(find.text('Continue with Google'));
    await t.pumpAndSettle();
    expect(find.text('Google sign-in failed.'), findsOneWidget);
    expect(h.completed, isFalse);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
  });

  group('backup offer', () {
    testWidgets('ends on the offer step with no way back; Not now resolves '
        'true', (t) async {
      final h = await _open(t, offerBackup: true);
      await _toCodeStep(t);
      await t.enterText(find.byType(TextField), '123456');
      await t.pump();
      await t.tap(find.text('Verify'));
      await t.pumpAndSettle();

      expect(find.text('Also back up to Drive?'), findsOneWidget);
      expect(find.text('Set up backup'), findsOneWidget);
      // The island confirms the sign-in now; the offer is secondary.
      final island = h.container.read(islandProvider);
      expect(island, isA<IslandSaved>());
      expect(island.semanticsLabel, 'Signed in. Groups unlocked');
      expect(find.textContaining('Groups are unlocked'), findsNothing);
      // The code is spent: there is no back arrow to the code step.
      expect(find.byTooltip('Back'), findsNothing);
      expect(h.completed, isFalse);

      await t.tap(find.text('Not now'));
      await t.pumpAndSettle();
      expect(h.value, isTrue);
      expect(h.container.read(islandProvider), isA<IslandSaved>());
      await _drainTimers(t);
    });

    testWidgets('dismissing the offer still reports the sign-in', (t) async {
      final h = await _open(t, offerBackup: true);
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(find.text('Also back up to Drive?'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      expect(h.value, isTrue);
      await _drainTimers(t);
    });
  });

  testWidgets('every step fits at text scale 1.3 in dark', (t) async {
    final h = await _open(
      t,
      offerBackup: true,
      textScale: 1.3,
      theme: buildDarkAppTheme(),
    );
    expect(t.takeException(), isNull);
    await _toCodeStep(t);
    expect(t.takeException(), isNull);
    await t.enterText(find.byType(TextField), '123456');
    await t.pump();
    await t.tap(find.text('Verify'));
    await t.pumpAndSettle();
    expect(find.text('Set up backup'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.text('Not now'));
    await t.pumpAndSettle();
    expect(h.value, isTrue);
    await _drainTimers(t);
  });

  group('one sign-in for Groups and Drive', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('the Drive box is offered, and on by default', (t) async {
      final h = await _open(t);
      expect(find.text('Also back up to Google Drive'), findsOneWidget);
      expect(t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
          isTrue);

      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(h.repo.lastAlsoDrive, isTrue);
      expect(h.value, isTrue);

      // Both are on after one sign-in, and the island says so.
      final prefs = h.container.read(backupPrefsProvider);
      expect(prefs.enabled, isTrue);
      expect(prefs.googleEmail, 'ada@gmail.com');
      expect(h.container.read(islandProvider).semanticsLabel,
          'Signed in. Groups unlocked · Drive connected');
      await _drainTimers(t);
    });

    testWidgets('unticking the box keeps Drive off', (t) async {
      final h = await _open(t);
      await t.tap(find.byType(CheckboxListTile));
      await t.pump();
      expect(t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
          isFalse);

      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(h.repo.lastAlsoDrive, isFalse);
      final prefs = h.container.read(backupPrefsProvider);
      expect(prefs.enabled, isFalse);
      expect(prefs.googleEmail, isNull);
      expect(h.container.read(islandProvider).semanticsLabel,
          'Signed in. Groups unlocked');
      await _drainTimers(t);
    });

    testWidgets('a declined Drive consent still signs in for Groups',
        (t) async {
      final repo = _FakeRepo()..grantDrive = false;
      final h = await _open(t, repo: repo);
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(h.value, isTrue);
      expect(h.container.read(backupPrefsProvider).googleEmail, isNull);
      await _drainTimers(t);
    });

    testWidgets('no box when Drive is already connected', (t) async {
      final h = await _open(t, overrides: [
        backupPrefsProvider.overrideWith(
          () => _ConnectedPrefs(),
        ),
      ]);
      expect(find.byType(CheckboxListTile), findsNothing);
      await t.tap(find.text('Continue with Google'));
      await t.pumpAndSettle();
      expect(h.repo.lastAlsoDrive, isFalse);
      await _drainTimers(t);
    });
  });
}

class _ConnectedPrefs extends BackupPrefsNotifier {
  @override
  BackupPrefs build() => BackupPrefs.defaults.copyWith(
        enabled: true,
        googleEmail: 'ada@gmail.com',
      );
}
