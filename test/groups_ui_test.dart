import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:xpense_traker/features/groups/ui/groups_page.dart';
import 'package:xpense_traker/features/groups/ui/join_group_sheet.dart';
import 'package:xpense_traker/features/home/ui/widgets/groups_summary_card.dart';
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
      expect(normalizeJoinCode('https://xpense.app/j/abcdefghj?x=1'),
          'ABCDEFGHJ');
    });
    test('groups of three', () {
      expect(joinCodeGroups('ABCDEFGHJ'), ['ABC', 'DEF', 'GHJ']);
    });
    test('formatter normalises as you type', () {
      const f = JoinCodeFormatter();
      final v = f.formatEditUpdate(
          TextEditingValue.empty, const TextEditingValue(text: 'abc-d ef'));
      expect(v.text, 'ABCDEF');
    });
  });

  group('shell tabs', () {
    test('Supabase off keeps the old five, Settings included', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(shellTabsProvider), [
        ShellTab.home,
        ShellTab.records,
        ShellTab.loans,
        ShellTab.projects,
        ShellTab.settings,
      ]);
    });
    test('Supabase on swaps Settings for Groups', () {
      final c = ProviderContainer(
          overrides: [supabaseEnabledProvider.overrideWithValue(true)]);
      addTearDown(c.dispose);
      expect(c.read(shellTabsProvider), [
        ShellTab.home,
        ShellTab.records,
        ShellTab.groups,
        ShellTab.loans,
        ShellTab.projects,
      ]);
    });
  });

  group('GroupsPage', () {
    List<Override> base({required bool signedIn, List<GroupRow>? groups}) => [
          isSignedInProvider.overrideWithValue(signedIn),
          groupsProvider
              .overrideWith((ref) => Stream.value(groups ?? const [])),
          pendingOpsCountProvider.overrideWith((ref) => Stream.value(0)),
          failedOpsProvider.overrideWith((ref) => Stream.value(const [])),
          groupPositionsProvider
              .overrideWith((ref) => Stream.value({'g1': 80000, 'g2': -20000})),
          groupMembersProvider.overrideWith((ref, id) => Stream.value([
                GroupMemberRow(
                    id: 'a',
                    groupId: id,
                    userId: 'u',
                    displayName: 'Ali',
                    role: 'owner',
                    updatedAt: DateTime(2026),
                    leftAt: null),
              ])),
        ];

    testWidgets('signed out shows the sign-in empty state', (t) async {
      await t.pumpWidget(
          host(const GroupsPage(), overrides: base(signedIn: false)));
      await t.pumpAndSettle();
      expect(find.text('Split expenses with friends'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
    });

    testWidgets('signed in with no groups offers Create and Join', (t) async {
      await t.pumpWidget(
          host(const GroupsPage(), overrides: base(signedIn: true)));
      await t.pumpAndSettle();
      expect(find.text('No groups yet'), findsOneWidget);
      expect(find.text('Create a group'), findsOneWidget);
      expect(find.text('Join with a code'), findsOneWidget);
    });

    testWidgets('populated list shows names and positions with words',
        (t) async {
      await t.pumpWidget(host(const GroupsPage(),
          overrides: base(signedIn: true, groups: [
            groupRow('g1', 'Flat 4B'),
            groupRow('g2', 'Goa trip'),
          ])));
      await t.pumpAndSettle();
      expect(find.text('Flat 4B'), findsOneWidget);
      expect(find.text('Goa trip'), findsOneWidget);
      expect(find.textContaining("You're owed"), findsOneWidget);
      expect(find.textContaining('You owe'), findsOneWidget);
      expect(find.text('Create'), findsOneWidget);
      expect(find.text('Join'), findsOneWidget);
    });
  });

  group('join sheet', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));

    Future<void> seed({required bool withPlaceholder}) async {
      await db.upsertGroupFromServer(GroupsCompanion(
        id: const Value('g1'),
        name: const Value('Trip'),
        currency: const Value('PKR'),
        updatedAt: Value(DateTime(2026)),
      ));
      await db.upsertMemberFromServer(GroupMembersCompanion(
        id: const Value('me'),
        groupId: const Value('g1'),
        userId: const Value('u1'),
        displayName: const Value('Me'),
        updatedAt: Value(DateTime(2026)),
      ));
      if (withPlaceholder) {
        await db.upsertMemberFromServer(GroupMembersCompanion(
          id: const Value('dan'),
          groupId: const Value('g1'),
          displayName: const Value('Dan'),
          updatedAt: Value(DateTime(2026)),
        ));
      }
    }

    Future<FakeSync> open(WidgetTester t, {required bool placeholder}) async {
      await seed(withPlaceholder: placeholder);
      final sync = FakeSync('g1');
      await t.pumpWidget(host(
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
      ));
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

    testWidgets('asks "Which one are you?" when placeholders exist',
        (t) async {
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
      await db.upsertGroupFromServer(GroupsCompanion(
        id: const Value('g1'),
        name: const Value('Circle'),
        currency: const Value('PKR'),
        updatedAt: Value(DateTime(2026)),
      ));
      for (final (id, name, role) in [
        ('a', 'Ana', 'owner'),
        ('b', 'Ben', 'member'),
        ('c', 'Cy', 'member'),
      ]) {
        await db.upsertMemberFromServer(GroupMembersCompanion(
          id: Value(id),
          groupId: const Value('g1'),
          userId: Value('u-$id'),
          displayName: Value(name),
          role: Value(role),
          updatedAt: Value(DateTime(2026)),
        ));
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

    Future<void> pumpTab(WidgetTester t) => t.pumpWidget(host(
          const Scaffold(
              body: CustomScrollView(slivers: [BalancesTab(groupId: 'g1')])),
          overrides: [databaseProvider.overrideWithValue(db)],
        ));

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

    testWidgets('pairwise plan lists every debt when simplify is off',
        (t) async {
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

  group('Home groups card', () {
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
          groupPositionsProvider.overrideWith((ref) => Stream.value(const {})),
          dashboardStatsProvider
              .overrideWith((ref) => Stream.value(s ?? stats())),
        ];

    setUp(() => SharedPreferences.setMockInitialValues({}));

    testWidgets('hidden with no groups', (t) async {
      await t.pumpWidget(host(const Scaffold(body: GroupsSummaryCard()),
          overrides: o(signedIn: true, groups: const [])));
      await t.pumpAndSettle();
      expect(find.text('Groups'), findsNothing);
    });

    testWidgets('hidden when signed out', (t) async {
      await t.pumpWidget(host(const Scaffold(body: GroupsSummaryCard()),
          overrides: o(signedIn: false, groups: [groupRow('g1', 'X')])));
      await t.pumpAndSettle();
      expect(find.text('Groups'), findsNothing);
    });

    testWidgets('shows owed and owe lines', (t) async {
      await t.pumpWidget(host(const Scaffold(body: GroupsSummaryCard()),
          overrides: o(
              signedIn: true,
              groups: [groupRow('g1', 'X')],
              s: stats(owed: 80000, owe: 20000))));
      await t.pumpAndSettle();
      expect(find.text('Groups'), findsOneWidget);
      expect(find.textContaining("You're owed"), findsOneWidget);
      expect(find.textContaining('You owe'), findsOneWidget);
    });
  });
}
