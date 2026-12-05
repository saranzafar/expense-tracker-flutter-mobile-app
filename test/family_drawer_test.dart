import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/motion.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/features/shared/family_drawer.dart';

const _w = 360.0, _h = 780.0, _dpr = 3.0;

/// A page with an "open" button that shows a two-step drawer and records the
/// result. Step A is 100 tall, step B 360.
class DrawerHarness extends StatefulWidget {
  const DrawerHarness({super.key, this.dismissible = true});
  final bool dismissible;
  @override
  State<DrawerHarness> createState() => DrawerHarnessState();
}

class DrawerHarnessState extends State<DrawerHarness> {
  Future<String?>? result;
  bool completed = false;
  String? value;

  void open() {
    result = showFamilyDrawer<String>(
      context,
      dismissible: widget.dismissible,
      steps: [
        FamilyDrawerStep(
          title: 'Step A',
          builder: (context, c) => const SizedBox(
              height: 100, child: Center(child: Text('body A'))),
          actions: (context, c) => FilledButton(
            onPressed: () => c.next(),
            child: const Text('Next'),
          ),
        ),
        FamilyDrawerStep(
          title: 'Step B',
          builder: (context, c) => Column(
            children: [
              const SizedBox(height: 300, child: Text('body B')),
              const TextField(key: ValueKey('field')),
              TextButton(
                onPressed: () => FamilyDrawerController.of(context).back(),
                child: const Text('Go back'),
              ),
            ],
          ),
          actions: (context, c) => FilledButton(
            onPressed: () => c.close('saved'),
            child: const Text('Save'),
          ),
        ),
      ],
    )..then((v) {
        completed = true;
        value = v;
      });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(onPressed: open, child: const Text('open')),
        ),
      );
}

Future<DrawerHarnessState> pumpHarness(WidgetTester tester,
    {bool dismissible = true, ThemeData? theme}) async {
  tester.view.physicalSize = const Size(_w * _dpr, _h * _dpr);
  tester.view.devicePixelRatio = _dpr;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: theme ?? buildAppTheme(),
    // A fresh key: a second pump in one test must not reuse the old state.
    home: DrawerHarness(key: UniqueKey(), dismissible: dismissible),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return tester.state<DrawerHarnessState>(find.byType(DrawerHarness));
}

/// The drawer card (the Material that holds the step).
Finder get card => find
    .ancestor(of: find.text('Step A').first, matching: find.byType(Material))
    .first;

Finder cardOf(String title) => find
    .ancestor(of: find.text(title).first, matching: find.byType(Material))
    .first;

