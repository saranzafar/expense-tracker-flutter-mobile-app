import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/currency.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/settings_repo.dart';
import 'package:xpense_traker/features/account/data/account_providers.dart';
import 'package:xpense_traker/features/groups/data/group_providers.dart';
import 'package:xpense_traker/features/groups/data/group_sync.dart';
import 'package:xpense_traker/features/groups/ui/split_editor_sheet.dart';
import 'package:xpense_traker/features/records/ui/record_form_page.dart';
import 'package:xpense_traker/features/records/ui/records_list_page.dart';

class _FixedCurrency extends CurrencyNotifier {
  _FixedCurrency(this.code);
  final String code;
  @override
  CurrencyOption build() => currencyByCode(code);
}

final _now = DateTime(2026, 6, 1);

GroupRow _group(String currency) => GroupRow(
      id: 'g1',
      name: 'Friends',
      currency: currency,
      simplifyDebts: false,
      updatedAt: _now,
      myMemberId: 'me',
    );

GroupMemberRow _member(String id, String name) => GroupMemberRow(
      id: id,
      groupId: 'g1',
      userId: id == 'me' ? 'u1' : null,
      displayName: name,
      role: 'member',
      updatedAt: _now,
    );

final _members = [
  _member('me', 'Me'),
  _member('a', 'Ali'),
  _member('b', 'Bea'),
  _member('c', 'Cy'),
  _member('d', 'Dee'),
];

