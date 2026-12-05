import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/icons.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/account/data/account_providers.dart';
import 'package:xpense_traker/features/groups/data/group_providers.dart';
import 'package:xpense_traker/features/groups/data/group_sync.dart';
import 'package:xpense_traker/features/groups/data/join_code.dart';
import 'package:xpense_traker/features/groups/ui/balances_tab.dart';
import 'package:xpense_traker/features/groups/ui/group_ledger.dart';
import 'package:xpense_traker/features/groups/ui/groups_page.dart';
import 'package:xpense_traker/features/groups/ui/join_group_sheet.dart';
import 'package:xpense_traker/data/people.dart';
import 'package:xpense_traker/features/home/ui/widgets/home_tiles.dart';
import 'package:xpense_traker/shell/home_shell.dart';

Widget host(Widget child, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(theme: buildAppTheme(), home: child),
    );

GroupRow groupRow(String id, String name, {String currency = 'PKR'}) =>
    GroupRow(
      id: id,
      name: name,
      currency: currency,
      joinCode: 'ABCDEFGHJ',
      simplifyDebts: false,
      createdBy: 'u1',
      updatedAt: DateTime(2026, 1, 1),
      deletedAt: null,
      myMemberId: 'm1',
    );

/// Stand-in for the sync service: only `joinGroup` is ever called.
class FakeSync implements GroupSyncService {
  FakeSync(this.result);
  final String? result;
  String? lastCode;

  @override
  Future<String?> joinGroup(String code) async {
    lastCode = code;
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  group('join code normalisation', () {
    test('strips spaces, dashes and case', () {
      expect(normalizeJoinCode(' abc-def ghj '), 'ABCDEFGHJ');
    });
    test('accepts the QR payload and a future link', () {
      expect(normalizeJoinCode('XPENSE:abcdefghj'), 'ABCDEFGHJ');
      expect(
        normalizeJoinCode('https://xpense.app/j/abcdefghj?x=1'),
        'ABCDEFGHJ',
      );
    });
    test('groups of three', () {
      expect(joinCodeGroups('ABCDEFGHJ'), ['ABC', 'DEF', 'GHJ']);
    });
    test('formatter normalises as you type', () {
      const f = JoinCodeFormatter();
      final v = f.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(text: 'abc-d ef'),
      );
      expect(v.text, 'ABCDEF');
    });
  });

