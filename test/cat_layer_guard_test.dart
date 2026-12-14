import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/features/cat/data/cat_prefs.dart';
import 'package:xpense_traker/features/cat/ui/cat_perch.dart';
import 'package:xpense_traker/features/cat/ui/cat_layer.dart';

import 'cat_layer_test.dart'
    show FakeCatOn, harness, layerState, makeAssets, settle;

/// A button at [r], registered as a keep-out like every real control.
Widget buttonAt(Rect r, void Function() onTap) => Stack(
  children: [
    Positioned.fromRect(
      rect: r,
      child: CatPerch.keepOut(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: const SizedBox.expand(),
        ),
      ),
    ),
  ],
);

void main() {
  testWidgets('a control under the sprite still gets its tap', (t) async {
    final assets = await makeAssets(t);
    await t.pumpWidget(harness(assets));
    await settle(t);
    final s = layerState(t);
    final box = s.debugActor!.hitRect;
    var taps = 0;
    // The control appears under the cat; the cat has not revalidated yet.
    await t.pumpWidget(harness(assets, under: buttonAt(box, () => taps++)));
    await t.tapAt(box.center);
    expect(taps, 1);
    expect(s.debugActor!.brain.tapCount, 0);
    await settle(t);
  });

  testWidgets('revalidate moves the cat off a newly placed keep-out', (
    t,
  ) async {
    final assets = await makeAssets(t);
    await t.pumpWidget(harness(assets));
    await settle(t);
    final s = layerState(t);
    final box = s.debugActor!.hitRect;
    await t.pumpWidget(harness(assets, under: buttonAt(box.inflate(8), () {})));
    // The layout debounce (300 ms) then the re-check.
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final act = s.debugActor!;
    expect(act.overlapsKeepOut(), isFalse);
    expect(act.hitRect.overlaps(box.inflate(8)), isFalse);
    expect(s.debugAlpha, 1);
    expect(s.debugTickerActive, isFalse, reason: 'it settles, it does not roam');
  });

  testWidgets('no clear spot: the cat stays hidden, then returns', (t) async {
    final assets = await makeAssets(t);
    final size = t.view.physicalSize / t.view.devicePixelRatio;
    await t.pumpWidget(
      harness(assets, under: buttonAt(Offset.zero & size, () {})),
    );
    await settle(t);
    final s = layerState(t);
    expect(s.debugNoSpot, isTrue);
    expect(s.debugAlpha, 0);
    expect(s.debugTimerActive, isFalse);

    await t.pumpWidget(harness(assets));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(s.debugNoSpot, isFalse);
    expect(s.debugAlpha, 1);
  });

  testWidgets('reduced motion: a tap on the sprite reaches the page', (
    t,
  ) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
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
    expect(s.debugAlpha, 1);
    await t.tapAt(s.debugActor!.hitRect.center);
    expect(pageTaps, 1);
    expect(s.debugActor!.brain.tapCount, 0);
  });

  testWidgets('toggling off and on keeps the brain and spends absence once', (
    t,
  ) async {
    final assets = await makeAssets(t);
    await t.pumpWidget(harness(assets));
    await settle(t);
    final s = layerState(t);
    final brain = s.debugBrain;
    expect(brain, isNotNull);
    final n = ProviderScope.containerOf(t.element(find.byType(CatLayer)))
        .read(catEnabledProvider.notifier) as FakeCatOn;
    n.flip(false);
    await settle(t);
    expect(s.debugActor, isNull);
    expect(s.debugBrain, same(brain));
    n.flip(true);
    await settle(t);
    expect(s.debugBrain, same(brain));
    expect(s.debugActor!.brain, same(brain));
  });
}
