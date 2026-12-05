import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/shell/home_shell.dart';

void main() {
  testWidgets('shell boots on Home and reaches Activity and Money',
      (t) async {
    // One frame starts the tickers, the next runs them out, a last one
    // rebuilds with the end values.
    Future<void> settle() async {
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump();
    }

    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        connectivityProvider.overrideWith((ref) => const Stream.empty()),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const HomeShell()),
    ));
    await settle();

    expect(find.text('Settings'), findsNothing);
    expect(find.bySemanticsLabel('Add'), findsOneWidget);

    expect(find.text('Money'), findsOneWidget);

    await t.tap(find.text('Activity'));
    await settle();

    await t.tap(find.bySemanticsLabel('Add'));
    await settle();
    expect(find.text('Expense'), findsOneWidget);
    expect(find.text('Income'), findsOneWidget);

    // Scrim tap closes the tray.
    await t.tapAt(const Offset(20, 200));
    await settle();
    expect(find.text('Expense'), findsNothing);

    // Unmount so drift's stream timers drain inside the test. The in-memory
    // database is left for the GC: closing it needs real async, which hangs
    // under the fake clock.
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
