import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/currency.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/core/widgets/hold_to_confirm.dart';
import 'package:xpense_traker/core/widgets/money_text.dart';
import 'package:xpense_traker/core/widgets/progress_rail.dart';
import 'package:xpense_traker/core/widgets/rolling_money.dart';
import 'package:xpense_traker/core/widgets/sliding_segment.dart';
import 'package:xpense_traker/core/widgets/swipe_action_row.dart';
import 'package:xpense_traker/data/settings_repo.dart';
import 'package:xpense_traker/features/shared/money.dart';

final pkr = kCurrencies.first; // Rs, minor units are 1/100.
final light = AppPalette.of(Brightness.light);

/// Built once: a fresh ThemeData per pump is a "new" theme to AnimatedTheme,
/// which would cross-fade for 200ms and hide what the widget itself animates.
final theme = buildAppTheme();

Widget host(Widget child, {bool reduced = false, double textScale = 1}) =>
    MaterialApp(
      theme: theme,
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: reduced,
          textScaler: TextScaler.linear(textScale),
        ),
        child: c!,
      ),
      home: Scaffold(body: Center(child: child)),
    );

/// Records every haptic the widgets ask the platform for.
List<String> recordHaptics(WidgetTester tester) {
  final log = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        log.add(call.arguments as String);
      }
      return null;
    },
  );
  return log;
}

List<int> settledDigits(WidgetTester tester) => tester
    .widgetList<RollingDigit>(find.byType(RollingDigit))
    .map((d) => d.digit)
    .toList();

Color digitColour(WidgetTester tester) {
  final rich = tester.widget<RichText>(
    find
        .descendant(
          of: find.byType(RollingDigit).first,
          matching: find.byType(RichText),
        )
        .first,
  );
  return rich.text.style!.color!;
}

