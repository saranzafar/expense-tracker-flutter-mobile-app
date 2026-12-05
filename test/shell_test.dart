import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/icons.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/features/account/data/account_providers.dart';
import 'package:xpense_traker/features/groups/data/group_providers.dart';
import 'package:xpense_traker/features/money/data/money_section.dart';
import 'package:xpense_traker/features/shared/island/island.dart';
import 'package:xpense_traker/shell/home_shell.dart';

GroupRow _group(String id, {String currency = 'PKR'}) => GroupRow(
      id: id,
      name: id,
      currency: currency,
      joinCode: 'ABCDEFGHJ',
      simplifyDebts: false,
      createdBy: 'u1',
      updatedAt: DateTime(2026),
      deletedAt: null,
      myMemberId: 'm1',
    );

Widget _host(Widget child) => MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(body: Stack(children: [child])),
    );

void main() {
  group('navigation', () {
    test('Loans and Projects open Money on their half', () {
      final c = ProviderContainer(
          overrides: [supabaseEnabledProvider.overrideWithValue(true)]);
      addTearDown(c.dispose);
      final nav = c.read(shellNavProvider.notifier);

      nav.goToTab(ShellTab.projects);
      expect(c.read(shellNavProvider).current, 3);
      expect(c.read(moneySectionProvider), MoneySection.projects);

      nav.goToTab(ShellTab.home);
      nav.goToTab(ShellTab.loans);
      expect(c.read(shellNavProvider).current, 3);
      expect(c.read(moneySectionProvider), MoneySection.loans);
    });

    test('Groups is a no-op without Supabase', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(shellNavProvider.notifier).goToTab(ShellTab.groups);
      expect(c.read(shellNavProvider).current, 0);
    });

    test('reselect events are distinct per tap', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final r = c.read(shellReselectProvider.notifier);
      r.fire(ShellTab.home);
      final first = c.read(shellReselectProvider);
      r.fire(ShellTab.home);
      expect(c.read(shellReselectProvider)!.serial, isNot(first!.serial));
    });
  });

  group('providers', () {
    test('badge counts groups with a non-zero balance', () async {
      final c = ProviderContainer(overrides: [
        groupsProvider.overrideWith((ref) =>
            Stream.value([_group('g1'), _group('g2'), _group('g3', currency: 'USD')])),
        groupPositionsProvider.overrideWith(
            (ref) => Stream.value({'g1': 500, 'g2': 0, 'g3': -100})),
      ]);
      addTearDown(c.dispose);
      c.listen(shellGroupsBadgeCountProvider, (_, _) {});
      await c.read(groupsProvider.future);
      await c.read(groupPositionsProvider.future);
      expect(c.read(shellGroupsBadgeCountProvider), 2);
    });

    test('tray: signed out offers neither Split nor Settle', () {
      final c = ProviderContainer(overrides: [
        supabaseEnabledProvider.overrideWithValue(true),
        isSignedInProvider.overrideWithValue(false),
        groupsProvider.overrideWith((ref) => Stream.value([_group('g1')])),
      ]);
      addTearDown(c.dispose);
      expect(c.read(addTrayOptionsProvider), (split: false, settle: false));
    });

    test('tray: Split needs a group in the app currency', () async {
      final c = ProviderContainer(overrides: [
        supabaseEnabledProvider.overrideWithValue(true),
        isSignedInProvider.overrideWithValue(true),
        groupsProvider.overrideWith(
            (ref) => Stream.value([_group('g1', currency: 'USD')])),
        writableGroupIdsProvider.overrideWith((ref) => Stream.value({'g1'})),
      ]);
      addTearDown(c.dispose);
      c.listen(addTrayOptionsProvider, (_, _) {});
      await c.read(groupsProvider.future);
      await c.read(writableGroupIdsProvider.future);
      // App currency defaults to PKR.
      expect(c.read(addTrayOptionsProvider), (split: false, settle: true));
    });

    test('tray: another account’s cached group offers neither', () async {
      final c = ProviderContainer(overrides: [
        supabaseEnabledProvider.overrideWithValue(true),
        isSignedInProvider.overrideWithValue(true),
        groupsProvider.overrideWith((ref) => Stream.value([_group('g1')])),
        writableGroupIdsProvider
            .overrideWith((ref) => Stream.value(const <String>{})),
      ]);
      addTearDown(c.dispose);
      c.listen(addTrayOptionsProvider, (_, _) {});
      await c.read(groupsProvider.future);
      await c.read(writableGroupIdsProvider.future);
      expect(c.read(addTrayOptionsProvider), (split: false, settle: false));
    });
  });

  group('sync outcome', () {
    test('a run the server refused entirely is a Problem, not Synced', () {
      // Every op parked: nothing left queued, two more failed than before.
      expect(
          syncOutcome(left: 0, failedBefore: 1, failedAfter: 3, online: true),
          SyncOutcome.problem);
    });

    test('old refusals alone do not turn a clean run into a Problem', () {
      expect(
          syncOutcome(left: 0, failedBefore: 2, failedAfter: 2, online: true),
          SyncOutcome.synced);
    });

    test('ops left: offline counts them, online just stops', () {
      expect(
          syncOutcome(left: 2, failedBefore: 0, failedAfter: 0, online: false),
          SyncOutcome.offline);
      expect(
          syncOutcome(left: 2, failedBefore: 0, failedAfter: 0, online: true),
          SyncOutcome.stopped);
    });

    test('setProblem replaces Syncing with a Problem state', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final island = c.read(islandProvider.notifier);
      island.setSyncing(2);
      island.setProblem(2);
      expect(c.read(islandProvider), isA<IslandSyncProblem>());
    });
  });

  group('AddTray', () {
    testWidgets('open tray is a named route scope with actions first',
        (t) async {
      final handle = t.ensureSemantics();
      Widget tray({required bool open}) => _host(AddTray(
            open: open,
            onDismiss: () {},
            onSelected: (_) {},
          ));
      await t.pumpWidget(tray(open: false));
      await t.pumpWidget(tray(open: true));
      await t.pumpAndSettle();
      expect(
        find.bySemanticsLabel('Add menu'),
        findsOneWidget,
      );
      final node = t.getSemantics(find.bySemanticsLabel('Add menu'));
      expect(node.flagsCollection.scopesRoute, isTrue);
      expect(node.flagsCollection.namesRoute, isTrue);
      // Rebuilding many times (as the shell does) and closing must not throw;
      // the item animations are built once and disposed with the tray.
      for (var i = 0; i < 20; i++) {
        await t.pumpWidget(tray(open: true));
      }
      await t.pumpWidget(tray(open: false));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      handle.dispose();
    });
  });

  group('island', () {
    test('clearStatus drops a stuck syncing state', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final island = c.read(islandProvider.notifier);
      island.setSyncing(2);
      expect(c.read(islandProvider), isA<IslandSyncing>());
      island.clearStatus();
      expect(c.read(islandProvider), isA<IslandIdle>());
    });
  });

  group('ShellDock', () {
    const items = [
      DockItem('Home', AppIcons.homeOff, AppIcons.home),
      DockItem('Activity', AppIcons.activityOff, AppIcons.activity),
      DockItem('Groups', AppIcons.groupsOff, AppIcons.groups),
      DockItem('Money', AppIcons.moneyTabOff, AppIcons.moneyTab),
    ];

    testWidgets('labels, ink badge, filled glyph on the selected tab',
        (t) async {
      await t.pumpWidget(_host(ShellDock(
        items: items,
        index: 0,
        badges: const {2: 2},
        onTap: (_) {},
        onPlus: () {},
      )));
      for (final l in ['Home', 'Activity', 'Groups', 'Money']) {
        expect(find.text(l), findsOneWidget);
      }
      expect(find.text('2'), findsOneWidget);
      expect(find.byIcon(AppIcons.home), findsOneWidget);
      expect(find.byIcon(AppIcons.activityOff), findsOneWidget);
      expect(find.bySemanticsLabel('Groups, 2 with a balance'), findsOneWidget);
      expect(find.bySemanticsLabel('Add'), findsOneWidget);
    });

    testWidgets('re-tapping the current tab reports it', (t) async {
      final taps = <int>[];
      var plus = 0;
      await t.pumpWidget(_host(ShellDock(
        items: items,
        index: 1,
        onTap: taps.add,
        onPlus: () => plus++,
      )));
      await t.tap(find.text('Activity'));
      await t.tap(find.text('Money'));
      await t.tap(find.bySemanticsLabel('Add'));
      expect(taps, [1, 3]);
      expect(plus, 1);
    });

    testWidgets('fits at text scale 1.3', (t) async {
      await t.pumpWidget(MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: _host(ShellDock(
          items: items,
          index: 0,
          onTap: (_) {},
          onPlus: () {},
        )),
      ));
      expect(t.takeException(), isNull);
    });
  });

  group('AddTray', () {
    testWidgets('Expense and Income always; Split and Settle on request',
        (t) async {
      final picked = <AddAction>[];
      Widget tray({required bool open, bool split = false}) => _host(AddTray(
            open: open,
            showSplit: split,
            onDismiss: () {},
            onSelected: picked.add,
          ));

      await t.pumpWidget(tray(open: false));
      expect(find.text('Expense'), findsNothing);

      await t.pumpWidget(tray(open: true));
      await t.pumpAndSettle();
      expect(find.text('Expense'), findsOneWidget);
      expect(find.text('Income'), findsOneWidget);
      expect(find.text('Split'), findsNothing);
      expect(find.text('Settle'), findsNothing);

      await t.pumpWidget(tray(open: true, split: true));
      await t.tap(find.text('Split'));
      expect(picked, [AddAction.split]);
    });

    testWidgets('scrim tap dismisses', (t) async {
      var dismissed = 0;
      await t.pumpWidget(_host(AddTray(
        open: true,
        onDismiss: () => dismissed++,
        onSelected: (_) {},
      )));
      await t.tapAt(const Offset(20, 20));
      expect(dismissed, 1);
    });
  });
}
