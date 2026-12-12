import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/features/cat/data/cat_actor.dart';
import 'package:xpense_traker/features/cat/data/cat_brain.dart';
import 'package:xpense_traker/features/cat/data/cat_emotions.dart';
import 'package:xpense_traker/features/cat/data/cat_manifest.dart';
import 'package:xpense_traker/features/cat/data/cat_world.dart';

/// A Home-like screen: balance digits, tile amounts, up-next amounts, and the
/// perches next to them. 390 x 844, dock lane at y = 760.
CatWorld homeWorld({bool crowded = false}) {
  const size = Size(390, 844);
  final keep = <Rect>[
    const Rect.fromLTWH(24, 150, 190, 44), // balance digits
    const Rect.fromLTWH(40, 262, 90, 22), // income value
    const Rect.fromLTWH(232, 262, 90, 22), // spent value
    const Rect.fromLTWH(40, 350, 80, 22), // loans value
    const Rect.fromLTWH(232, 350, 80, 22), // groups value
    const Rect.fromLTWH(300, 470, 70, 20), // up next 1
    const Rect.fromLTWH(300, 534, 70, 20), // up next 2
    if (crowded) const Rect.fromLTWH(24, 600, 342, 30),
  ];
  return CatWorld(
    size: size,
    bounds: const Rect.fromLTRB(40, 110, 350, 760),
    keepOuts: keep,
    perches: const [
      CatPerchSpot(CatPerchKind.balance, CatPlacement.rightOf, Rect.fromLTWH(24, 150, 190, 44)),
      CatPerchSpot(CatPerchKind.top, CatPlacement.topEdge, Rect.fromLTWH(16, 130, 358, 130)),
      CatPerchSpot(CatPerchKind.tile, CatPlacement.topEdge, Rect.fromLTWH(16, 240, 175, 80)),
      CatPerchSpot(CatPerchKind.upNext, CatPlacement.leftOf, Rect.fromLTWH(300, 470, 70, 20)),
      CatPerchSpot(CatPerchKind.upNext, CatPlacement.leftOf, Rect.fromLTWH(300, 534, 70, 20)),
    ],
  );
}

CatManifest loadManifest() =>
    CatManifest.parse(File('assets/cat/manifest.json').readAsStringSync());