  group('shell tabs', () {
    // Brief §5: Settings left the dock for the Home avatar; Loans and
    // Projects live inside Money.
    test('Supabase off: Home, Activity, Money', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(shellTabsProvider), [
        ShellTab.home,
        ShellTab.records,
        ShellTab.money,
      ]);
    });
    test('Supabase on adds Groups before Money', () {
      final c = ProviderContainer(
        overrides: [supabaseEnabledProvider.overrideWithValue(true)],
      );
      addTearDown(c.dispose);
      expect(c.read(shellTabsProvider), [
        ShellTab.home,
        ShellTab.records,
        ShellTab.groups,
        ShellTab.money,
      ]);
    });
  });

  group('GroupsPage', () {
    List<Override> base({required bool signedIn, List<GroupRow>? groups}) => [
      isSignedInProvider.overrideWithValue(signedIn),
      groupsProvider.overrideWith((ref) => Stream.value(groups ?? const [])),
      writableGroupIdsProvider.overrideWith(
        (ref) => Stream.value(
          signedIn ? {for (final g in groups ?? const <GroupRow>[]) g.id} : {},
        ),
      ),
      pendingOpsCountProvider.overrideWith((ref) => Stream.value(0)),
      queuedGroupIdsProvider.overrideWith((ref) => Stream.value(const {})),
      groupBalancesProvider.overrideWith(
        (ref, id) => Stream.value(const GroupBalances(net: {}, transfers: [])),
      ),
      groupExpensesProvider.overrideWith((ref, q) => Stream.value(const [])),
      failedOpsProvider.overrideWith((ref) => Stream.value(const [])),
      groupPositionsProvider.overrideWith(
        (ref) => Stream.value({'g1': 80000, 'g2': -20000}),
      ),
      groupMembersProvider.overrideWith(
        (ref, id) => Stream.value([
          GroupMemberRow(
            id: 'a',
            groupId: id,
            userId: 'u',
            displayName: 'Ali',
            role: 'owner',
            updatedAt: DateTime(2026),
            leftAt: null,
          ),
        ]),
      ),
    ];

    testWidgets('signed out shows the sign-in empty state', (t) async {
      await t.pumpWidget(
        host(const GroupsPage(), overrides: base(signedIn: false)),
      );
      await t.pumpAndSettle();
      expect(find.text('Split expenses with friends'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
    });

    testWidgets('signed in with no groups offers Create and Join', (t) async {
      await t.pumpWidget(
        host(const GroupsPage(), overrides: base(signedIn: true)),
      );
      await t.pumpAndSettle();
      expect(find.text('No groups yet'), findsOneWidget);
      expect(find.text('Create a group'), findsOneWidget);
      expect(find.text('Join with a code'), findsOneWidget);
    });

    testWidgets('populated list shows names and positions with words', (
      t,
    ) async {
      await t.pumpWidget(
        host(
          const GroupsPage(),
          overrides: base(
            signedIn: true,
            groups: [groupRow('g1', 'Flat 4B'), groupRow('g2', 'Goa trip')],
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Flat 4B'), findsOneWidget);
      expect(find.text('Goa trip'), findsOneWidget);
      // r3 (brief §6 groups): a cross-group hero with "Owed to you" /
      // "You owe", rows that say which way the money goes, and Create / Join
      // as app-bar buttons instead of full-width ones.
      expect(find.text('Owed to you'), findsOneWidget);
      expect(find.text('You owe'), findsOneWidget);
      expect(find.text('owed to you'), findsOneWidget);
      expect(find.text('you owe'), findsOneWidget);
      expect(find.byTooltip('Create a group'), findsOneWidget);
      expect(find.byTooltip('Join with a code'), findsOneWidget);
    });
  });

  group('join sheet', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));

    Future<void> seed({required bool withPlaceholder}) async {
      await db.upsertGroupFromServer(
        GroupsCompanion(
          id: const Value('g1'),
          name: const Value('Trip'),
          currency: const Value('PKR'),
          updatedAt: Value(DateTime(2026)),
        ),
      );
      await db.upsertMemberFromServer(
        GroupMembersCompanion(
          id: const Value('me'),
          groupId: const Value('g1'),
          userId: const Value('u1'),
          displayName: const Value('Me'),
          updatedAt: Value(DateTime(2026)),
        ),
      );
      if (withPlaceholder) {
        await db.upsertMemberFromServer(
          GroupMembersCompanion(
            id: const Value('dan'),
            groupId: const Value('g1'),
            displayName: const Value('Dan'),
            updatedAt: Value(DateTime(2026)),
          ),
        );
      }
    }

    Future<FakeSync> open(WidgetTester t, {required bool placeholder}) async {
      await seed(withPlaceholder: placeholder);
      final sync = FakeSync('g1');
      await t.pumpWidget(
        host(
          Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () => showJoinGroupSheet(c),
                child: const Text('open'),
              ),
            ),
          ),
          overrides: [
            databaseProvider.overrideWithValue(db),
            groupSyncServiceProvider.overrideWithValue(sync),
          ],
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), ' abc-def ghj ');
      await t.tap(find.widgetWithText(FilledButton, 'Join'));
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.pumpAndSettle();
      return sync;
    }

    testWidgets('asks "Which one are you?" when placeholders exist', (t) async {
      final sync = await open(t, placeholder: true);
      expect(sync.lastCode, 'ABCDEFGHJ');
      expect(find.text('Which one are you?'), findsOneWidget);
      expect(find.text('Dan'), findsOneWidget);
      expect(find.text('I’m new'), findsOneWidget);
    });

    testWidgets('skips the step when nobody is unclaimed', (t) async {
      await open(t, placeholder: false);
      expect(find.text('Which one are you?'), findsNothing);
      expect(find.text('Join a group'), findsNothing); // sheet closed
    });
  });

  group('BalancesTab', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));

    /// A owes B 10, B owes C 10, C owes A 10: a circle.
    Future<void> seedCircle() async {
      await db.upsertGroupFromServer(
        GroupsCompanion(
          id: const Value('g1'),
          name: const Value('Circle'),
          currency: const Value('PKR'),
          updatedAt: Value(DateTime(2026)),
        ),
      );
      for (final (id, name, role) in [
        ('a', 'Ana', 'owner'),
        ('b', 'Ben', 'member'),
        ('c', 'Cy', 'member'),
      ]) {
        await db.upsertMemberFromServer(
          GroupMembersCompanion(
            id: Value(id),
            groupId: const Value('g1'),
            userId: Value('u-$id'),
            displayName: Value(name),
            role: Value(role),
            updatedAt: Value(DateTime(2026)),
          ),
        );
      }
      await db.setMyMemberId('g1', 'a');
      for (final (id, payer, owes) in [
        ('e1', 'b', 'a'),
        ('e2', 'c', 'b'),
        ('e3', 'a', 'c'),
      ]) {
        await db.saveGroupExpense(
          expense: GroupExpensesCompanion.insert(
            id: id,
            groupId: 'g1',
            paidByMemberId: payer,
            amountMinor: 1000,
            occurredAt: DateTime(2026, 5, 1),
            splitMode: 'exact',
            createdByMemberId: 'a',
            updatedByMemberId: 'a',
          ),
          shares: {owes: 1000},
          myMemberId: 'a',
        );
      }
    }

    Future<void> pumpTab(WidgetTester t) => t.pumpWidget(
      host(
        const Scaffold(
          body: CustomScrollView(slivers: [BalancesTab(groupId: 'g1')]),
        ),
        overrides: [
          databaseProvider.overrideWithValue(db),
          // Signed in as Ana (member a), so the group is writable.
          currentUserIdProvider.overrideWithValue('u-a'),
        ],
      ),
    );

    /// Unmounts and lets drift's stream-cancel timers run out.
    Future<void> finish(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(milliseconds: 100));
    }

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('pairwise plan lists every debt when simplify is off', (
      t,
    ) async {
      await seedCircle();
      await pumpTab(t);
      await settle(t);
      // Three rows, each with an arrow; the two that involve "You" get a
      // Settle up button.
      expect(find.byIcon(AppIcons.arrowForward), findsNWidgets(3));
      expect(find.text('Settle up'), findsNWidgets(2));
      await finish(t);
    });

    testWidgets('simplified plan collapses a circle to nothing', (t) async {
      await seedCircle();
      await db.setSimplifyDebts('g1', true);
      await pumpTab(t);
      await settle(t);
      expect(find.text('Everyone’s settled up'), findsOneWidget);
      expect(find.text('Settle up'), findsNothing);
      await finish(t);
    });

    testWidgets('only the owner can flip the switch', (t) async {
      await seedCircle();
      await pumpTab(t);
      await settle(t);
      // "a" is the owner here, so the switch is live.
      expect(t.widget<Switch>(find.byType(Switch)).onChanged, isNotNull);
      await db.setMyMemberId('g1', 'b');
      await settle(t);
      expect(t.widget<Switch>(find.byType(Switch)).onChanged, isNull);
      await finish(t);
    });
  });

  // The Home groups card became the bento's Groups tile (brief §6 home). It
  // still never shows group figures when there are no groups; per the brief
  // it now also shows them for cached groups after sign-out (cached groups
  // stay readable), and otherwise offers "Split with friends".
  group('Home groups tile', () {
    DashboardStats stats({int owed = 0, int owe = 0}) => DashboardStats(
          incomeMinor: 0,
          expenseMinor: 0,
          outstandingLoanMinor: 0,
          outstandingBorrowedMinor: 0,
          monthIncomeMinor: 0,
          monthExpenseMinor: 0,
          outstandingLoanCount: 0,
          outstandingBorrowedCount: 0,
          groupOwedToYou: owed,
          groupYouOwe: owe,
        );

    List<Override> o({
      required bool signedIn,
      required List<GroupRow> groups,
      DashboardStats? s,
    }) =>
        [
          supabaseEnabledProvider.overrideWithValue(true),
          isSignedInProvider.overrideWithValue(signedIn),
          groupsProvider.overrideWith((ref) => Stream.value(groups)),
          writableGroupIdsProvider.overrideWith((ref) => Stream.value(
              signedIn ? {for (final g in groups) g.id} : const <String>{})),
          groupPositionsProvider.overrideWith((ref) => Stream.value(const {})),
          peopleLedgerProvider
              .overrideWith((ref) => Stream.value(PeopleLedger.empty)),
          dashboardStatsProvider
              .overrideWith((ref) => Stream.value(s ?? stats())),
        ];

    setUp(() => SharedPreferences.setMockInitialValues({}));

    Widget tile() => const Scaffold(body: GroupsOrSplitTile());

    testWidgets('no groups: no figures, offers to split', (t) async {
      await t.pumpWidget(
          host(tile(), overrides: o(signedIn: true, groups: const [])));
      await t.pumpAndSettle();
      expect(find.byType(GroupsTile), findsNothing);
      expect(find.text('Split with friends'), findsOneWidget);
      expect(find.text('Create or join a group'), findsOneWidget);
    });

    testWidgets('signed out with nothing cached asks to sign in', (t) async {
      await t.pumpWidget(
          host(tile(), overrides: o(signedIn: false, groups: const [])));
      await t.pumpAndSettle();
      expect(find.byType(GroupsTile), findsNothing);
      expect(find.text('Sign in to share bills'), findsOneWidget);
    });

    testWidgets('signed out keeps cached groups readable', (t) async {
      await t.pumpWidget(host(tile(),
          overrides: o(
              signedIn: false,
              groups: [groupRow('g1', 'X')],
              s: stats(owed: 80000))));
      await t.pumpAndSettle();
      expect(find.byType(GroupsTile), findsOneWidget);
      expect(find.textContaining('800'), findsOneWidget);
    });

    testWidgets('shows the net with words and a sign', (t) async {
      await t.pumpWidget(host(tile(),
          overrides: o(
              signedIn: true,
              groups: [groupRow('g1', 'X')],
              s: stats(owed: 80000, owe: 20000))));
      await t.pumpAndSettle();
      expect(find.text('Groups'), findsOneWidget);
      expect(find.textContaining('+ '), findsOneWidget);
      expect(find.text("You're owed"), findsOneWidget);
    });

    testWidgets('owing shows a minus and "You owe"', (t) async {
      await t.pumpWidget(host(tile(),
          overrides: o(
              signedIn: true,
              groups: [groupRow('g1', 'X')],
              s: stats(owe: 20000))));
      await t.pumpAndSettle();
      expect(find.textContaining('− '), findsOneWidget);
      expect(find.text('You owe'), findsOneWidget);
    });
  });
}