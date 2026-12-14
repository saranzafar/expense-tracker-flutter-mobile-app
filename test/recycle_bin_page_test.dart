import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/core/widgets/tap_target.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/screen_common.dart';
import 'package:xpense_traker/features/settings/ui/recycle_bin_page.dart';
import 'package:xpense_traker/features/shared/island/island.dart';

void main() {
  late AppDatabase db;
  final now = DateTime(2026, 12, 12, 10);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    db.binClock = () => now.subtract(const Duration(days: 4));
  });

  Widget host(ThemeMode mode, double scale) => ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          darkTheme: buildDarkAppTheme(),
          themeMode: mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: IslandHost(child: child!),
          ),
          home: const RecycleBinPage(),
        ),
      );

  Future<void> seed(WidgetTester tester) => tester.runAsync(() async {
        for (final n in ['Lunch', 'Taxi']) {
          await db.upsertRecord(RecordsCompanion.insert(
            id: Value(n),
            amountMinor: 1000,
            type: RecordType.expense,
            description: Value(n),
            occurredAt: DateTime(2026, 12, 1),
          ));
          await db.deleteRecord(n);
        }
      });

  testWidgets('a blocked restore explains itself in a dialog', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await db.upsertProject(ProjectsCompanion.insert(
        id: const Value('p1'),
        name: 'Site',
        totalAmountMinor: 100000,
        startDate: DateTime(2026, 12, 1),
      ));
      await db.addProjectPayment(
        projectId: 'p1',
        projectName: 'Site',
        note: 'Deposit',
        amountMinor: 1000,
        paidAt: DateTime(2026, 12, 2),
      );
      final income = await db.select(db.records).getSingle();
      await db.deleteRecord(income.id);
      await db.deleteProject('p1');
    });
    await tester.pumpWidget(host(ThemeMode.light, 1));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 600));
    final target = find.byWidgetPredicate(
        (w) => w is TapTarget && w.label == 'Restore Project: Site — Deposit');
    expect(target, findsOneWidget);
    await tester.tap(target);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Can\'t restore yet'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  });

  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('lists, restores and empties in $mode at 1.3x', (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await seed(tester);

      await tester.pumpWidget(host(mode, 1.3));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Lunch'), findsOneWidget);
      expect(find.text('Taxi'), findsOneWidget);
      expect(find.textContaining('26 days left'), findsNWidgets(2));
      expect(find.text('Restore'), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byWidgetPredicate(
          (w) => w is TapTarget && w.label == 'Restore Lunch'));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Lunch'), findsNothing);
      expect(find.text('Taxi'), findsOneWidget);
      final back = await tester.runAsync(() => db.select(db.records).get());
      expect(back!.single.id, 'Lunch');

      // Let the "Restored" island pill leave: it sits over the app bar.
      await tester.pump(const Duration(seconds: 6));
      await tester.tap(find.byTooltip('Empty bin'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Empty the bin?'), findsOneWidget);
      await tester.tap(find.text('Empty bin').last);
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('The bin is empty'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
    });
  }
}
