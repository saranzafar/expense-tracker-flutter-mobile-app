import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/icons.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/features/shared/island/island.dart';

/// Pumps an app with the island mounted above the navigator, the way the
/// shell will mount it. Returns the container so tests can drive the island.
Future<ProviderContainer> pumpIsland(
  WidgetTester tester, {
  ThemeData? theme,
  void Function(IslandState)? onStatusTap,
  bool accessibleNavigation = false,
}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: theme ?? buildAppTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(accessibleNavigation: accessibleNavigation),
        child: IslandHost(onStatusTap: onStatusTap, child: child!),
      ),
      home: const Scaffold(body: Center(child: Text('page'))),
    ),
  ));
  return container;
}

IslandController ctrl(ProviderContainer c) => c.read(islandProvider.notifier);

void main() {
  group('IslandController priority', () {
    testWidgets('a higher transient replaces a lower one; a lower one is dropped',
        (tester) async {
      final c = ProviderContainer();
      final island = ctrl(c);

      expect(c.read(islandProvider), isA<IslandIdle>());
      expect(island.showSaved('Saved'), isTrue);
      expect(island.showInfo(AppIcons.check, 'Code copied'), isFalse,
          reason: 'info ranks below saved');
      expect(c.read(islandProvider), isA<IslandSaved>());

      expect(island.showUndo('Deleted', () {}), isTrue);
      expect(c.read(islandProvider), isA<IslandUndo>());
      expect(island.showSaved('Saved again'), isFalse,
          reason: 'saved ranks below undo');
      expect(island.showLive(avatar: 'Ali', title: 'Ali', subtitle: 'x'),
          isFalse);
      expect(c.read(islandProvider), isA<IslandUndo>());
      c.dispose();
    });

    testWidgets('a transient covers the sync status, which comes back after',
        (tester) async {
      final c = ProviderContainer();
      final island = ctrl(c);

      island.setOffline(3);
      expect(c.read(islandProvider), isA<IslandOffline>());
      island.showSaved('Saved');
      expect(c.read(islandProvider), isA<IslandSaved>());
      await tester.pump(IslandState.savedMax);
      expect(c.read(islandProvider), isA<IslandOffline>());
      expect((c.read(islandProvider) as IslandOffline).queued, 3);
      c.dispose();
    });

    testWidgets('info ranks below the sync status', (tester) async {
      final c = ProviderContainer();
      final island = ctrl(c);

      island.setSyncing(2);
      expect(island.showInfo(AppIcons.check, 'Code copied'), isTrue,
          reason: 'accepted into the transient slot');
      expect(c.read(islandProvider), isA<IslandSyncing>(),
          reason: 'but syncing (30) outranks info (10)');
      expect(IslandSyncing(1).priority, greaterThan(const IslandOffline(1).priority));
      expect(const IslandOffline(1).priority,
          greaterThan(const IslandInfo(icon: AppIcons.check, text: '').priority));
      c.dispose();
    });

    test('priorities follow the brief: undo > saved > live > sync > offline > info',
        () {
      final order = <IslandState>[
        IslandUndo(label: '', onUndo: () {}),
        const IslandSaved(title: ''),
        const IslandLive(avatar: '', title: '', subtitle: ''),
        const IslandSyncing(1),
        const IslandOffline(1),
        const IslandInfo(icon: AppIcons.check, text: ''),
        const IslandIdle(),
      ];
      for (var i = 1; i < order.length; i++) {
        expect(order[i - 1].priority, greaterThan(order[i].priority),
            reason: '${order[i - 1].runtimeType} > ${order[i].runtimeType}');
      }
      expect(const IslandSynced().priority, const IslandSyncing(0).priority);
    });

    testWidgets('dismiss clears the transient but not the sync status',
        (tester) async {
      final c = ProviderContainer();
      final island = ctrl(c);
      island.setOffline(1);
      island.showSaved('Saved');
      island.dismiss();
      expect(c.read(islandProvider), isA<IslandOffline>());
      island.setOnline();
      expect(c.read(islandProvider), isA<IslandIdle>());
      c.dispose();
    });
  });

  group('IslandController timers', () {
    testWidgets('undo stays exactly 5s', (tester) async {
      final c = ProviderContainer();
      var undone = 0;
      ctrl(c).showUndo('Deleted', () => undone++);
      await tester.pump(const Duration(milliseconds: 4990));
      expect(c.read(islandProvider), isA<IslandUndo>());
      await tester.pump(const Duration(milliseconds: 20));
      expect(c.read(islandProvider), isA<IslandIdle>());
      expect(undone, 0, reason: 'expiry never runs the undo');
      expect(ctrl(c).undo(), isFalse);
      c.dispose();
    });

    testWidgets('saved holds 2.4s for a short message and 3.2s for a long one',
        (tester) async {
      expect(const IslandSaved(title: 'Saved').autoDismiss, IslandState.savedMin);
      expect(
          const IslandSaved(
                  title: 'Split with Flat 4B',
                  subtitle: 'you lent Rs 3,600 for dinner at Monal')
              .autoDismiss,
          IslandState.savedMax);

      final c = ProviderContainer();
      ctrl(c).showSaved('Saved');
      await tester.pump(const Duration(milliseconds: 2390));
      expect(c.read(islandProvider), isA<IslandSaved>());
      await tester.pump(const Duration(milliseconds: 20));
      expect(c.read(islandProvider), isA<IslandIdle>());
      c.dispose();
    });

    testWidgets('a replacement restarts the clock', (tester) async {
      final c = ProviderContainer();
      ctrl(c).showSaved('First');
      await tester.pump(const Duration(seconds: 2));
      ctrl(c).showSaved('Second');
      // The first timer would have fired at 2.4s; the second must survive it.
      await tester.pump(const Duration(seconds: 1));
      expect((c.read(islandProvider) as IslandSaved).title, 'Second');
      await tester.pump(const Duration(seconds: 2));
      expect(c.read(islandProvider), isA<IslandIdle>());
      c.dispose();
    });

    testWidgets('syncing becomes synced for 1.5s, then hides', (tester) async {
      final c = ProviderContainer();
      final island = ctrl(c);

      island.setSynced();
      expect(c.read(islandProvider), isA<IslandIdle>(),
          reason: 'no confirmation without a sync in progress');

      island.setSyncing(2);
      expect(c.read(islandProvider), isA<IslandSyncing>());
      await tester.pump(const Duration(seconds: 30));
      expect(c.read(islandProvider), isA<IslandSyncing>(),
          reason: 'syncing has no timeout');
      island.setSynced();
      expect(c.read(islandProvider), isA<IslandSynced>());
      await tester.pump(const Duration(milliseconds: 1490));
      expect(c.read(islandProvider), isA<IslandSynced>());
      await tester.pump(const Duration(milliseconds: 20));
      expect(c.read(islandProvider), isA<IslandIdle>());
      c.dispose();
    });
  });

  group('DynamicIsland widget', () {
    testWidgets('hidden when idle, shows the message, hides after its timer',
        (tester) async {
      final c = await pumpIsland(tester);
      expect(find.text('Saved'), findsNothing);

      ctrl(c).showSaved('Saved', subtitle: 'Rs 4,800 Dining');
      await tester.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);
      expect(find.text('Rs 4,800 Dining'), findsOneWidget);

      await tester.pump(IslandState.savedMax);
      await tester.pumpAndSettle();
      // Content is kept for the exit fade, but the island no longer takes
      // taps or speaks.
      final opacity = tester.widget<AnimatedOpacity>(find.descendant(
          of: find.byType(DynamicIsland), matching: find.byType(AnimatedOpacity)));
      expect(opacity.opacity, 0);
      final handle = tester.ensureSemantics();
      await tester.pump();
      expect(find.semantics.byLabel(RegExp('Saved')), findsNothing);
      handle.dispose();
    });

    testWidgets('Undo button runs the callback once and hides the island',
        (tester) async {
      final c = await pumpIsland(tester);
      var undone = 0;
      ctrl(c).showUndo('Record deleted', () => undone++);
      // One frame to start the morph, then let it settle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Record deleted'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pump();
      expect(undone, 1);
      expect(c.read(islandProvider), isA<IslandIdle>());
      expect(ctrl(c).undo(), isFalse, reason: 'cannot undo twice');
      expect(undone, 1);
      await tester.pumpAndSettle();
    });

    testWidgets('Undo button is a 48dp target', (tester) async {
      final c = await pumpIsland(tester);
      ctrl(c).showUndo('Record deleted', () {});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      final size = tester.getSize(find.ancestor(
          of: find.text('Undo'), matching: find.byType(TextButton)));
      expect(size.height, greaterThanOrEqualTo(48));
      expect(size.width, greaterThanOrEqualTo(48));
      ctrl(c).dismiss();
      await tester.pumpAndSettle();
    });

    testWidgets('semantics: a live region carrying the message', (tester) async {
      final handle = tester.ensureSemantics();
      final c = await pumpIsland(tester);
      ctrl(c).showSaved('Saved', subtitle: 'Rs 4,800 Dining');
      await tester.pumpAndSettle();

      final node =
          tester.getSemantics(find.bySemanticsLabel('Saved. Rs 4,800 Dining'));
      expect(node.flagsCollection.isLiveRegion, isTrue);
      // The visible text is not announced a second time.
      expect(find.semantics.byLabel('Rs 4,800 Dining'), findsNothing);
      expect(find.semantics.byLabel('Saved. Rs 4,800 Dining'), findsOneWidget);

      ctrl(c).dismiss();
      await tester.pumpAndSettle();
      handle.dispose();
    });

    testWidgets('reduced motion collapses the morph to a short fade',
        (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final c = await pumpIsland(tester);

      ctrl(c).showSaved('Saved');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse,
          reason: 'everything is done within 100ms');
      expect(find.text('Saved'), findsOneWidget);
      ctrl(c).dismiss();
      await tester.pumpAndSettle();
    });

    testWidgets('full motion is still moving at 100ms (control)',
        (tester) async {
      final c = await pumpIsland(tester);
      ctrl(c).showSaved('Saved');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
      ctrl(c).dismiss();
      await tester.pumpAndSettle();
    });

    testWidgets('tapping the sync status calls onStatusTap', (tester) async {
      IslandState? tapped;
      final c = await pumpIsland(tester, onStatusTap: (s) => tapped = s);
      ctrl(c).setOffline(2);
      await tester.pumpAndSettle();
      expect(find.text('Offline · 2 queued'), findsOneWidget);
      await tester.tap(find.text('Offline · 2 queued'));
      expect(tapped, isA<IslandOffline>());
    });

    testWidgets('a sync problem shows "Problem" and is tappable',
        (tester) async {
      IslandState? tapped;
      final c = await pumpIsland(tester, onStatusTap: (s) => tapped = s);
      ctrl(c).setProblem(2);
      await tester.pumpAndSettle();
      expect(find.text('Problem'), findsOneWidget);
      await tester.tap(find.text('Problem'));
      expect(tapped, isA<IslandSyncProblem>());
      // It goes on its own; the Groups chip keeps the lasting record.
      await tester.pump(IslandState.problemHold);
      await tester.pumpAndSettle();
      expect(c.read(islandProvider), isA<IslandIdle>());
    });

    testWidgets('no overflow at text scale 1.3, light and dark',
        (tester) async {
      for (final theme in [buildAppTheme(), buildDarkAppTheme()]) {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final c = await pumpIsland(tester, theme: theme);
        ctrl(c).showUndo(
            'A very long description of the record that was just deleted',
            () {});
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        ctrl(c).dismiss();
        ctrl(c).showLive(
            avatar: 'Hamza Khan',
            title: 'Hamza added Groceries for the whole flat',
            subtitle: 'Flat 4B · you owe Rs 1,200 on this one');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.text('HK'), findsOneWidget);
        ctrl(c).dismiss();
        ctrl(c).setOffline(12);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        ctrl(c).setOnline();
        await tester.pumpAndSettle();
      }
    });
  });

  testWidgets('with a screen reader on, Undo waits until used or replaced',
      (tester) async {
    final c = await pumpIsland(tester, accessibleNavigation: true);
    var undone = 0;
    ctrl(c).showUndo('Record deleted', () => undone++);
    await tester.pump();
    await tester.pump(IslandState.undoWindow * 4);
    expect(c.read(islandProvider), isA<IslandUndo>(),
        reason: 'no 5s deadline under accessibleNavigation');
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(undone, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('turning the hold off restarts the undo window',
      (tester) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final island = ctrl(c)..holdUndo = true;
    island.showUndo('Record deleted', () {});
    await tester.pump(IslandState.undoWindow * 3);
    expect(c.read(islandProvider), isA<IslandUndo>());
    island.holdUndo = false;
    await tester.pump(IslandState.undoWindow);
    expect(c.read(islandProvider), isA<IslandIdle>());
  });
}
