import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/features/cat/data/cat_actor.dart';
import 'package:xpense_traker/features/cat/data/cat_brain.dart';
import 'package:xpense_traker/features/cat/data/cat_emotions.dart';
import 'package:xpense_traker/features/cat/data/cat_manifest.dart';
import 'package:xpense_traker/features/cat/data/cat_world.dart';

/// A Home-like screen with plenty of room, 390 x 844.
CatWorld _world() => const CatWorld(
  size: Size(390, 844),
  bounds: Rect.fromLTRB(40, 110, 350, 760),
  keepOuts: [
    Rect.fromLTWH(24, 150, 190, 44),
    Rect.fromLTWH(40, 262, 90, 22),
    Rect.fromLTWH(232, 262, 90, 22),
  ],
  perches: [
    CatPerchSpot(CatPerchKind.balance, CatPlacement.rightOf, Rect.fromLTWH(24, 150, 190, 44)),
    CatPerchSpot(CatPerchKind.top, CatPlacement.topEdge, Rect.fromLTWH(16, 130, 358, 130)),
    CatPerchSpot(CatPerchKind.tile, CatPlacement.topEdge, Rect.fromLTWH(16, 240, 175, 80)),
  ],
);

void main() {
  final manifest = CatManifest.parse(
    File('assets/cat/manifest.json').readAsStringSync(),
  );

  // A "posed" end is a loop whose exit plays later (lie, sleep, groom ...): the
  // cat is allowed to hold that pose. Everything else must come to rest seated,
  // because the standing hub is a walk frame and reads as frozen mid-stride.
  void runOut(CatActor a) {
    var guard = 0;
    while (a.animating && guard++ < 40000) {
      a.advance(1 / 30);
    }
    expect(a.animating, isFalse, reason: 'every performance ends');
  }

  void expectSeatedOrPosed(CatActor a, String why) {
    final pose = a.pose;
    expect(
      pose.clip,
      isNot('walk'),
      reason: '$why: resting on the standing hub frame',
    );
    if (pose.clip == 'sit') {
      expect(a.hub, CatHub.sit, reason: '$why: sit pose needs the sit hub');
    } else {
      expect(
        manifest.clip(pose.clip).hubIn,
        CatHub.sit,
        reason: '$why: a held pose is a sitting-hub loop',
      );
    }
  }

  test('every emotion ends seated unless it holds a posed loop', () {
    for (final e in kCatEmotions) {
      for (final seed in [1, 2, 3]) {
        final actor = CatActor(
          manifest: manifest,
          brain: CatBrain(seed: seed),
          world: _world(),
        )..settle();
        actor.perform(e);
        runOut(actor);
        expectSeatedOrPosed(actor, '${e.name} seed $seed');
      }
    }
  });

  test('chaining every emotion on one actor never strands it standing', () {
    final actor = CatActor(
      manifest: manifest,
      brain: CatBrain(seed: 7),
      world: _world(),
    )..settle();
    for (final e in kCatEmotions) {
      actor.perform(e);
      runOut(actor);
      expectSeatedOrPosed(actor, 'after ${e.name}');
    }
  });

  test('an emotion cut off mid-way still lands seated or posed', () {
    final actor = CatActor(
      manifest: manifest,
      brain: CatBrain(seed: 11),
      world: _world(),
    )..settle();
    final all = kCatEmotions.toList();
    for (var i = 0; i < all.length; i++) {
      actor.perform(all[i]);
      for (var k = 0; k < 5 + i % 17; k++) {
        actor.advance(1 / 30);
      }
    }
    runOut(actor);
    expectSeatedOrPosed(actor, 'after an interrupted chain');
  });
}
