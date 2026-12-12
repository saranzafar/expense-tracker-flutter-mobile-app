import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/features/backup/data/backup_prefs.dart';
import 'package:xpense_traker/features/backup/data/google_auth.dart';
import 'package:xpense_traker/features/backup/ui/reconnect_drive_card.dart';

class _FakeAuth extends GoogleAuthNotifier {
  int connects = 0;
  @override
  Future<GoogleLink?> connect() async {
    connects++;
    await link('a@b.c');
    return state;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late _FakeAuth auth;
  Future<ProviderContainer> pump(WidgetTester t, BackupPrefs prefs) async {
    auth = _FakeAuth();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          googleAuthProvider.overrideWith(() => auth),
          backupPrefsProvider.overrideWith(() => _Prefs(prefs)),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const Scaffold(body: SingleChildScrollView(child: ReconnectDriveCard())),
        ),
      ),
    );
    return ProviderScope.containerOf(t.element(find.byType(ReconnectDriveCard)));
  }

  testWidgets('shown for backup on with no remembered account', (t) async {
    await pump(t, BackupPrefs.defaults.copyWith(enabled: true));
    expect(find.text('Reconnect Google Drive'), findsOneWidget);
    expect(auth.connects, 0, reason: 'nothing runs until a tap');
  });

  testWidgets('hidden when backup is off or the account is known', (t) async {
    await pump(t, BackupPrefs.defaults);
    expect(find.text('Reconnect Google Drive'), findsNothing);
    await pump(t, BackupPrefs.defaults.copyWith(enabled: true, googleEmail: 'a@b.c'));
    expect(find.text('Reconnect Google Drive'), findsNothing);
  });

  testWidgets('Reconnect runs the connect flow and the card goes', (t) async {
    await pump(t, BackupPrefs.defaults.copyWith(enabled: true));
    await t.tap(find.text('Reconnect'));
    await t.pumpAndSettle();
    expect(auth.connects, 1);
    expect(find.text('Reconnect Google Drive'), findsNothing);
  });

  testWidgets('Turn off backup retires it without connecting', (t) async {
    final c = await pump(t, BackupPrefs.defaults.copyWith(enabled: true));
    await t.tap(find.text('Turn off backup'));
    await t.pumpAndSettle();
    expect(auth.connects, 0);
    expect(c.read(backupPrefsProvider).enabled, isFalse);
    expect(find.text('Reconnect Google Drive'), findsNothing);
  });
}

class _Prefs extends BackupPrefsNotifier {
  _Prefs(this._init);
  final BackupPrefs _init;
  @override
  BackupPrefs build() => _init;
}
