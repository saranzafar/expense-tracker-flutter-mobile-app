import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/dev_seed.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/screen_common.dart';
import 'package:xpense_traker/features/cat/data/cat_assets.dart';
import 'package:xpense_traker/features/cat/data/cat_prefs.dart';
import 'package:xpense_traker/features/cat/ui/cat_layer.dart';
import 'package:xpense_traker/shell/home_shell.dart';

import 'cat_layer_test.dart' show FakeCatOn, makeAssets;

/// Phone bug: scrolled to "Recent activity", the cat sat on a row's amount.
/// Home's rows are AppListRow(amount: String), whose amount was the one figure
/// not registered as a keep-out. This checks against the real widget tree (every
/// Text under the cat), not the registry, so any unregistered figure fails it.
void main() {
  testWidgets('real Home at 360x806 dp, scrolled: the cat never covers text', (
    t,
  ) async {
    t.view.physicalSize = const Size(720, 1612);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final assets = await makeAssets(t);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          connectivityProvider.overrideWith((ref) => const Stream.empty()),
          catEnabledProvider.overrideWith(() => FakeCatOn(true)),
          catAssetsProvider.overrideWithValue(assets),
          catSeedProvider.overrideWithValue(7),
          clockProvider.overrideWithValue(() => DateTime(2026, 12, 12, 14)),
        ],
        child: MaterialApp(theme: buildAppTheme(), home: const HomeShell()),
      ),
    );
    Future<void> rest(int ms) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await rest(1500);
    var seeded = false;
    DevSeed.load(db).then((_) => seeded = true);
    for (var i = 0; i < 400 && !seeded; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await rest(1500);
    final s = t.state<CatLayerState>(find.byType(CatLayer));

    List<String> covered() {
      final cat = s.debugActor!.hitRect;
      return [
        for (final e in find.byType(Text).evaluate())
          if (e.renderObject case final RenderBox ro
              when ro.attached && ro.hasSize && (e.widget as Text).data != null)
            if (MatrixUtils.transformRect(
              ro.getTransformTo(null),
              Offset.zero & ro.size,
            ).overlaps(cat))
              (e.widget as Text).data!,
      ];
    }

    for (var n = 0; n < 10; n++) {
      await t.fling(
        find.byType(CustomScrollView).first,
        Offset(0, n % 5 == 4 ? 500 : -340),
        1500,
      );
      await rest(1200);
      for (var k = 0; k < 60; k++) {
        await t.pump(const Duration(milliseconds: 100));
        if (s.debugAlpha > 0) {
          expect(covered(), isEmpty, reason: 'scroll $n step $k');
        }
      }
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