void main() {
  late AppDatabase db;

  // Tests that let real time pass (runAsync) would otherwise try to download
  // the app font and fail on the 400 the test binding returns.
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  List<Override> overrides({
    bool signedIn = true,
    bool withGroup = true,
    String currency = 'PKR',
    String groupCurrency = 'PKR',
  }) =>
      [
        databaseProvider.overrideWithValue(db),
        currencyProvider.overrideWith(() => _FixedCurrency(currency)),
        supabaseEnabledProvider.overrideWithValue(true),
        isSignedInProvider.overrideWithValue(signedIn),
        groupSyncServiceProvider.overrideWithValue(GroupSyncService(
            db: db, remote: null, currentUserId: () => null)),
        categoriesProvider.overrideWith((ref) => Stream.value(const [])),
        groupsProvider.overrideWith((ref) =>
            Stream.value(withGroup ? [_group(groupCurrency)] : const [])),
        groupMembersProvider
            .overrideWith((ref, id) => Stream.value(_members)),
        myMemberIdProvider.overrideWith((ref, id) => Stream.value('me')),
      ];

  Future<void> pumpForm(WidgetTester tester, List<Override> o) async {
    await tester.pumpWidget(ProviderScope(
      overrides: o,
      child: MaterialApp(
        theme: buildAppTheme(),
        home: const RecordFormPage(type: RecordType.expense),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('split section', () {
    testWidgets('defaults to equal among everyone and tracks the amount',
        (tester) async {
      await pumpForm(tester, overrides());
      expect(find.text('Split with group'), findsOneWidget);
      // Off by default: no summary yet.
      expect(find.textContaining('Equally among'), findsNothing);

      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Equally among 5'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, '1000');
      await tester.pumpAndSettle();
      final owe = formatMoney(20000, currencyByCode('PKR'));
      expect(find.text('Equally among 5 · you owe $owe'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, '500');
      await tester.pumpAndSettle();
      expect(
          find.text(
              'Equally among 5 · you owe ${formatMoney(10000, currencyByCode('PKR'))}'),
          findsOneWidget);
    });

    testWidgets('is hidden when signed out', (tester) async {
      await pumpForm(tester, overrides(signedIn: false));
      expect(find.text('Split with group'), findsNothing);
    });

    testWidgets('is hidden with no group, or only a foreign-currency group',
        (tester) async {
      await pumpForm(tester, overrides(withGroup: false));
      expect(find.text('Split with group'), findsNothing);
      await pumpForm(tester, overrides(groupCurrency: 'EUR'));
      expect(find.text('Split with group'), findsNothing);
    });

    testWidgets('is hidden for income', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: overrides(),
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const RecordFormPage(type: RecordType.income),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Split with group'), findsNothing);
    });

    testWidgets('a preset group opens with the toggle on', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: overrides(),
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const RecordFormPage(
              type: RecordType.expense, presetGroupId: 'g1'),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Equally among 5'), findsOneWidget);
    });
  });

  group('amount parsing in the form', () {
    testWidgets('decimals are accepted and stored as exact minor units',
        (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: overrides(currency: 'USD', groupCurrency: 'USD'),
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        const RecordFormPage(type: RecordType.expense))),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // A third fraction digit is refused by the input formatter.
      await tester.enterText(find.byType(TextFormField).first, '12.345');
      expect(
          (tester.widget(find.byType(TextFormField).first) as TextFormField)
              .controller!
              .text,
          isNot('12.345'));

      await tester.enterText(find.byType(TextFormField).first, '12.5');
      await tester.tap(find.text('Save'));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      final rows = await tester.runAsync(() => db.select(db.records).get());
      expect(rows, hasLength(1));
      expect(rows!.single.amountMinor, 1250);
    });

    testWidgets('whole-unit currencies stay digits only', (tester) async {
      await pumpForm(tester, overrides());
      await tester.enterText(find.byType(TextFormField).first, '12.5');
      expect(
          (tester.widget(find.byType(TextFormField).first) as TextFormField)
              .controller!
              .text,
          '125');
    });
  });

  group('split editor sheet', () {
    final pkr = currencyByCode('PKR');
    final people = [
      const SplitMember('a', 'Ali'),
      const SplitMember('b', 'Bea'),
      const SplitMember('c', 'Cy'),
    ];

    Future<void> openSheet(
      WidgetTester tester, {
      required SplitDraft initial,
      required void Function(SplitDraft?) onResult,
    }) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => onResult(await showSplitEditor(
                context,
                totalMinor: 100000,
                members: people,
                currency: pkr,
                initial: initial,
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    FilledButton done(WidgetTester tester) =>
        tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Done'));

    testWidgets('Done is disabled until the amounts add up', (tester) async {
      SplitDraft? result;
      var called = false;
      await openSheet(
        tester,
        initial: const SplitDraft(
          mode: SplitMode.exact,
          values: {'a': 20000, 'b': 30000, 'c': 45000},
        ),
        onResult: (r) {
          called = true;
          result = r;
        },
      );
      expect(find.text('${formatMoney(5000, pkr)} left to assign'),
          findsOneWidget);
      expect(done(tester).onPressed, isNull);

      await tester.enterText(find.byKey(const ValueKey('exact-c')), '500');
      await tester.pumpAndSettle();
      expect(find.text('Adds up'), findsOneWidget);
      expect(done(tester).onPressed, isNotNull);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(called, isTrue);
      expect(result!.mode, SplitMode.exact);
      expect(result!.values['c'], 50000);
    });

    testWidgets('equal mode needs at least one person', (tester) async {
      await openSheet(
        tester,
        initial: SplitDraft.equal(['a', 'b', 'c']),
        onResult: (_) {},
      );
      expect(find.text('Adds up'), findsOneWidget);
      for (final n in ['Ali', 'Bea', 'Cy']) {
        await tester.tap(find.text(n));
      }
      await tester.pumpAndSettle();
      expect(find.text('Pick at least one person'), findsOneWidget);
      expect(done(tester).onPressed, isNull);
    });
  });

  group('saving a split', () {
    testWidgets('writes the expense, shares, my mirror and one outbox op',
        (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final seeded = await tester.runAsync(() async {
        final gid = await db.createGroupLocal(
          name: 'Friends',
          currency: 'PKR',
          ownerUserId: 'u1',
          ownerDisplayName: 'Me',
          placeholderNames: ['A', 'B', 'C', 'D'],
        );
        return (
          await db.groupById(gid),
          await db.select(db.groupMembers).get(),
        );
      });
      final (group, ms) = seeded!;
      final myId = group!.myMemberId!;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...overrides(),
          groupsProvider.overrideWith((ref) => Stream.value([group])),
          groupMembersProvider.overrideWith((ref, id) => Stream.value(ms)),
          myMemberIdProvider.overrideWith((ref, id) => Stream.value(myId)),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        const RecordFormPage(type: RecordType.expense))),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '1000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }

      final r = await tester.runAsync(() async => (
            await db.select(db.groupExpenses).get(),
            await db.select(db.expenseShares).get(),
            await (db.select(db.records)
                  ..where((x) => x.groupExpenseId.isNotNull()))
                .get(),
            (await db.sendableOps()).map((o) => o.kind).toList(),
          ));
      final (expenses, shares, mirrors, ops) = r!;
      expect(expenses.single.amountMinor, 100000);
      expect(expenses.single.paidByMemberId, myId);
      expect(expenses.single.splitMode, 'equal');
      expect(shares, hasLength(5));
      expect(shares.fold<int>(0, (a, b) => a + b.owedMinor), 100000);
      expect(mirrors.single.amountMinor, 20000);
      expect(ops, ['createGroup', 'upsertExpense']);
    });
  });

  group('editing a mirrored record', () {
    testWidgets('loads the whole bill, shows who edited, deletes for everyone',
        (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final mine = RecordRow(
        id: 'r1',
        amountMinor: 50000,
        type: RecordType.expense,
        occurredAt: _now,
        createdAt: _now,
        returned: false,
        groupExpenseId: 'e1',
      );
      final expense = GroupExpenseRow(
        id: 'e1',
        groupId: 'g1',
        paidByMemberId: 'a',
        amountMinor: 100000,
        occurredAt: _now,
        splitMode: 'equal',
        createdByMemberId: 'a',
        updatedByMemberId: 'a',
        updatedAt: DateTime.now().subtract(const Duration(hours: 2)),
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          ...overrides(),
          groupExpenseByIdProvider
              .overrideWith((ref, id) => Future.value(expense)),
          groupSharesForExpenseProvider.overrideWith((ref, id) => Stream.value([
                ExpenseShareRow(expenseId: 'e1', memberId: 'me', owedMinor: 50000),
                ExpenseShareRow(expenseId: 'e1', memberId: 'a', owedMinor: 50000),
              ])),
        ],
        child: MaterialApp(
          theme: buildAppTheme(),
          home: RecordFormPage(type: RecordType.expense, existing: mine),
        ),
      ));
      await tester.pumpAndSettle();

      // The amount is the whole bill (1000), not my share (500).
      expect(
          (tester.widget(find.byType(TextFormField).first) as TextFormField)
              .controller!
              .text,
          '1000');
      expect(find.text('Edited by Ali · 2h ago'), findsOneWidget);
      expect(find.byTooltip('Delete for everyone'), findsOneWidget);
      expect(find.text('Equally among 2 · you owe ${formatMoney(50000, currencyByCode('PKR'))}'),
          findsOneWidget);
      // The group can't be changed from here.
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);

      await tester.tap(find.byTooltip('Delete for everyone'));
      await tester.pumpAndSettle();
      expect(find.text('Delete for everyone?'), findsOneWidget);
    });
  });

  group('swipe to delete a shared expense', () {
    testWidgets('is refused with a message and the row stays', (tester) async {
      final mirrored = RecordRow(
        id: 'r1',
        amountMinor: 20000,
        type: RecordType.expense,
        description: 'Dinner',
        occurredAt: _now,
        createdAt: _now,
        returned: false,
        groupExpenseId: 'e1',
      );
      final plain = RecordRow(
        id: 'r2',
        amountMinor: 1000,
        type: RecordType.expense,
        description: 'Coffee',
        occurredAt: _now,
        createdAt: _now,
        returned: false,
      );
      final scoped = [
        databaseProvider.overrideWithValue(db),
        filteredRecordsProvider
            .overrideWith((ref, q) => Stream.value([mirrored, plain])),
        filteredTotalsProvider.overrideWith((ref, q) => Stream.value(
            const RecordsTotals(incomeMinor: 0, expenseMinor: 21000))),
        categoriesProvider.overrideWith((ref) => Stream.value(const [])),
      ];
      await tester.pumpWidget(ProviderScope(
        key: const ValueKey('scope'),
        overrides: scoped,
        child: MaterialApp(
          theme: buildAppTheme(),
          home: const RecordsListPage(),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Dinner'), findsOneWidget);

      await tester.drag(find.text('Dinner'), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(
          find.text('Shared expense — open it to edit or delete for everyone'),
          findsOneWidget);
      expect(find.text('Dinner'), findsOneWidget);
      // No confirm dialog for the refused swipe.
      expect(find.text('Delete record?'), findsNothing);

      // Let the snackbar time out, and unmount the page while its provider
      // scope is still alive (the page reads a provider in dispose()).
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpWidget(ProviderScope(
        key: const ValueKey('scope'),
        overrides: scoped,
        child: const SizedBox(),
      ));
    });
  });
}
