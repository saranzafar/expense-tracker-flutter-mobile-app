import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:xpense_traker/features/records/ui/amount_keypad.dart';
import 'package:xpense_traker/features/records/ui/record_form_page.dart';
import 'package:xpense_traker/features/records/ui/split_section.dart';
import 'package:xpense_traker/features/records/data/activity_data.dart';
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

/// Types [amount] on the record form's keypad. A key the keypad doesn't have
/// (the "." for a whole-unit currency) is skipped, as a user couldn't press it.
Future<void> typeAmount(WidgetTester tester, String amount) async {
  for (final ch in amount.split('')) {
    final key = find.byKey(ValueKey('key-$ch'));
    if (key.evaluate().isEmpty) continue;
    await tester.ensureVisible(key);
    await tester.tap(key);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

/// Clears the keypad amount (long-press on backspace).
Future<void> clearAmount(WidgetTester tester) async {
  final del = find.byKey(const ValueKey('key-del'));
  await tester.ensureVisible(del);
  await tester.longPress(del);
  await tester.pumpAndSettle();
}

/// The text typed into the record form's amount.
String amountText(WidgetTester tester) =>
    tester.widget<AmountDisplay>(find.byType(AmountDisplay)).text;

/// The "Split…" button of the record form (labelled "Split with group").
final splitButton = find.byTooltip('Split with group');

void main() {
  late AppDatabase db;

  // Tests that let real time pass (runAsync) would otherwise try to download
  // the app font and fail on the 400 the test binding returns.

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
        // Signed in as u1, the "me" member of g1.
        writableGroupIdsProvider.overrideWith((ref) => Stream.value(
            signedIn && withGroup ? const {'g1'} : const <String>{})),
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

  group('split summary', () {
    final pkr = currencyByCode('PKR');
    final d = SplitDraft.equal(['me', 'a', 'b', 'c']);
    test('follows the payer: you lent when you paid, you owe when not', () {
      expect(splitModeSummary(d, 480000, 'me', pkr),
          'Equally among 4 · you lent ${formatMoney(360000, pkr)}');
      expect(splitModeSummary(d, 480000, 'me', pkr, paidById: 'me'),
          'Equally among 4 · you lent ${formatMoney(360000, pkr)}');
      expect(splitModeSummary(d, 480000, 'me', pkr, paidById: 'a'),
          'Equally among 4 · you owe ${formatMoney(120000, pkr)}');
    });
  });

  group('split section', () {
    testWidgets('defaults to equal among everyone and tracks the amount',
        (tester) async {
      await pumpForm(tester, overrides());
      expect(splitButton, findsOneWidget);
      // Off by default: no summary yet.
      expect(find.textContaining('Equally among'), findsNothing);

      await tester.tap(splitButton);
      await tester.pumpAndSettle();
      expect(find.text('Equally among 5'), findsOneWidget);

      // The amount is typed on step 1; the split card there tracks it.
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      await typeAmount(tester, '1000');
      // Paid by you (the default): the card says what the others owe you,
      // the same as the split step's outcome line.
      final lent = formatMoney(80000, currencyByCode('PKR'));
      expect(find.text('Equally among 5 · you lent $lent'), findsOneWidget);

      await clearAmount(tester);
      await typeAmount(tester, '500');
      expect(
          find.text(
              'Equally among 5 · you lent ${formatMoney(40000, currencyByCode('PKR'))}'),
          findsOneWidget);
    });

    testWidgets('is hidden when signed out', (tester) async {
      await pumpForm(tester, overrides(signedIn: false));
      expect(splitButton, findsNothing);
    });

    testWidgets('is hidden with no group, or only a foreign-currency group',
        (tester) async {
      await pumpForm(tester, overrides(withGroup: false));
      expect(splitButton, findsNothing);
      await pumpForm(tester, overrides(groupCurrency: 'EUR'));
      expect(splitButton, findsNothing);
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
      expect(splitButton, findsNothing);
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

      // A third fraction digit is refused by the keypad.
      await typeAmount(tester, '12.345');
      expect(amountText(tester), isNot('12.345'));

      await clearAmount(tester);
      await typeAmount(tester, '12.5');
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
      await typeAmount(tester, '12.5');
      expect(amountText(tester), '125');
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
          writableGroupIdsProvider
              .overrideWith((ref) => Stream.value({group.id})),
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
      await typeAmount(tester, '1000');
      await tester.tap(splitButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save split'));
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
      expect(amountText(tester), '1000');
      expect(find.text('Edited by Ali · 2h ago'), findsOneWidget);
      expect(find.byTooltip('Delete for everyone'), findsOneWidget);
      expect(find.text('Equally among 2 · you owe ${formatMoney(50000, currencyByCode('PKR'))}'),
          findsOneWidget);
      // The group can't be changed from here: no way to turn the split off,
      // and the group chip on the split step is disabled.
      expect(find.byTooltip("Don't split"), findsNothing);
      await tester.tap(find.textContaining('Split with'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<PopupMenuButton<String>>(find.descendant(
                  of: find.byKey(const ValueKey('split-group')),
                  matching: find.byType(PopupMenuButton<String>)))
              .enabled,
          isFalse);
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Delete for everyone'));
      await tester.pumpAndSettle();
      expect(find.text('Delete for everyone?'), findsOneWidget);
    });
  });

  group('swipe to delete a shared expense', () {
    testWidgets('offers Open in group instead of Delete, and the row stays',
        (tester) async {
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
        recordMirrorsProvider.overrideWith((ref) => Stream.value(const {
              'e1': RecordMirror(
                  groupId: 'g1',
                  groupName: 'Friends',
                  totalMinor: 80000,
                  currencyCode: 'PKR'),
            })),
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

      // Brief §6 activity: the mirror's left swipe is "Open in group", never
      // Delete (it used to refuse with a SnackBar). Drag past the threshold
      // to reveal it, then back short of it so nothing commits.
      final drag = await tester.startGesture(tester.getCenter(find.text('Dinner')));
      for (var i = 0; i < 6; i++) {
        await drag.moveBy(const Offset(-25, 0));
        await tester.pump();
      }
      expect(find.text('Open in group'), findsOneWidget);
      expect(find.text('Delete'), findsNothing);
      for (var i = 0; i < 6; i++) {
        await drag.moveBy(const Offset(25, 0));
        await tester.pump();
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.text('Dinner'), findsOneWidget);
      // No confirm dialog and no delete for a shared expense.
      expect(find.text('Delete record?'), findsNothing);
      final rows = await tester.runAsync(() => db.select(db.records).get());
      expect(rows, isEmpty, reason: 'nothing was written by the swipe');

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
