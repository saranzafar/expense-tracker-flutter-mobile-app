import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/records/data/activity_data.dart';
import 'package:xpense_traker/features/records/ui/records_list_page.dart';

/// Switching light <-> dark while Activity is mounted must repaint the sticky
/// day headers and the filter toolbar in the new palette, not keep the canvas
/// of the theme they were first built in.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('day headers and toolbar follow a theme switch', (tester) async {
    final now = DateTime.now();
    final row = RecordRow(
      id: 'r1',
      amountMinor: 1200,
      type: RecordType.expense,
      description: 'Lunch',
      occurredAt: now,
      createdAt: now,
      returned: false,
    );
    final overrides = [
      filteredRecordsProvider.overrideWith((ref, q) => Stream.value([row])),
      filteredTotalsProvider.overrideWith(
        (ref, q) => Stream.value(
          const RecordsTotals(incomeMinor: 0, expenseMinor: 1200, count: 1),
        ),
      ),
      categoriesProvider.overrideWith((ref) => Stream.value(const [])),
      recordMirrorsProvider.overrideWith((ref) => Stream.value(const {})),
    ];
    final mode = ValueNotifier(ThemeMode.light);
    addTearDown(mode.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: ValueListenableBuilder<ThemeMode>(
          valueListenable: mode,
          builder: (_, m, _) => MaterialApp(
            theme: buildAppTheme(),
            darkTheme: buildDarkAppTheme(),
            themeMode: m,
            home: const RecordsListPage(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final light = AppPalette.of(Brightness.light);
    final dark = AppPalette.of(Brightness.dark);

    Color headerCanvas() {
      final box = tester.widget<ColoredBox>(
        find
            .ancestor(of: find.text('Today'), matching: find.byType(ColoredBox))
            .first,
      );
      return box.color;
    }

    BuildContext toolbarContext() =>
        tester.element(find.bySemanticsLabel(RegExp('^Type: ')).first);

    // The inactive Type chip's fill, as painted.
    Color chipFill() {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.bySemanticsLabel(RegExp('^Type: ')).first,
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      return (box.decoration as BoxDecoration).color!;
    }

    Color pageCanvas() =>
        tester.widget<Scaffold>(find.byType(Scaffold).first).backgroundColor!;

    expect(headerCanvas(), light.canvas);
    expect(toolbarContext().palette.canvas, light.canvas);

    for (final (m, p) in [
      (ThemeMode.dark, dark),
      (ThemeMode.light, light),
      (ThemeMode.dark, dark),
    ]) {
      mode.value = m;
      await tester.pumpAndSettle();
      expect(headerCanvas(), p.canvas, reason: 'day header after -> $m');
      expect(
        toolbarContext().palette.canvas,
        p.canvas,
        reason: 'toolbar after -> $m',
      );
      expect(chipFill(), p.card, reason: 'chip after -> $m');
      expect(pageCanvas(), p.canvas, reason: 'page after -> $m');
    }
  });
}
