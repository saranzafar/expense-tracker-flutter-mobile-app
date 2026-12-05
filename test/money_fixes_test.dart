import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/features/projects/ui/projects_board.dart';
import 'package:xpense_traker/features/shared/loading.dart';

Widget _host(Widget child, {double width = 400, double scale = 1}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );

void main() {
  testWidgets('DelayedVisible reveals even when its parent keeps rebuilding', (
    tester,
  ) async {
    Widget build(int n) => _host(
      DelayedVisible(
        delay: const Duration(milliseconds: 150),
        child: Text('shown $n'),
      ),
    );
    // Rebuild every 50ms for 600ms: the old FutureBuilder restarted its wait
    // on each rebuild and never showed the child.
    for (var i = 0; i < 12; i++) {
      await tester.pumpWidget(build(i));
      await tester.pump(const Duration(milliseconds: 50));
    }
    // 600ms in, well past the 150ms delay: it must already be showing,
    // without waiting for the rebuilds to stop.
    expect(find.textContaining('shown'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  group('ProjectDetailLine', () {
    const money = 'Rs 315,000 of Rs 450,000';
    const compact = 'Rs 315,000 of 450,000';

    testWidgets('wide: amounts whole, due date present', (tester) async {
      await tester.pumpWidget(
        _host(
          const ProjectDetailLine(
            money: money,
            compactMoney: compact,
            due: 'due 2 Sep',
          ),
        ),
      );
      expect(find.text(money), findsOneWidget);
      expect(find.text(' · due 2 Sep'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('narrow: the date gives way, never the amounts', (
      tester,
    ) async {
      for (final width in [200.0, 160.0, 120.0, 60.0]) {
        await tester.pumpWidget(
          _host(
            const ProjectDetailLine(
              money: money,
              compactMoney: compact,
              due: 'due 2 Sep',
            ),
            width: width,
            scale: 1.3,
          ),
        );
        expect(tester.takeException(), isNull, reason: 'width $width');
        final texts = tester
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data!)
            .toList();
        final amountText = texts.firstWhere((t) => t.startsWith('Rs'));
        expect(amountText == money || amountText == compact, isTrue);
        // The amount Text itself never ellipsises.
        final amountWidget = tester.widget<Text>(find.text(amountText));
        expect(amountWidget.overflow, isNot(TextOverflow.ellipsis));
        // And it is never clipped: it fits inside the line.
        final rect = tester.getRect(find.text(amountText));
        expect(rect.width, lessThanOrEqualTo(width + 0.01));
      }
    });
  });
}
