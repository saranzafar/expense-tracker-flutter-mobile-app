import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/theme.dart';

/// Regression: a disabled primary button on a drawer (`raised`) used to be a
/// `fill` rectangle ~1.1:1 off its background, so it read as a stray label.
/// The theme rings it in `labelTertiary` so the shape shows on every surface.
void main() {
  for (final (name, theme, brightness) in [
    ('light', buildAppTheme(), Brightness.light),
    ('dark', buildDarkAppTheme(), Brightness.dark),
  ]) {
    final p = AppPalette.of(brightness);

    Material buttonMaterial(WidgetTester tester, String label) =>
        tester.widget<Material>(find.descendant(
          of: find.widgetWithText(FilledButton, label),
          matching: find.byType(Material),
        ));

    testWidgets('$name: disabled FilledButton is ringed, enabled is not',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          backgroundColor: p.raised,
          body: Column(children: [
            FilledButton(onPressed: null, child: const Text('Off')),
            FilledButton(onPressed: () {}, child: const Text('On')),
          ]),
        ),
      ));

      final off = buttonMaterial(tester, 'Off');
      expect(off.color, p.fill);
      final offShape = off.shape! as OutlinedBorder;
      expect(offShape.side.color, p.labelTertiary);
      expect(offShape.side.style, BorderStyle.solid);
      expect(off.textStyle?.color, p.labelTertiary);

      final on = buttonMaterial(tester, 'On');
      // r4: the primary button is the mint accent, not ink.
      expect(on.color, p.primary);
      expect((on.shape! as OutlinedBorder).side, BorderSide.none);
    });
  }
}
