import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/features/cat/data/cat_world.dart';
import 'package:xpense_traker/features/shared/stat_tile.dart';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(
    body: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 180, child: child),
    ),
  ),
);

void main() {
  final reg = PerchRegistry.shared;

  testWidgets('label, value and note each register a keep-out inside the tile', (
    t,
  ) async {
    final before = reg.keepOuts().length;
    await t.pumpWidget(
      _host(const StatTile(label: 'Owed to you', value: 'Rs 1,200', note: '2 people')),
    );
    await t.pump();

    final rects = reg.keepOuts();
    expect(rects.length - before, 3, reason: 'label + value + note');

    final tile = t.getRect(find.byType(StatTile));
    for (final text in ['Owed to you', 'Rs 1,200', '2 people']) {
      final r = t.getRect(find.text(text));
      expect(
        rects.any((k) => (k.center - r.center).distance < 1 && k.width >= r.width - 1),
        isTrue,
        reason: '$text is registered',
      );
      expect(tile.contains(r.center), isTrue);
    }
  });

  testWidgets('no note means no note keep-out', (t) async {
    final before = reg.keepOuts().length;
    await t.pumpWidget(_host(const StatTile(label: 'Spent', value: '500')));
    await t.pump();
    expect(reg.keepOuts().length - before, 2);
  });

  testWidgets('a tile inside an offstage tab registers nothing live', (t) async {
    final before = reg.keepOuts().length;
    await t.pumpWidget(
      _host(
        const Offstage(
          child: StatTile(label: 'Hidden', value: '1', note: 'n'),
        ),
      ),
    );
    await t.pump();
    expect(reg.keepOuts().length, before);
  });

  testWidgets('unmounting the tile removes its keep-outs', (t) async {
    final before = reg.length;
    await t.pumpWidget(_host(const StatTile(label: 'A', value: '1', note: 'n')));
    await t.pump();
    expect(reg.length, before + 3);
    await t.pumpWidget(_host(const SizedBox()));
    expect(reg.length, before);
  });
}
