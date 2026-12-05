import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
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
import 'package:xpense_traker/features/records/ui/add_record_sheet.dart';
import 'package:xpense_traker/features/records/ui/amount_keypad.dart';
import 'package:xpense_traker/features/records/ui/record_form_page.dart';
import 'package:xpense_traker/features/shared/island/island.dart';
import 'package:xpense_traker/features/shared/monogram_avatar.dart';

class _FixedCurrency extends CurrencyNotifier {
  _FixedCurrency(this.code);
  final String code;
  @override
  CurrencyOption build() => currencyByCode(code);
}

String _press(String keys, String code, {String start = ''}) {
  final c = currencyByCode(code);
  var t = start;
  // Multi-char keys are written in brackets: [00], [del], [clear].
  final re = RegExp(r'\[(\w+)\]|.');
  for (final m in re.allMatches(keys)) {
    t = applyKeypadKey(t, m.group(1) ?? m.group(0)!, c);
  }
  return t;
}

Future<void> _type(WidgetTester tester, String amount) async {
  for (final ch in amount.split('')) {
    final key = find.byKey(ValueKey('key-$ch'));
    if (key.evaluate().isEmpty) continue;
    await tester.ensureVisible(key);
    await tester.tap(key);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  group('keypad parsing follows the currency decimals', () {
    test('whole-unit currencies (PKR, JPY) have no fraction at all', () {
      for (final code in ['PKR', 'JPY']) {
        expect(_press('12.5', code), '125', reason: code);
        expect(_press('5[00]', code), '500', reason: code);
        expect(
          parseMoneyMinor(_press('5[00]', code), currencyByCode(code)),
          50000,
          reason: 'minor units are always 1/100, whatever the decimals',
        );
      }
    });

    test('two-decimal currencies stop at the second fraction digit', () {
      expect(_press('12.345', 'USD'), '12.34');
      expect(_press('12.5', 'USD'), '12.5');
      expect(
        parseMoneyMinor(_press('12.5', 'USD'), currencyByCode('USD')),
        1250,
      );
      // One separator only.
      expect(_press('1..2.', 'USD'), '1.2');
      // A leading "." reads as "0.".
      expect(_press('.5', 'USD'), '0.5');
      expect(parseMoneyMinor('0.5', currencyByCode('USD')), 50);
    });

    test('no leading zeros, "00" on nothing is nothing', () {
      expect(_press('0005', 'PKR'), '5');
      expect(_press('[00]', 'PKR'), '');
      expect(_press('0', 'PKR'), '0');
      expect(_press('0[00]7', 'PKR'), '7');
    });

    test('backspace and clear', () {
      expect(_press('123[del]', 'PKR'), '12');
      expect(_press('[del]', 'PKR'), '');
      expect(_press('12.3[del][del]', 'USD'), '12');
      expect(_press('[clear]', 'PKR', start: '999'), '');
    });

    test('caps the whole part so the amount stays exact', () {
      final long = '9' * (kMaxWholeDigits + 3);
      expect(_press(long, 'PKR').length, kMaxWholeDigits);
      expect(
        _press('9' * (kMaxWholeDigits - 1) + '[00]', 'PKR').length,
        kMaxWholeDigits,
      );
      // Still room for the fraction.
      expect(
        _press('${'9' * kMaxWholeDigits}.99', 'USD'),
        '${'9' * kMaxWholeDigits}.99',
      );
    });
  });

  group('the drawer', () {
    late AppDatabase db;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });
    tearDown(() => db.close());

    late ProviderContainer container;

    Future<void> pumpHost(
      WidgetTester tester, {
      String currency = 'PKR',
      bool signedIn = false,
      List<GroupRow> groups = const [],
      List<GroupMemberRow> members = const [],
      String? myId,
      Size size = const Size(800, 2000),
      double textScale = 1,
      bool dark = false,
      required Future<void> Function(BuildContext) open,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            currencyProvider.overrideWith(() => _FixedCurrency(currency)),
            supabaseEnabledProvider.overrideWithValue(signedIn),
            isSignedInProvider.overrideWithValue(signedIn),
            groupSyncServiceProvider.overrideWithValue(
              GroupSyncService(db: db, remote: null, currentUserId: () => null),
            ),
            // Static streams: a live drift stream leaves a close timer behind
            // when the tree is torn down.
            categoriesProvider.overrideWith((ref) => Stream.value(const [])),
            groupsProvider.overrideWith((ref) => Stream.value(groups)),
            // Signed in = a member of every group given.
            writableGroupIdsProvider.overrideWith(
              (ref) => Stream.value(
                signedIn ? {for (final g in groups) g.id} : const <String>{},
              ),
            ),
            groupMembersProvider.overrideWith(
              (ref, id) => Stream.value(members),
            ),
            myMemberIdProvider.overrideWith((ref, id) => Stream.value(myId)),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            darkTheme: buildDarkAppTheme(),
            themeMode: dark ? ThemeMode.dark : ThemeMode.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: Builder(
              builder: (context) {
                container = ProviderScope.containerOf(context);
                return Scaffold(
                  body: TextButton(
                    onPressed: () => open(context),
                    child: const Text('open'),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Future<void> settleDb(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    /// Unmounts the app inside the test body, so drift's stream-close timers
    /// fire before the pending-timer check runs.
    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
    }

    String islandText() {
      final s = container.read(islandProvider);
      return s is IslandSaved ? '${s.title} · ${s.subtitle}' : s.toString();
    }

    testWidgets('initialType preselects; Save writes the record and shows the '
        'island', (tester) async {
      await pumpHost(
        tester,
        open: (c) => openAddRecordSheet(c, initialType: RecordType.income),
      );
      expect(find.text('New income'), findsOneWidget);

      // Save is off until there is an amount.
      FilledButton save() => tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Save'),
      );
      expect(save().onPressed, isNull);
      await _type(tester, '4800');
      expect(save().onPressed, isNotNull);

      await tester.tap(find.text('Save'));
      await settleDb(tester);
      final rows = await tester.runAsync(() => db.select(db.records).get());
      expect(rows!.single.type, RecordType.income);
      expect(rows.single.amountMinor, 480000);
      expect(find.text('New income'), findsNothing, reason: 'drawer closed');
      expect(
        islandText(),
        'Saved · ${formatMoney(480000, currencyByCode('PKR'))} Income',
      );
      await unmount(tester);
    });

    testWidgets('the first key press does not move the keypad', (tester) async {
      await pumpHost(tester,
          size: const Size(390, 844),
          open: (c) => openAddRecordSheet(c, initialType: RecordType.expense));
      expect(find.text('Enter an amount'), findsOneWidget);
      final key5 = find.byKey(const ValueKey('key-5'));
      final before = tester.getTopLeft(key5);
      await _type(tester, '4');
      // The hint is hidden but keeps its line, so nothing shifts.
      expect(tester.getTopLeft(key5), before);
      await unmount(tester);
    });

    testWidgets('the type segment switches to a loan, which needs a name', (
      tester,
    ) async {
      await pumpHost(tester, open: (c) => openAddRecordSheet(c));
      expect(find.text('New expense'), findsOneWidget);
      await tester.tap(find.text('Lent'));
      await tester.pumpAndSettle();
      expect(find.text('New loan given'), findsOneWidget);

      await _type(tester, '250');
      FilledButton save() => tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Save'),
      );
      expect(save().onPressed, isNull, reason: 'no counterparty yet');
      await tester.enterText(
        find.byKey(const ValueKey('record-counterparty')),
        'Ali',
      );
      await tester.pumpAndSettle();
      expect(save().onPressed, isNotNull);

      await tester.tap(find.text('Save'));
      await settleDb(tester);
      final r = (await tester.runAsync(
        () => db.select(db.records).get(),
      ))!.single;
      expect(r.type, RecordType.loanGiven);
      expect(r.counterparty, 'Ali');
      expect(r.amountMinor, 25000);
      expect(r.categoryId, isNull);
      await unmount(tester);
    });

    testWidgets('Split… grows to step 2 and Back returns; saving the split '
        'writes the group expense and my mirror', (tester) async {
      final seeded = await tester.runAsync(() async {
        final gid = await db.createGroupLocal(
          name: 'Flat 4B',
          currency: 'PKR',
          ownerUserId: 'u1',
          ownerDisplayName: 'Me',
          placeholderNames: ['Ali', 'Sara', 'Hamza'],
        );
        return (
          await db.groupById(gid),
          await db.select(db.groupMembers).get(),
        );
      });
      final (group, members) = seeded!;
      final myId = group!.myMemberId!;
      await pumpHost(
        tester,
        signedIn: true,
        groups: [group],
        members: members,
        myId: myId,
        open: (c) => openAddRecordSheet(c),
      );
      await _type(tester, '4800');
      await tester.tap(find.byTooltip('Split with group'));
      await tester.pumpAndSettle();
      final pkr = currencyByCode('PKR');
      expect(find.text('Split ${formatMoney(480000, pkr)}'), findsOneWidget);
      expect(find.text('Equal'), findsOneWidget);
      expect(
        find.textContaining('you lent ${formatMoney(360000, pkr)}'),
        findsOneWidget,
      );

      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(find.text('New expense'), findsOneWidget);
      // The split stays on: step 1 shows its card and saves as a split.
      expect(find.text('Split with Flat 4B'), findsOneWidget);
      await tester.tap(find.text('Split with Flat 4B'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save split'));
      await settleDb(tester);
      final r = await tester.runAsync(
        () async => (
          await db.select(db.groupExpenses).get(),
          await (db.select(
            db.records,
          )..where((x) => x.groupExpenseId.isNotNull())).get(),
        ),
      );
      final (expenses, mirrors) = r!;
      expect(expenses.single.amountMinor, 480000);
      expect(expenses.single.paidByMemberId, myId);
      expect(mirrors.single.amountMinor, 120000);
      expect(
        islandText(),
        'Split with Flat 4B · you lent ${formatMoney(360000, pkr)}',
      );
      await unmount(tester);
    });

    testWidgets('startWithSplit opens the keypad with the split on',
        (tester) async {
      final group = GroupRow(
        id: 'g1',
        name: 'Friends',
        currency: 'PKR',
        simplifyDebts: false,
        updatedAt: DateTime(2026),
        myMemberId: 'me',
      );
      GroupMemberRow m(String id, String name) => GroupMemberRow(
        id: id,
        groupId: 'g1',
        displayName: name,
        role: 'member',
        updatedAt: DateTime(2026),
      );
      await pumpHost(
        tester,
        signedIn: true,
        groups: [group],
        members: [m('me', 'Me'), m('a', 'Ali')],
        myId: 'me',
        open: (c) => openAddRecordSheet(c, startWithSplit: true),
      );
      // The keypad step, not the split step: there is nothing to divide yet.
      expect(find.text('New expense'), findsOneWidget);
      expect(find.text('Split with Friends'), findsOneWidget);
      expect(find.text('Save split'), findsOneWidget);
      expect(find.text('Equally among 2'), findsOneWidget);

      await tester.tap(find.text('Split with Friends'));
      await tester.pumpAndSettle();

      // Shares mode: a tap on an avatar cycles that person's weight, and the
      // weight shows on the avatar.
      await tester.tap(find.text('Shares'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ali'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('split-weight-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('split-weight-1')), findsOneWidget);
      // A bottom-right corner badge, off the centred initial (it used to sit
      // on the top edge and cover the letter).
      final badgeKey = find.byKey(const ValueKey('split-weight-2'));
      final strip = find
          .ancestor(of: badgeKey, matching: find.byType(Stack))
          .first;
      final badge = tester.getRect(badgeKey);
      final avatar = tester.getRect(find
          .descendant(of: strip, matching: find.byType(MonogramAvatar))
          .first);
      final initial = tester.getRect(find
          .descendant(
              of: strip,
              matching: find.descendant(
                  of: find.byType(MonogramAvatar),
                  matching: find.byType(Text)))
          .first);
      // The test font's glyphs are full squares, so the badge may graze the
      // initial's line box at the corner; its centre must sit below and to
      // the right of the letter.
      expect(badge.center.dx, greaterThan(initial.right),
          reason: 'badge $badge sits over the initial $initial');
      expect(badge.center.dy, greaterThan(initial.bottom),
          reason: 'badge $badge sits over the initial $initial');
      expect(badge.bottom, greaterThan(avatar.bottom));
      expect(badge.right, greaterThan(avatar.right));
      // The proportion bar paints (it used to lay out 0dp tall).
      expect(tester.getSize(find.byType(ProportionBar)).height, greaterThan(0));
      final segs = find.descendant(
          of: find.byType(ProportionBar), matching: find.byType(DecoratedBox));
      expect(segs, findsNWidgets(2));
      expect(tester.getSize(segs.first).height, greaterThan(0));
      await unmount(tester);
    });

    testWidgets('editing a project-payment income keeps the payment in sync', (
      tester,
    ) async {
      final record = await tester.runAsync(() async {
        await db.upsertProject(
          ProjectsCompanion.insert(
            id: const Value('p1'),
            name: 'Bakery app',
            totalAmountMinor: 1000000,
            startDate: DateTime(2026),
          ),
        );
        await db.addProjectPayment(
          projectId: 'p1',
          projectName: 'Bakery app',
          amountMinor: 300000,
          paidAt: DateTime(2026, 2),
        );
        return (await db.select(db.records).get()).single;
      });
      expect(record!.projectPaymentId, isNotNull);
      await pumpHost(
        tester,
        open: (c) =>
            openRecordForm(c, type: RecordType.income, existing: record),
      );
      expect(find.text('Edit income'), findsOneWidget);
      // Edits keep their type: no segment.
      expect(find.text('Borrowed'), findsNothing);
      expect(
        tester.widget<AmountDisplay>(find.byType(AmountDisplay)).text,
        '3000',
      );

      await tester.longPress(find.byKey(const ValueKey('key-del')));
      await tester.pumpAndSettle();
      await _type(tester, '3500');
      await tester.tap(find.text('Save changes'));
      await settleDb(tester);
      final payment = (await tester.runAsync(
        () => db.select(db.projectPayments).get(),
      ))!.single;
      expect(payment.amountMinor, 350000);
      final rec = (await tester.runAsync(
        () => db.select(db.records).get(),
      ))!.single;
      expect(rec.amountMinor, 350000);
      await unmount(tester);
    });

    for (final dark in [false, true]) {
      testWidgets('no overflow on a phone at 1.3x text (dark: $dark)', (
        tester,
      ) async {
        final group = GroupRow(
          id: 'g1',
          name: 'Flat 4B with a long name',
          currency: 'PKR',
          simplifyDebts: false,
          updatedAt: DateTime(2026),
          myMemberId: 'me',
        );
        GroupMemberRow m(String id, String name) => GroupMemberRow(
          id: id,
          groupId: 'g1',
          displayName: name,
          role: 'member',
          updatedAt: DateTime(2026),
        );
        await pumpHost(
          tester,
          size: const Size(390, 844),
          textScale: 1.3,
          dark: dark,
          signedIn: true,
          groups: [group],
          members: [
            m('me', 'Me'),
            m('a', 'Ali Raza'),
            m('b', 'Sara Khan'),
            m('c', 'Hamza'),
            m('d', 'Zainab'),
          ],
          myId: 'me',
          open: (c) => openAddRecordSheet(c),
        );
        await _type(tester, '4800');
        await tester.tap(find.text('Borrowed'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Expense'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Split with group'));
        await tester.pumpAndSettle();
        // The proportion bar spans the step, one segment per person.
        final bar = find.byType(ProportionBar);
        expect(bar, findsOneWidget);
        expect(tester.getSize(bar).width, greaterThan(200));
        final segments = find.descendant(
          of: bar,
          matching: find.byType(DecoratedBox),
        );
        expect(segments, findsNWidgets(5));
        for (final s in segments.evaluate()) {
          expect(
            (s.renderObject! as RenderBox).size.height,
            greaterThan(0),
            reason: 'a segment that lays out 0dp tall paints nothing',
          );
        }
        for (final mode in ['Shares', 'Exact', '%', 'Equal']) {
          await tester.tap(find.text(mode));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        await unmount(tester);
      });
    }

    testWidgets('a screen reader can press the keypad and the date chip', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpHost(tester, open: (c) => openAddRecordSheet(c));
      final owner = tester.binding.renderViews.first.owner!.semanticsOwner!;
      void act(Finder f, SemanticsAction a) {
        final node = tester.getSemantics(f);
        expect(node.getSemanticsData().hasAction(a), isTrue);
        owner.performAction(node.id, a);
      }

      act(find.byKey(const ValueKey('key-4')), SemanticsAction.tap);
      act(find.byKey(const ValueKey('key-2')), SemanticsAction.tap);
      await tester.pumpAndSettle();
      String typed() => tester
          .widget<AmountDisplay>(find.byKey(const ValueKey('record-amount')))
          .text;
      expect(typed(), '42');
      act(
        find.byKey(const ValueKey('key-${KeypadKeys.backspace}')),
        SemanticsAction.longPress,
      );
      await tester.pumpAndSettle();
      expect(typed(), '');

      final date = find.bySemanticsLabel(RegExp('^Date, '));
      expect(
        tester
            .getSemantics(date)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
      handle.dispose();
      await unmount(tester);
    });

    testWidgets('SplitEditor seeds Exact from an even split', (tester) async {
      SplitDraft draft = SplitDraft.equal(['a', 'b']);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => SplitEditor(
                totalMinor: 100000,
                members: const [
                  SplitMember('a', 'Ali'),
                  SplitMember('b', 'Bea'),
                ],
                currency: currencyByCode('PKR'),
                draft: draft,
                onChanged: (d) => setState(() => draft = d),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Exact'));
      await tester.pumpAndSettle();
      expect(draft.mode, SplitMode.exact);
      expect(draft.values, {'a': 50000, 'b': 50000});
      // Tapping a person with a value clears it; tapping again gives them the
      // rest.
      await tester.tap(find.text('Bea').first);
      await tester.pumpAndSettle();
      expect(draft.values['b'], 0);
      await tester.tap(find.text('Bea').first);
      await tester.pumpAndSettle();
      expect(draft.values['b'], 50000);
    });
  });
}
