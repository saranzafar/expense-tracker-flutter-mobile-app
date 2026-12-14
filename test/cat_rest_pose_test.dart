import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/features/cat/ui/cat_layer.dart';
import 'package:xpense_traker/features/cat/ui/cat_perch.dart';

import 'cat_layer_test.dart' show harness, makeAssets;

/// A Home-like page: a column of text keep-outs with gaps between them.
Widget _page() => ListView(
  physics: const NeverScrollableScrollPhysics(),
  padding: const EdgeInsets.fromLTRB(24, 120, 24, 120),
  children: [
    for (var i = 0; i < 9; i++) ...[
      const Align(
        alignment: AlignmentDirectional.centerStart,
        child: CatPerch.keepOut(child: SizedBox(width: 200, height: 22)),
      ),
      const SizedBox(height: 56),
    ],
  ],
);

void main() {
  testWidgets('at rest the cat never holds a walk frame (15 min)', (t) async {
    final assets = await makeAssets(t);
    await t.pumpWidget(harness(assets, under: _page()));
    final s = t.state<CatLayerState>(find.byType(CatLayer));
    final bad = <String>[];
    final rest = <String, int>{};
    var shown = 0;
    for (var i = 0; i < 15 * 60 * 5; i++) {
      await t.pump(const Duration(milliseconds: 200));
      final act = s.debugActor;
      if (act == null || s.debugAlpha < 1) continue;
      shown++;
      if (!act.animating) {
        final k = '${act.pose.clip}#${act.pose.frame}';
        rest[k] = (rest[k] ?? 0) + 1;
      }
      if (!s.debugTickerActive && !act.animating && act.pose.clip == 'walk') {
        bad.add(
          't=${i / 5}s hub=${act.hub} clip=${act.pose.clip} '
          'frame=${act.pose.frame} emotion=${act.current?.name}',
        );
      }
      if (!s.debugTickerActive && act.animating) {
        bad.add(
          't=${i / 5}s ticker stopped while animating '
          'clip=${act.pose.clip} emotion=${act.current?.name}',
        );
      }
    }
    expect(shown, greaterThan(0), reason: 'the cat was shown');
    expect(rest.keys.any((k) => k.startsWith('walk#')), isFalse);
    expect(bad.take(5).toList(), isEmpty);
    await t.pumpWidget(const SizedBox());
  });
}
