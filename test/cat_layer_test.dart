import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/screen_common.dart';
import 'package:xpense_traker/features/cat/data/cat_assets.dart';
import 'package:xpense_traker/features/cat/data/cat_emotions.dart';
import 'package:xpense_traker/features/cat/data/cat_manifest.dart';
import 'package:xpense_traker/features/cat/data/cat_prefs.dart';
import 'package:xpense_traker/features/cat/data/cat_state.dart';
import 'package:xpense_traker/features/cat/data/cat_world.dart';
import 'package:xpense_traker/features/cat/ui/cat_layer.dart';
import 'package:xpense_traker/features/cat/ui/cat_perch.dart';

class FakeCatAssets implements CatAssets {
  FakeCatAssets(this._image);
  final ui.Image _image;
  int atlasLoads = 0;

  @override
  Future<CatManifest> manifest() async =>
      CatManifest.parse(File('assets/cat/manifest.json').readAsStringSync());

  @override
  Future<ui.Image> atlas({required bool dark, required String clip}) async {
    atlasLoads++;
    return _image.clone();
  }
}

class FakeCatOn extends CatEnabledNotifier {
  FakeCatOn(this.v);
  final bool v;
  @override
  bool build() => v;
  void flip(bool next) => state = next;
}

Widget harness(
  FakeCatAssets assets, {
  bool enabled = true,
  bool active = true,
  Widget? under,
  ThemeMode mode = ThemeMode.light,
}) {
  return ProviderScope(
    overrides: [
      catEnabledProvider.overrideWith(() => FakeCatOn(enabled)),
      catAssetsProvider.overrideWithValue(assets),
      catSeedProvider.overrideWithValue(7),
      clockProvider.overrideWithValue(() => DateTime(2026, 12, 12, 14)),
      dashboardStatsProvider.overrideWith(
        (ref) => const Stream<DashboardStats>.empty(),
      ),
    ],
    child: MaterialApp(
      themeMode: mode,
      theme: ThemeData(brightness: Brightness.light),
      darkTheme: ThemeData(brightness: Brightness.dark),
      home: Scaffold(
        body: Stack(
          children: [
            under ?? const SizedBox.expand(),
            CatLayer(active: active, bottomReserved: 100),
          ],
        ),
      ),
    ),
  );
}

Future<FakeCatAssets> makeAssets(WidgetTester tester) async {
  final img = await tester.runAsync(() async {
    final rec = ui.PictureRecorder();
    ui.Canvas(rec).drawRect(const Rect.fromLTWH(0, 0, 64, 64), ui.Paint());
    return rec.endRecording().toImage(64, 64);
  });
  return FakeCatAssets(img!);
}

CatLayerState layerState(WidgetTester t) =>
    t.state<CatLayerState>(find.byType(CatLayer));