double distance(Color a, Color b) =>
    (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();

class _Hidden extends BalanceHiddenNotifier {
  @override
  bool build() => true;
}

void main() {
  group('RollingMoney', () {
    testWidgets('digit columns settle on the new value', (tester) async {
      await tester.pumpWidget(
        host(RollingMoney(minor: 12300, currency: pkr, hidden: false)),
      );
      expect(settledDigits(tester), [1, 2, 3]);

      await tester.pumpWidget(
        host(RollingMoney(minor: 98700, currency: pkr, hidden: false)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final mid = tester
          .stateList<RollingDigitState>(find.byType(RollingDigit))
          .first
          .position;
      expect(mid, isNot(closeTo(9, 0.01)), reason: 'should be mid-roll');

      await tester.pumpAndSettle();
      expect(settledDigits(tester), [9, 8, 7]);
      for (final s in tester.stateList<RollingDigitState>(
        find.byType(RollingDigit),
      )) {
        expect(s.position, closeTo(s.widget.digit, 0.01));
      }

      // Gaining a place: the new column appears and the rest still settle.
      await tester.pumpWidget(
        host(RollingMoney(minor: 123400, currency: pkr, hidden: false)),
      );
      await tester.pumpAndSettle();
      expect(settledDigits(tester), [1, 2, 3, 4]);
    });

    testWidgets('semantics label is the full formatted amount', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(RollingMoney(minor: 123400, currency: pkr, hidden: false)),
      );
      expect(find.bySemanticsLabel(formatMoney(123400, pkr)), findsOneWidget);
      handle.dispose();
    });

    testWidgets('flashes positive when rising, negative when falling', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(RollingMoney(minor: 10000, currency: pkr, hidden: false)),
      );
      expect(digitColour(tester), light.label);

      await tester.pumpWidget(
        host(RollingMoney(minor: 20000, currency: pkr, hidden: false)),
      );
      await tester.pump(const Duration(milliseconds: 16));
      var c = digitColour(tester);
      expect(distance(c, light.positive), lessThan(distance(c, light.label)));

      await tester.pumpAndSettle();
      expect(digitColour(tester), light.label, reason: 'fades back to base');

      await tester.pumpWidget(
        host(RollingMoney(minor: 15000, currency: pkr, hidden: false)),
      );
      await tester.pump(const Duration(milliseconds: 16));
      c = digitColour(tester);
      expect(distance(c, light.negative), lessThan(distance(c, light.label)));
      await tester.pumpAndSettle();
    });

    testWidgets('hidden shows the mask, no digits, and does not speak them', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        host(RollingMoney(minor: 98700, currency: pkr, hidden: true)),
      );
      expect(find.text(kHiddenAmountMask), findsOneWidget);
      expect(find.byType(RollingDigit), findsNothing);
      expect(find.bySemanticsLabel(formatMoney(98700, pkr)), findsNothing);
      expect(find.bySemanticsLabel('Amount hidden'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('reduced motion: no roll, a 100ms fade', (tester) async {
      await tester.pumpWidget(
        host(
          RollingMoney(minor: 12300, currency: pkr, hidden: false),
          reduced: true,
        ),
      );
      expect(find.byType(RollingDigit), findsNothing);
      await tester.pumpWidget(
        host(
          RollingMoney(minor: 98700, currency: pkr, hidden: false),
          reduced: true,
        ),
      );
      await tester.pump(); // tickers start on this frame
      await tester.pump(const Duration(milliseconds: 101));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text(formatMoney(98700, pkr)), findsOneWidget);
    });
  });

  group('MoneyText', () {
    testWidgets('tone decides sign and colour', (tester) async {
      await tester.pumpWidget(
        host(
          Column(
            children: [
              MoneyText.positive(minor: 50000, currency: pkr, hidden: false),
              MoneyText.negative(minor: 30000, currency: pkr, hidden: false),
              MoneyText.neutral(minor: -20000, currency: pkr, hidden: false),
            ],
          ),
        ),
      );
      Text t(String s) => tester.widget<Text>(find.text(s));
      expect(t('+ ${formatMoney(50000, pkr)}').style!.color, light.positive);
      expect(t('− ${formatMoney(30000, pkr)}').style!.color, light.negative);
      // An expense is ink with a minus, never red.
      expect(t('− ${formatMoney(20000, pkr)}').style!.color, light.label);
    });

    testWidgets('hidden masks, including through the provider wrapper', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [balanceHiddenProvider.overrideWith(_Hidden.new)],
          child: host(
            const Column(
              children: [
                AppMoneyText(minor: 50000, tone: MoneyTone.positive),
                AppRollingMoney(minor: 50000),
              ],
            ),
          ),
        ),
      );
      expect(find.text(kHiddenAmountMask), findsNWidgets(2));
      expect(find.textContaining('500'), findsNothing);
    });
  });

  group('SlidingSegment', () {
    Widget segment(String selected, ValueChanged<String> onChanged) => SizedBox(
      width: 300,
      child: SlidingSegment<String>(
        options: const [
          SegmentOption('a', 'Week'),
          SegmentOption('b', 'Month'),
          SegmentOption('c', 'Year'),
        ],
        selected: selected,
        onChanged: onChanged,
      ),
    );

    testWidgets('selects, fires one selection haptic, exposes selected', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      final handle = tester.ensureSemantics();
      var selected = 'a';
      Future<void> pump() =>
          tester.pumpWidget(host(segment(selected, (v) => selected = v)));
      await pump();
      expect(
        tester.getSemantics(find.bySemanticsLabel('Week')),
        isSemantics(isSelected: true, isButton: true),
      );

      await tester.tap(find.text('Month'));
      expect(selected, 'b');
      expect(haptics, ['HapticFeedbackType.selectionClick']);
      await pump();
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.bySemanticsLabel('Month')),
        isSemantics(isSelected: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Week')),
        isSemantics(isSelected: false),
      );

      // Re-tapping the current segment is not a change: no callback, no haptic.
      await tester.tap(find.text('Month'));
      expect(haptics, hasLength(1));
      expect(
        tester.getSize(find.byType(SlidingSegment<String>)).height,
        greaterThanOrEqualTo(48),
      );
      handle.dispose();
    });

    testWidgets('reduced motion: the bubble moves within 100ms', (
      tester,
    ) async {
      var selected = 'a';
      await tester.pumpWidget(
        host(segment(selected, (v) => selected = v), reduced: true),
      );
      await tester.tap(find.text('Year'));
      await tester.pumpWidget(
        host(segment(selected, (v) => selected = v), reduced: true),
      );
      await tester.pump(); // tickers start on this frame
      await tester.pump(const Duration(milliseconds: 101));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('text scale 1.3 does not overflow a phone-width track', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          SizedBox(
            width: 320,
            child: SlidingSegment<String>(
              options: const [
                SegmentOption('e', 'Expense'),
                SegmentOption('i', 'Income'),
                SegmentOption('l', 'Lent'),
                SegmentOption('b', 'Borrowed'),
              ],
              selected: 'e',
              onChanged: (_) {},
            ),
          ),
          textScale: 1.3,
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('DirectionalSwitcher slides forward then back', (tester) async {
      Widget sw(int i) => DirectionalSwitcher(
        index: i,
        child: Text('page $i', key: ValueKey(i)),
      );
      await tester.pumpWidget(host(sw(0)));
      final x0 = tester.getTopLeft(find.text('page 0')).dx;
      await tester.pumpWidget(host(sw(1)));
      await tester.pump(const Duration(milliseconds: 16));
      final incoming = tester.getTopLeft(find.text('page 1')).dx;
      await tester.pumpAndSettle();
      final settled = tester.getTopLeft(find.text('page 1')).dx;
      expect(incoming, greaterThan(settled), reason: 'arrives from the right');
      expect(x0, isNotNull);

      await tester.pumpWidget(host(sw(0)));
      await tester.pump(const Duration(milliseconds: 16));
      final back = tester.getTopLeft(find.text('page 0')).dx;
      await tester.pumpAndSettle();
      expect(
        back,
        lessThan(tester.getTopLeft(find.text('page 0')).dx),
        reason: 'arrives from the left going back',
      );
    });
  });

  group('HoldToConfirm', () {
    late int confirmed;
    late int dialogs;
    Widget button({bool dialogResult = true}) => SizedBox(
      width: 300,
      child: HoldToConfirm(
        label: 'Hold to settle',
        onConfirmed: () => confirmed++,
        confirmDialog: () async {
          dialogs++;
          return dialogResult;
        },
      ),
    );
    setUp(() {
      confirmed = 0;
      dialogs = 0;
    });

    testWidgets('completes after 1.2s of holding, with a success haptic', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      await tester.pumpWidget(host(button()));
      final g = await tester.startGesture(
        tester.getCenter(find.byType(HoldToConfirm)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1100));
      expect(confirmed, 0);
      await tester.pump(const Duration(milliseconds: 150));
      expect(confirmed, 1);
      expect(haptics, ['HapticFeedbackType.mediumImpact']);
      await g.up();
      await tester.pumpAndSettle();
      expect(confirmed, 1);
    });

    testWidgets('cancels on early release', (tester) async {
      final haptics = recordHaptics(tester);
      await tester.pumpWidget(host(button()));
      final g = await tester.startGesture(
        tester.getCenter(find.byType(HoldToConfirm)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await g.up();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(confirmed, 0);
      expect(haptics, isEmpty);
    });

    testWidgets('semantics tap confirms through the dialog callback', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(button()));
      tester.semantics.tap(find.semantics.byLabel('Hold to settle'));
      await tester.pumpAndSettle();
      expect(dialogs, 1);
      expect(confirmed, 1);

      handle.dispose();
    });

    testWidgets('a declined dialog does not confirm', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(host(button(dialogResult: false)));
      tester.semantics.tap(find.semantics.byLabel('Hold to settle'));
      await tester.pumpAndSettle();
      expect(dialogs, 1);
      expect(confirmed, 0);
      handle.dispose();
    });
  });

  group('SwipeActionRow', () {
    late List<String> commits;
    Widget row() => SwipeActionRow(
      startAction: SwipeAction(
        icon: Icons.copy_rounded,
        label: 'Duplicate',
        collapsesRow: false,
        onCommit: () => commits.add('duplicate'),
      ),
      endAction: SwipeAction(
        icon: Icons.delete_rounded,
        label: 'Delete',
        destructive: true,
        onCommit: () => commits.add('delete'),
      ),
      child: const SizedBox(
        height: 64,
        width: double.infinity,
        child: ColoredBox(color: Color(0xFFFFFFFF)),
      ),
    );
    setUp(() => commits = []);

    Future<void> swipe(WidgetTester tester, double dx) async {
      final g = await tester.startGesture(
        tester.getCenter(find.byType(SwipeActionRow)),
      );
      const steps = 20;
      for (var i = 0; i < steps; i++) {
        await g.moveBy(Offset(dx / steps, 0));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await g.up();
    }

    testWidgets('short of 90px snaps back without committing', (tester) async {
      final haptics = recordHaptics(tester);
      await tester.pumpWidget(host(row()));
      await swipe(tester, -70); // minus touch slop: well under 90
      await tester.pumpAndSettle();
      expect(commits, isEmpty);
      expect(haptics, isEmpty);
      expect(
        tester.state<SwipeActionRowState>(find.byType(SwipeActionRow)).offset,
        closeTo(0, 0.5),
      );
    });

    testWidgets('past 90px commits once, one haptic, row collapses', (
      tester,
    ) async {
      final haptics = recordHaptics(tester);
      await tester.pumpWidget(host(row()));
      await swipe(tester, -200);
      await tester.pump();
      expect(haptics, ['HapticFeedbackType.lightImpact']);
      expect(commits, isEmpty, reason: 'commit waits for the collapse');
      await tester.pumpAndSettle();
      expect(commits, ['delete']);
      expect(tester.getSize(find.byType(SwipeActionRow)).height, 0);
    });

    testWidgets('non-collapsing action snaps back and commits', (tester) async {
      await tester.pumpWidget(host(row()));
      await swipe(tester, 200);
      await tester.pumpAndSettle();
      expect(commits, ['duplicate']);
      expect(tester.getSize(find.byType(SwipeActionRow)).height, 64);
      expect(
        tester.state<SwipeActionRowState>(find.byType(SwipeActionRow)).offset,
        closeTo(0, 0.5),
      );
    });

    testWidgets('reduced motion: collapse finishes within 100ms', (
      tester,
    ) async {
      await tester.pumpWidget(host(row(), reduced: true));
      await swipe(tester, -200);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 101));
      expect(commits, ['delete']);
    });
  });

  group('ProgressRail', () {
    testWidgets('grows to its value on the sheet spring', (tester) async {
      await tester.pumpWidget(
        host(const SizedBox(width: 200, child: ProgressRail(value: 0.4))),
      );
      expect(
        tester.state<ProgressRailState>(find.byType(ProgressRail)).scale,
        0,
      );
      await tester.pumpAndSettle();
      expect(
        tester.state<ProgressRailState>(find.byType(ProgressRail)).scale,
        closeTo(0.4, 0.001),
      );
      expect(tester.getSize(find.byType(ProgressRail)).height, 2);
    });

    testWidgets('reduced motion jumps', (tester) async {
      await tester.pumpWidget(
        host(
          const SizedBox(width: 200, child: ProgressRail(value: 0.7)),
          reduced: true,
        ),
      );
      expect(
        tester.state<ProgressRailState>(find.byType(ProgressRail)).scale,
        0.7,
      );
    });
  });
}