void main() {
  testWidgets('opens as an inset card above the bottom edge', (tester) async {
    await pumpHarness(tester);
    expect(find.text('Step A'), findsOneWidget);
    expect(find.text('body A'), findsOneWidget);
    final r = tester.getRect(card);
    expect(r.left, AppSpacing.sm);
    expect(r.right, _w - AppSpacing.sm);
    expect(r.bottom, _h - AppSpacing.sm);
  });

  testWidgets('step change animates the height to the measured content',
      (tester) async {
    await pumpHarness(tester);
    final before = tester.getSize(card).height;

    await tester.tap(find.text('Next'));
    await tester.pump(); // starts the swap
    await tester.pump(); // first animation frame
    final start = tester.getSize(cardOf('Step B')).height;
    expect(start, moreOrLessEquals(before, epsilon: 2),
        reason: 'height starts where the old step was');

    await tester.pump(AppMotion.height ~/ 2);
    final mid = tester.getSize(cardOf('Step B')).height;
    await tester.pumpAndSettle();
    final after = tester.getSize(cardOf('Step B')).height;

    expect(after, greaterThan(before + 200),
        reason: 'step B is ~260 taller than step A');
    expect(mid, greaterThan(before));
    expect(mid, lessThan(after));
    // The old step has gone; the new one is showing.
    expect(find.text('body A'), findsNothing);
    expect(find.text('body B'), findsOneWidget);
  });

  testWidgets('steps swap with a fade + scale from .96', (tester) async {
    await pumpHarness(tester);
    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // Both steps are on screen while they cross.
    expect(find.text('body A'), findsOneWidget);
    expect(find.text('body B'), findsOneWidget);
    final scale = tester
        .widgetList<ScaleTransition>(find.ancestor(
            of: find.text('body B'), matching: find.byType(ScaleTransition)))
        .first;
    expect(scale.scale.value, inInclusiveRange(0.96, 1.0));
    expect(scale.scale.value, lessThan(1.0));
    await tester.pumpAndSettle();
  });

  testWidgets('close(result) completes with the result', (tester) async {
    final h = await pumpHarness(tester);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(h.completed, isTrue);
    expect(h.value, 'saved');
    expect(find.text('Step B'), findsNothing);
  });

  testWidgets('the close button dismisses with null', (tester) async {
    final h = await pumpHarness(tester);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(h.completed, isTrue);
    expect(h.value, isNull);
  });

  testWidgets('scrim tap dismisses; not when dismissible is false',
      (tester) async {
    var h = await pumpHarness(tester);
    await tester.tapAt(const Offset(_w / 2, 40));
    await tester.pumpAndSettle();
    expect(h.completed, isTrue);

    h = await pumpHarness(tester, dismissible: false);
    await tester.tapAt(const Offset(_w / 2, 40));
    await tester.pumpAndSettle();
    expect(h.completed, isFalse);
    expect(find.text('Step A'), findsOneWidget);
  });

  testWidgets('back() and system back walk back through steps first',
      (tester) async {
    final h = await pumpHarness(tester);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Go back'));
    await tester.pumpAndSettle();
    expect(find.text('body A'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('body A'), findsOneWidget, reason: 'back went to A');
    expect(h.completed, isFalse);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(h.completed, isTrue, reason: 'back on the first step closes');
  });

  testWidgets('drag down dismisses; a short drag snaps back', (tester) async {
    final h = await pumpHarness(tester);
    final top = tester.getRect(card).top;

    await tester.drag(find.text('Step A'), const Offset(0, 20));
    await tester.pumpAndSettle();
    expect(h.completed, isFalse);
    expect(tester.getRect(card).top, moreOrLessEquals(top, epsilon: 0.5));

    await tester.drag(find.text('Step A'), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(h.completed, isTrue);
    expect(h.value, isNull);
  });

  testWidgets('action row stays above the gesture bar and the keyboard',
      (tester) async {
    tester.view.viewPadding = const FakeViewPadding(bottom: 48 * _dpr);
    tester.view.padding = const FakeViewPadding(bottom: 48 * _dpr);
    await pumpHarness(tester);
    var save = tester.getRect(find.text('Next'));
    expect(save.bottom, lessThan(_h - 48 - AppSpacing.sm));

    tester.view.viewInsets = const FakeViewPadding(bottom: 300 * _dpr);
    await tester.pumpAndSettle();
    save = tester.getRect(find.text('Next'));
    expect(save.bottom, lessThan(_h - 300 - AppSpacing.sm));
    expect(tester.getRect(card).bottom, _h - 300 - AppSpacing.sm);
  });

  testWidgets('a tall step scrolls instead of overflowing, at text scale 1.3',
      (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.viewInsets = const FakeViewPadding(bottom: 400 * _dpr);
    await pumpHarness(tester, theme: buildDarkAppTheme());
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Save'), findsOneWidget);
    expect(tester.getRect(cardOf('Step B')).top, greaterThanOrEqualTo(0));
  });

  testWidgets('reduced motion: no travel, done within 100ms', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    tester.view.physicalSize = const Size(_w * _dpr, _h * _dpr);
    tester.view.devicePixelRatio = _dpr;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        MaterialApp(theme: buildAppTheme(), home: const DrawerHarness()));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump();
    // Already in its final place; only the fade runs.
    expect(tester.getRect(card).bottom, _h - AppSpacing.sm);

    await tester.tap(find.text('Next'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('body A'), findsNothing);
    expect(find.text('body B'), findsOneWidget);
  });

  testWidgets('semantics: the drawer is a named route with a labelled close',
      (tester) async {
    final handle = tester.ensureSemantics();
    await pumpHarness(tester);
    expect(find.semantics.byLabel('Step A'), findsWidgets);
    expect(find.byTooltip('Close'), findsOneWidget);
    expect(tester.getSize(find.ancestor(
            of: find.byTooltip('Close'), matching: find.byType(IconButton)))
        .height, greaterThanOrEqualTo(48));
    handle.dispose();
  });
}