void main() {
  final manifest = loadManifest();

  test('the manifest describes every clip the emotion table uses', () {
    for (final e in kCatEmotions) {
      expect(manifest.clips, contains(e.clip), reason: e.name);
    }
    for (final c in manifest.clips.values) {
      expect(c.boxes.length, c.frames, reason: c.name);
      expect(c.introFrames + c.loopFrames, c.frames, reason: c.name);
    }
  });

  test('keep-out: a long simulated life never overlaps an amount', () {
    for (final seed in [1, 2, 3, 4, 5, 6]) {
      final raw = homeWorld(crowded: seed.isEven);
      final brain = CatBrain(seed: seed);
      final actor = CatActor(manifest: manifest, brain: brain, world: raw);
      final world = actor.world = actor.buildWorld(
        size: raw.size,
        safe: const Rect.fromLTRB(8, 96, 382, 760),
        laneY: 752,
        keepOuts: raw.keepOuts,
        perches: raw.perches,
      );
      actor.settle();
      var steps = 0, walked = 0.0, moving = 0;
      var last = actor.position;
      // Twenty simulated minutes at 30 fps, with the idle schedule and a
      // sprinkle of taps and app events.
      var untilThink = 1.0;
      for (var i = 0; i < 20 * 60 * 30; i++) {
        const dt = 1 / 30;
        if (actor.animating) {
          actor.advance(dt);
          moving++;
          walked += (actor.position - last).distance;
          last = actor.position;
        } else {
          untilThink -= dt;
          if (untilThink <= 0) {
            actor.think(hour: 14);
            untilThink = actor.restSeconds;
          }
        }
        if (i % 1700 == 0) {
          final r = brain.onTap(CatZone.head, i / 30);
          actor.perform(r.emotion);
        }
        if (i % 4100 == 0) actor.perform(brain.onEvent(CatEvent.income));
        final box = actor.hitRect;
        for (final k in world.keepOuts) {
          if (box.overlaps(k)) {
            fail('seed ' + seed.toString() + ' step ' + i.toString() + ' ' +
                (actor.current?.name ?? '') + ' clip ' + actor.pose.clip +
                ' box ' + box.toString() + ' over ' + k.toString());
          }
        }
        if (box.left < 0) {
          fail('left ' + box.left.toString() + ' seed ' + seed.toString() + ' step ' + i.toString() + ' ' +
              (actor.current?.name ?? '') + ' ' + actor.pose.clip + ' f' + actor.pose.frame.toString() +
              ' flip ' + actor.pose.flip.toString() + ' pos ' + actor.position.toString() + ' anim ' + actor.animating.toString());
        }
        expect(box.right, lessThanOrEqualTo(world.size.width));
        expect(box.bottom, lessThanOrEqualTo(world.size.height));
        steps++;
      }
      expect(steps, greaterThan(0));
      expect(walked, greaterThan(300), reason: 'the cat should actually roam');
      expect(moving, lessThan(steps), reason: 'and spend time still, with no frames needed');
    }
  });

  test('the planner finds a path around a wall and every point on it is safe', () {
    const world = CatWorld(
      size: Size(390, 844),
      bounds: Rect.fromLTRB(40, 110, 350, 760),
      keepOuts: [Rect.fromLTWH(24, 400, 190, 30)],
      perches: [],
    );
    final actor = CatActor(manifest: manifest, brain: CatBrain(seed: 1), world: world);
    final nav = CatNav(world, actor.walkFootprint);
    final path = nav.plan(const Offset(100, 700), const Offset(100, 200))!;
    expect(path.length, greaterThan(2));
    for (var i = 1; i < path.length; i++) {
      for (var k = 0.0; k <= 1; k += .02) {
        final p = path[i - 1] + (path[i] - path[i - 1]) * k;
        expect(nav.isFree(p), isTrue, reason: p.toString());
      }
    }
    // A completely walled-in goal has no path.
    const boxed = CatWorld(
      size: Size(390, 844),
      bounds: Rect.fromLTRB(40, 110, 350, 760),
      keepOuts: [Rect.fromLTWH(0, 380, 390, 60)],
      perches: [],
    );
    final nav2 = CatNav(boxed, actor.walkFootprint);
    expect(nav2.plan(const Offset(100, 700), const Offset(100, 200)), isNull);
  });

  test('perches: the cat sits beside the balance, facing the digits, clear of them', () {
    final world = homeWorld();
    final actor = CatActor(manifest: manifest, brain: CatBrain(seed: 3), world: world)
      ..settle(near: CatPerchKind.balance);
    expect(actor.perch, CatPerchKind.balance);
    expect(actor.facingRight, isFalse, reason: 'it looks left, at the digits');
    expect(actor.overlapsKeepOut(), isFalse);
  });

  test('the cat stops asking for frames when it is idle-still', () {
    final actor = CatActor(manifest: manifest, brain: CatBrain(seed: 9), world: homeWorld())..settle();
    actor.perform(catEmotionNamed('asleep'));
    expect(actor.animating, isTrue);
    var guard = 0;
    while (actor.animating && guard++ < 20000) {
      actor.advance(1 / 30);
    }
    expect(actor.animating, isFalse, reason: 'frozen on the last frame');
    expect(actor.pose.clip, 'sleep');
    // It wakes through the clip played backwards, then does the next thing.
    actor.perform(catEmotionNamed('content'));
    expect(actor.animating, isTrue);
  });

  test('taps land on the sprite bounds and nowhere else', () {
    final actor = CatActor(manifest: manifest, brain: CatBrain(seed: 9), world: homeWorld())..settle();
    final r = actor.hitRect;
    expect(actor.hits(r.center), isTrue);
    expect(actor.zoneAt(r.center), isNotNull);
    expect(actor.hits(r.topLeft - const Offset(1, 1)), isFalse);
    expect(actor.hits(Offset(r.right + 40, r.center.dy)), isFalse);
    expect(actor.hits(const Offset(5, 5)), isFalse);
  });
}
