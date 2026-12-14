import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/features/backup/data/backup_prefs.dart';
import 'package:xpense_traker/features/backup/data/google_auth.dart';
import 'package:xpense_traker/features/backup/ui/backup_page.dart';

import 'support/fake_google_platform.dart';

class _Prefs extends BackupPrefsNotifier {
  _Prefs(this.initial);
  final BackupPrefs initial;
  @override
  BackupPrefs build() => initial;
}

const _connected = BackupPrefs(
  enabled: true,
  wifiOnly: true,
  lastBackupAtMs: 0,
  pendingRestoreChecked: true,
  googleEmail: 'ada@gmail.com',
);

Future<ProviderContainer> _open(
  WidgetTester t,
  BackupPrefs prefs, {
  Brightness brightness = Brightness.light,
  bool revoked = false,
}) async {
  t.view.physicalSize = const Size(360 * 3, 900 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final container = ProviderContainer(overrides: [
    backupPrefsProvider.overrideWith(() => _Prefs(prefs)),
    if (revoked) driveReconnectFlagProvider.overrideWith((_) => true),
  ]);
  addTearDown(container.dispose);
  await t.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: brightness == Brightness.dark
          ? buildDarkAppTheme()
          : buildAppTheme(),
      home: const BackupPage(),
    ),
  ));
  await t.pumpAndSettle();
  return container;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeGooglePlatform().install();
  });

  testWidgets('never connected: Connect, plus the file section', (t) async {
    await _open(t, BackupPrefs.defaults);
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('Connect Google Drive'), findsOneWidget);
    // The file works with no account at all.
    expect(find.text('Export to a file'), findsOneWidget);
    expect(find.text('Share backup'), findsOneWidget);
    expect(find.text('Restore from a file'), findsOneWidget);
  });

  testWidgets('connected: "Connected as" with the email, no sign-in prompt',
      (t) async {
    await _open(t, _connected);
    expect(find.text('Connected as'), findsOneWidget);
    expect(find.text('ada@gmail.com'), findsOneWidget);
    expect(find.text('Disconnect'), findsOneWidget);
    expect(find.text('Connect Google Drive'), findsNothing);
    expect(find.text('Reconnect'), findsNothing);
  });

  testWidgets('access revoked: "Reconnect Drive" state with the email',
      (t) async {
    await _open(t, _connected, revoked: true);
    expect(find.text('Reconnect Google Drive'), findsOneWidget);
    expect(find.text('Reconnect'), findsOneWidget);
    expect(find.text('ada@gmail.com'), findsOneWidget);
    expect(find.text('Disconnect'), findsNothing);
  });

  testWidgets('a pre-2.1 backup (no stored account) asks to reconnect once',
      (t) async {
    await _open(
        t, BackupPrefs.defaults.copyWith(enabled: true));
    expect(find.text('Reconnect Google Drive'), findsOneWidget);
    expect(find.text('Reconnect'), findsOneWidget);
  });

  testWidgets('dark theme at 1.3x text fits', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await _open(t, _connected, brightness: Brightness.dark);
    expect(t.takeException(), isNull);
    expect(find.text('Connected as'), findsOneWidget);
  });
}
