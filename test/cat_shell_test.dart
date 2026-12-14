import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/screen_common.dart';
import 'package:xpense_traker/features/cat/data/cat_assets.dart';
import 'package:xpense_traker/features/cat/data/cat_prefs.dart';
import 'package:xpense_traker/features/cat/ui/cat_layer.dart';
import 'package:xpense_traker/shell/home_shell.dart';

import 'package:xpense_traker/data/dev_seed.dart';
import 'package:xpense_traker/features/records/widgets/record_tile.dart';
import 'package:xpense_traker/features/shared/empty_state.dart';

import 'cat_layer_test.dart' show FakeCatOn, makeAssets;

void main() {
  testWidgets('Activity renders rows on first visit right after demo seed', (t) async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        connectivityProvider.overrideWith((ref) => const Stream.empty()),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const HomeShell()),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    await settle();
    // Drift schedules its stream work on fake-async timers, so drive the seed
    // with pumps instead of awaiting it.
    var seeded = false;
    DevSeed.load(db).then((_) => seeded = true);
    for (var i = 0; i < 400 && !seeded; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(seeded, isTrue);
    await settle();
    await t.tap(find.text('Activity'));
    await settle();
    expect(find.byType(RecordTile), findsWidgets);
    expect(find.byType(EmptyState), findsNothing);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('the cat is only on Home: other tabs hide it completely', (t) async {
    SharedPreferences.setMockInitialValues({});
    final assets = await makeAssets(t);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        connectivityProvider.overrideWith((ref) => const Stream.empty()),
        catEnabledProvider.overrideWith(() => FakeCatOn(true)),
        catAssetsProvider.overrideWithValue(assets),
        catSeedProvider.overrideWithValue(7),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 12, 14)),
      ],
      child: MaterialApp(theme: buildAppTheme(), home: const HomeShell()),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    await settle();
    final s = t.state<CatLayerState>(find.byType(CatLayer));
    expect(s.debugAlpha, 1, reason: 'visible on Home');

    for (final tab in ['Activity', 'Money']) {
      await t.tap(find.text(tab));
      await settle();
      expect(s.debugAlpha, 0, reason: 'hidden on $tab');
      expect(s.debugTickerActive, isFalse, reason: '$tab ticker');
      expect(s.debugTimerActive, isFalse, reason: '$tab timer');
      await t.pump(const Duration(seconds: 20));
      expect(s.debugAlpha, 0, reason: 'still hidden on $tab');
    }

    await t.tap(find.text('Home'));
    await settle();
    expect(s.debugAlpha, 1, reason: 'back on Home');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
