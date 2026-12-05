import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/shared/island/island.dart';
import 'package:xpense_traker/shell/home_shell.dart';

/// Labels of every semantics node a screen reader can reach (hidden nodes are
/// skipped, as the Android bridge skips them).
List<String> _reachableLabels(WidgetTester t) {
  final out = <String>[];
  void walk(SemanticsNode n) {
    final d = n.getSemanticsData();
    if (d.flagsCollection.isHidden) return;
    if (d.label.isNotEmpty) out.add(d.label);
    n.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  walk(t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
  return out;
}

const _dock = ['Home', 'Activity', 'Add', 'Money'];

void main() {
  // One in-memory database per variant.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  // Emulator report: after editing a record from Activity and closing the
  // drawer, the dock dropped out of the accessibility tree. Locks that the
  // dock comes back once a drawer opened from the shell is gone, whichever
  // way it closes.
  for (final close in ['save', 'scrim']) {
    testWidgets('dock stays in the semantics tree after a drawer closes '
        '($close)', (t) async {
      final semantics = t.ensureSemantics();
      Future<void> settle() async {
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        await t.pump();
      }

      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 2.625;
      addTearDown(t.view.reset);
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/connectivity'),
        (_) async => <String>['wifi'],
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/connectivity'),
          null,
        ),
      );
      SharedPreferences.setMockInitialValues({});

      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await t.runAsync(
        () => db.upsertRecord(
          RecordsCompanion(
            amountMinor: const Value(500),
            type: const Value(RecordType.expense),
            description: const Value('Lunch'),
            occurredAt: Value(DateTime.now()),
          ),
        ),
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            connectivityProvider.overrideWith((ref) => const Stream.empty()),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            builder: (context, child) => IslandHost(child: child!),
            home: const HomeShell(),
          ),
        ),
      );
      await settle();
      await t.tap(find.text('Activity'));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await settle();
      expect(_reachableLabels(t), containsAll(_dock));

      await t.tap(find.text('Lunch').last);
      await settle();
      expect(find.text('Save changes'), findsOneWidget);

      if (close == 'save') {
        await t.tap(find.bySemanticsLabel('9').last);
        await t.pump();
        await t.tap(find.text('Save changes'));
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
      } else {
        await t.tapAt(const Offset(20, 120));
      }
      await settle();
      await settle();

      expect(find.text('Save changes'), findsNothing);
      expect(_reachableLabels(t), containsAll(_dock));

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      semantics.dispose();
    });
  }
}