/// Let the layer load its manifest and atlases and finish its fade-in.
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets(
    'toggling the cat off, on, off reuses the ticker without throwing',
    (t) async {
      final assets = await makeAssets(t);
      await t.pumpWidget(harness(assets));
      await settle(t);
      final c = ProviderScope.containerOf(t.element(find.byType(CatLayer)));
      final n = c.read(catEnabledProvider.notifier) as FakeCatOn;
      final s = layerState(t);

      n.flip(false);
      await settle(t);
      expect(s.debugActor, isNull);
      expect(s.debugTickerActive, isFalse);

      n.flip(true);
      await settle(t);
      expect(s.debugActor, isNotNull);
      expect(s.debugAlpha, 1);
      // The fade-in ran on the reused ticker; a tap makes it run again.
      var ran = false;
      for (var i = 0; i < 400 && !ran; i++) {
        await t.pump(const Duration(milliseconds: 100));
        ran = s.debugTickerActive;
      }
      expect(ran, isTrue, reason: 'ticker runs again after re-enable');

      n.flip(false);
      await settle(t);
      expect(s.debugActor, isNull);
      expect(s.debugTickerActive, isFalse);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'off: paints nothing, has no ticker, no timer and decodes nothing',
    (t) async {
      final assets = await makeAssets(t);
      await t.pumpWidget(harness(assets, enabled: false));
      await settle(t);
      expect(
        find.descendant(
          of: find.byType(CatLayer),
          matching: find.byType(CustomPaint),
        ),
        findsNothing,
      );
      final s = layerState(t);
      expect(s.debugTickerActive, isFalse);
      expect(s.debugTimerActive, isFalse);
      expect(s.debugActor, isNull);
      expect(s.debugAtlasCount, 0);
      expect(assets.atlasLoads, 0);
      expect(t.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'on and idle: the ticker stops, a plain timer waits for the next thought',
    (t) async {
      final assets = await makeAssets(t);
      await t.pumpWidget(harness(assets));
      await settle(t);
      final s = layerState(t);
      expect(s.debugActor, isNotNull);
      expect(s.debugAlpha, 1);
      expect(
        s.debugTickerActive,
        isFalse,
        reason: 'idle-still: no frames requested',
      );
      expect(t.binding.transientCallbackCount, 0);
      expect(s.debugTimerActive, isTrue);
      // After its think delay it does something, then goes still again.
      await t.pump(const Duration(seconds: 4));
      await t.pump(const Duration(milliseconds: 100));
      var guard = 0;
      while (s.debugTickerActive && guard++ < 4000) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(s.debugTickerActive, isFalse);
      expect(t.binding.transientCallbackCount, 0);
    },
  );

  testWidgets('not on Home: hidden, no ticker, no timer', (t) async {
    final assets = await makeAssets(t);
    await t.pumpWidget(harness(assets, active: false));
    await settle(t);
    final s = layerState(t);
    expect(s.debugAlpha, 0);
    expect(s.debugTickerActive, isFalse);
    expect(s.debugTimerActive, isFalse);
    // Switching to Home shows it.
    await t.pumpWidget(harness(assets, active: true));
    await settle(t);
    expect(layerState(t).debugAlpha, 1);
  });

  testWidgets('leaving Home fades it out and stops ticker and timer', (
    t,
  ) async {
    final assets = await makeAssets(t);
    await t.pumpWidget(harness(assets, active: true));
    await settle(t);
    final s = layerState(t);
    expect(s.debugAlpha, 1);
    // Let it start walking, then leave Home mid-performance.
    await t.pump(const Duration(seconds: 3));
    await t.pumpWidget(harness(assets, active: false));
    await settle(t);
    expect(s.debugAlpha, 0);
    expect(s.debugTickerActive, isFalse);
    expect(s.debugTimerActive, isFalse);
    expect(t.binding.transientCallbackCount, 0);
    // Long after: still nothing running.
    await t.pump(const Duration(seconds: 30));
    expect(s.debugAlpha, 0);
    expect(s.debugTickerActive, isFalse);
  });

  testWidgets('at rest the ticker is stopped: under 25% duty over 10 min', (
    t,
  ) async {
    final assets = await makeAssets(t);
    await t.pumpWidget(harness(assets, active: true));
    await settle(t);
    final s = layerState(t);
    var on = 0, total = 0;
    for (var i = 0; i < 6000; i++) {
      await t.pump(const Duration(milliseconds: 100));
      total++;
      if (s.debugTickerActive) on++;
    }
    expect(on / total, lessThan(.25), reason: 'ticker on ${on / total}');
  });

  testWidgets(
    'reduced motion: it appears and sits, with no ticker and no timer',
    (t) async {
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final assets = await makeAssets(t);
      await t.pumpWidget(harness(assets));
      await settle(t);
      final s = layerState(t);
      expect(s.debugAlpha, 1);
      expect(s.debugTickerActive, isFalse);
      expect(s.debugTimerActive, isFalse);
      expect(s.debugActor!.animating, isFalse);
    },
  );

  testWidgets('a scroll hides it and it comes back when the page rests', (
    t,
  ) async {
    final assets = await makeAssets(t);
    await t.pumpWidget(harness(assets));
    await settle(t);
    final container = ProviderScope.containerOf(
      t.element(find.byType(CatLayer)),
    );
    container.read(catScrollingProvider.notifier).set(true);
    await settle(t);
    expect(layerState(t).debugAlpha, 0);
    expect(layerState(t).debugTimerActive, isFalse);
    container.read(catScrollingProvider.notifier).set(false);
    await settle(t);
    expect(layerState(t).debugAlpha, 1);
  });

  testWidgets(
    'tap-through: only the sprite takes taps, everything else reaches the page',
    (t) async {
      final assets = await makeAssets(t);
      var pageTaps = 0;
      await t.pumpWidget(
        harness(
          assets,
          under: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => pageTaps++,
            child: const SizedBox.expand(),
          ),
        ),
      );
      await settle(t);
      final s = layerState(t);
      final actor = s.debugActor!;
      final box = actor.hitRect;
      expect(box.isEmpty, isFalse);

      // Off the cat: the page gets it, in all four corners and just outside the box.
      final size = t.view.physicalSize / t.view.devicePixelRatio;
      for (final p in [
        const Offset(3, 3),
        Offset(size.width - 3, 3),
        Offset(3, size.height - 3),
        Offset(box.right + 12, box.center.dy),
        Offset(box.center.dx, box.top - 12),
      ]) {
        final before = pageTaps;
        await t.tapAt(p);
        expect(pageTaps, before + 1, reason: p.toString());
      }
      expect(actor.brain.tapCount, 0);

      // On the cat: the cat answers and the page does not.
      final before = pageTaps;
      await t.tapAt(box.center);
      await t.pump();
      expect(pageTaps, before);
      expect(actor.brain.tapCount, 1);
    },
  );

  testWidgets('amounts register as keep-outs; offstage ones do not', (t) async {
    final assets = await makeAssets(t);
    await t.pumpWidget(
      harness(
        assets,
        under: const Stack(
          children: [
            Positioned(
              left: 20,
              top: 40,
              child: CatPerch.keepOut(child: SizedBox(width: 100, height: 30)),
            ),
            Positioned(
              left: 20,
              top: 120,
              child: Offstage(
                child: CatPerch.keepOut(child: SizedBox(width: 90, height: 20)),
              ),
            ),
            Positioned(
              left: 200,
              top: 80,
              child: CatPerch(
                kind: CatPerchKind.balance,
                placement: CatPlacement.rightOf,
                child: SizedBox(width: 60, height: 40),
              ),
            ),
          ],
        ),
      ),
    );
    await settle(t);
    final reg = ProviderScope.containerOf(
      t.element(find.byType(CatLayer)),
    ).read(perchRegistryProvider);
    expect(reg.keepOuts(), [const Rect.fromLTWH(20, 40, 100, 30)]);
    final perches = reg.perches();
    expect(perches.length, 1);
    expect(perches.first.$1, CatPerchKind.balance);
    expect(perches.first.$3, const Rect.fromLTWH(200, 80, 60, 40));
  });

  testWidgets('the cat keeps clear of registered amounts on a real layout', (
    t,
  ) async {
    final assets = await makeAssets(t);
    await t.pumpWidget(
      harness(
        assets,
        under: const Stack(
          children: [
            Positioned(
              left: 30,
              top: 80,
              child: CatPerch.keepOut(child: SizedBox(width: 220, height: 44)),
            ),
            Positioned(
              left: 30,
              top: 200,
              child: CatPerch.keepOut(child: SizedBox(width: 120, height: 24)),
            ),
            Positioned(
              left: 400,
              top: 300,
              child: CatPerch.keepOut(child: SizedBox(width: 80, height: 24)),
            ),
          ],
        ),
      ),
    );
    await settle(t);
    final s = layerState(t);
    final actor = s.debugActor!;
    // Drive the cat through a few minutes of idle life by advancing the clock.
    for (var i = 0; i < 400; i++) {
      await t.pump(const Duration(milliseconds: 500));
      final r = actor.hitRect;
      for (final k in actor.world.keepOuts) {
        expect(r.overlaps(k), isFalse, reason: 'step $i $r $k');
      }
    }
  });
}
