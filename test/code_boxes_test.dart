import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/features/account/ui/code_boxes.dart';

/// The same wiring the sign-in sheet uses: Verify is enabled only at 6 digits.
class _Harness extends StatefulWidget {
  const _Harness();
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  String code = '';
  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            CodeBoxes(onChanged: (v) => setState(() => code = v)),
            FilledButton(
              onPressed: code.length == kCodeLength ? () {} : null,
              child: const Text('Verify'),
            ),
          ],
        ),
      ),
    ),
  );
}

void main() {
  bool verifyEnabled(WidgetTester t) =>
      t.widget<FilledButton>(find.byType(FilledButton)).onPressed != null;

  double activeX(WidgetTester t) =>
      t.getTopLeft(find.byKey(const ValueKey('code-box-active'))).dx;

  testWidgets('verify is disabled until six digits are entered', (t) async {
    await t.pumpWidget(const _Harness());
    expect(verifyEnabled(t), isFalse);
    await t.enterText(find.byType(TextField), '12345');
    await t.pump();
    expect(verifyEnabled(t), isFalse);
    await t.enterText(find.byType(TextField), '123456');
    await t.pump();
    expect(verifyEnabled(t), isTrue);
  });

  testWidgets('a pasted code fills all six boxes, ignoring separators', (
    t,
  ) async {
    await t.pumpWidget(const _Harness());
    await t.enterText(find.byType(TextField), '123 456');
    await t.pump();
    for (final d in '123456'.split('')) {
      expect(find.text(d), findsOneWidget);
    }
    expect(verifyEnabled(t), isTrue);
  });

  testWidgets('an over-long paste is cut to six digits', (t) async {
    await t.pumpWidget(const _Harness());
    await t.enterText(find.byType(TextField), '12345678');
    await t.pump();
    expect(find.text('7'), findsNothing);
    expect(find.text('6'), findsOneWidget);
  });

  testWidgets('letters are dropped', (t) async {
    await t.pumpWidget(const _Harness());
    await t.enterText(find.byType(TextField), '1a2b3');
    await t.pump();
    expect(find.text('a'), findsNothing);
    expect(find.text('3'), findsOneWidget);
  });

  testWidgets('backspace steps the active box left and disables verify', (
    t,
  ) async {
    await t.pumpWidget(const _Harness());
    await t.enterText(find.byType(TextField), '123456');
    await t.pump();
    final full = activeX(t);

    await t.enterText(find.byType(TextField), '12345');
    await t.pump();
    expect(verifyEnabled(t), isFalse);
    expect(find.text('6'), findsNothing);
    final afterOne = activeX(t);
    expect(afterOne, lessThanOrEqualTo(full));

    await t.enterText(find.byType(TextField), '12');
    await t.pump();
    final afterThree = activeX(t);
    expect(afterThree, lessThan(afterOne));
    // The active box is the one right after the last digit.
    expect(afterThree, greaterThan(t.getTopLeft(find.text('2')).dx));
  });

  testWidgets('the first cell is marked active even without focus', (t) async {
    await t.pumpWidget(const _Harness());
    await t.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(find.byKey(const ValueKey('code-box-active')), findsOneWidget);
    expect(
      activeX(t),
      t.getTopLeft(find.byKey(const ValueKey('code-box-slot-0'))).dx,
    );
  });

  testWidgets('focus comes back when the boxes are re-enabled after a resend', (
    t,
  ) async {
    Widget boxes({required bool enabled}) => MaterialApp(
      home: Scaffold(
        body: CodeBoxes(enabled: enabled, onChanged: (_) {}),
      ),
    );
    await t.pumpWidget(boxes(enabled: true));
    await t.pump();
    bool focused() =>
        t.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus;
    expect(focused(), isTrue);

    await t.pumpWidget(boxes(enabled: false)); // request in flight
    await t.pump();
    expect(focused(), isFalse);

    await t.pumpWidget(boxes(enabled: true)); // request done
    await t.pump(); // post-frame focus request
    await t.pump();
    expect(focused(), isTrue);
  });

  double scaleOf(WidgetTester t, String digit) => t
      .widget<ScaleTransition>(
        find
            .ancestor(
              of: find.text(digit),
              matching: find.byType(ScaleTransition),
            )
            .first,
      )
      .scale
      .value;

  testWidgets('a cell pops when a digit lands, then settles at 1', (t) async {
    await t.pumpWidget(const _Harness());
    await t.enterText(find.byType(TextField), '4');
    await t.pump();
    expect(scaleOf(t, '4'), lessThan(1));
    await t.pumpAndSettle();
    expect(scaleOf(t, '4'), closeTo(1, 0.001));
    // Backspace does not pop the remaining cells.
    await t.enterText(find.byType(TextField), '48');
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '4');
    await t.pump();
    expect(scaleOf(t, '4'), 1);
  });

  testWidgets('no pop under reduced motion', (t) async {
    await t.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: _Harness(),
      ),
    );
    await t.enterText(find.byType(TextField), '4');
    await t.pump();
    expect(scaleOf(t, '4'), 1);
  });
}
