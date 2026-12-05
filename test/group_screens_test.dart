import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/balances.dart';
import 'package:xpense_traker/core/category_icons.dart';
import 'package:xpense_traker/core/currency.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/account/data/account_providers.dart';
import 'package:xpense_traker/features/groups/data/group_providers.dart';
import 'package:xpense_traker/features/groups/ui/group_detail_page.dart';
import 'package:xpense_traker/features/groups/ui/group_ledger.dart';
import 'package:xpense_traker/features/groups/ui/group_widgets.dart';
import 'package:xpense_traker/features/groups/ui/settle_up_sheet.dart';

/// Flat 4B: me (m1, owner), Ali, Sara. I paid 3,000 for Dinner split three
/// ways (1,000 each), so Ali and Sara each owe me 1,000.
Future<AppDatabase> seed() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.upsertGroupFromServer(
    GroupsCompanion(
      id: const Value('g1'),
      name: const Value('Flat 4B'),
      currency: const Value('PKR'),
      joinCode: const Value('ABCDEFGHJ'),
      updatedAt: Value(DateTime(2026)),
    ),
  );
  for (final (id, name, role) in [
    ('m1', 'Saran', 'owner'),
    ('m2', 'Ali', 'member'),
    ('m3', 'Sara', 'member'),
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
  await db.setMyMemberId('g1', 'm1');
  await db.saveGroupExpense(
    expense: GroupExpensesCompanion.insert(
      id: 'e1',
      groupId: 'g1',
      paidByMemberId: 'm1',
      amountMinor: 300000,
      description: const Value('Dinner at Monal'),
      categoryName: const Value('Dining'),
      occurredAt: DateTime.now(),
      splitMode: 'equal',
      createdByMemberId: 'm1',
      updatedByMemberId: 'm1',
    ),
    shares: {'m1': 100000, 'm2': 100000, 'm3': 100000},
    myMemberId: 'm1',
  );
  return db;
}

Widget host(
  AppDatabase db,
  Widget child, {
  bool dark = false,
  String? userId = 'u-m1',
  bool signedIn = false,
}) => ProviderScope(
  overrides: [
    if (signedIn) ...[
      supabaseEnabledProvider.overrideWithValue(true),
      isSignedInProvider.overrideWithValue(true),
    ],
    databaseProvider.overrideWithValue(db),
    groupRealtimeProvider.overrideWith((ref, id) {}),
    // Signed in as Saran (m1) unless a test says otherwise.
    currentUserIdProvider.overrideWithValue(userId),
  ],
  child: MaterialApp(
    theme: buildAppTheme(),
    darkTheme: buildDarkAppTheme(),
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    home: child,
  ),
);

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Unmounts and lets drift's stream-cancel timers run out.
Future<void> finish(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(milliseconds: 100));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('ledger: effect is paid minus share', () {
    final e = GroupExpenseRow(
      id: 'e',
      groupId: 'g',
      paidByMemberId: 'a',
      amountMinor: 900,
      occurredAt: DateTime(2026),
      splitMode: 'equal',
      createdByMemberId: 'a',
      updatedByMemberId: 'a',
      updatedAt: DateTime(2026),
    );
    final l = GroupLedger(
      expenses: [e],
      shares: {
        'e': {'a': 300, 'b': 300, 'c': 300},
      },
      settlements: const [],
    );
    expect(l.effectOn(e, 'a'), 600);
    expect(l.effectOn(e, 'b'), -300);
    expect(l.effectOn(e, 'z'), 0);
    expect(l.involves(e, 'z'), isFalse);
    expect(l.spent, 900);
    expect(l.paidBy('a'), 900);
    expect(l.shareOf('b'), 300);
  });

  for (final dark in [false, true]) {
    testWidgets('group detail: hero, category glyph, expense drawer '
        '(${dark ? 'dark' : 'light'}, text scale 1.3)', (t) async {
      final db = await seed();
      await t.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            textScaler: TextScaler.linear(1.3),
          ),
          child: host(db, const GroupDetailPage(groupId: 'g1'), dark: dark),
        ),
      );
      await settle(t);

      expect(find.text('Flat 4B'), findsWidgets);
      expect(find.text('You’re owed'), findsOneWidget);
      expect(find.text('Settle up'), findsOneWidget);
      expect(find.text('Remind 2'), findsOneWidget);
      // Audit #3: the row's glyph comes from the synced category name.
      expect(find.byIcon(iconForCategory('Dining')), findsOneWidget);
      expect(find.text('you lent'), findsOneWidget);

      // Member nets are never cut, whatever the text scale.
      for (final s in ['+Rs 2,000', '−Rs 1,000']) {
        expect(find.text(s), findsWidgets);
      }
      // "your share Rs 1,000" never breaks between the symbol and digits.
      expect(
        find.textContaining('your\u00A0share\u00A0Rs\u00A01,000'),
        findsOneWidget,
      );

      await t.tap(find.text('Dinner at Monal'));
      await settle(t);
      expect(find.text('Delete for everyone'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.textContaining('Split · 3 people'), findsOneWidget);
      expect(t.takeException(), isNull);
      await finish(t);
      await db.close();
    });
  }

  testWidgets('settle flow from outside asks which group first', (t) async {
    final db = await seed();
    await t.pumpWidget(
      host(
        db,
        Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () => showSettleUpDrawer(c),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await settle(t);
    expect(find.text('Which group?'), findsOneWidget);
    await t.tap(find.text('Flat 4B'));
    await settle(t);
    expect(find.text('Ali pays you'), findsOneWidget);
    expect(find.text('Sara pays you'), findsOneWidget);
    await t.tap(find.text('Ali pays you'));
    await settle(t);
    expect(find.text('Hold to confirm'), findsOneWidget);
    expect(
      find.text('Full balance · edit to record part of it'),
      findsOneWidget,
    );
    // No payment-method chips: settlements have nowhere to store one.
    expect(find.text('JazzCash'), findsNothing);
    // The prefilled amount is grouped like every other figure.
    expect(find.widgetWithText(TextField, '1,000'), findsOneWidget);
    await finish(t);
    await db.close();
  });

  testWidgets('another account’s cached group is read-only', (t) async {
    final db = await seed();
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      host(
        db,
        const GroupDetailPage(groupId: 'g1'),
        userId: 'u-other',
        signedIn: true,
      ),
    );
    await settle(t);
    expect(find.text('Flat 4B'), findsWidgets);
    expect(find.text('Settle up'), findsNothing);
    expect(find.byTooltip('Add expense'), findsNothing);
    expect(find.textContaining('belongs to another account'), findsOneWidget);
    await t.tap(find.text('Dinner at Monal'));
    await settle(t);
    expect(find.text('Delete for everyone'), findsNothing);
    expect(find.text('Edit'), findsNothing);
    await finish(t);
    await db.close();
  });
  testWidgets(
    'settle amount for a PKR debt with a fraction is whole and grouped',
    (t) async {
      final db = await seed();
      await t.pumpWidget(
        host(
          db,
          Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () => showSettleUpSheet(
                  c,
                  groupId: 'g1',
                  fromId: 'm2',
                  toId: 'm1',
                  fromName: 'Ali',
                  toName: 'You',
                  amountMinor: 325714,
                  currency: currencyByCode('PKR'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await settle(t);
      final field = find.byType(TextField);
      expect(t.widget<TextField>(field).controller!.text, '3,257');
      expect(
        find.text('Full balance · edit to record part of it'),
        findsOneWidget,
      );
      // Retyping the rounded balance still means the whole (exact) debt.
      await t.enterText(field, '3257');
      await settle(t);
      expect(t.widget<TextField>(field).controller!.text, '3,257');
      expect(
        find.text('Full balance · edit to record part of it'),
        findsOneWidget,
      );
      await t.enterText(field, '3000');
      await settle(t);
      expect(t.widget<TextField>(field).controller!.text, '3,000');
      expect(find.text('Part of Rs 3,257'), findsOneWidget);
      await finish(t);
      await db.close();
    },
  );

  test('suggested transfers sort largest first, stable on ties', () {
    const a = Transfer(from: 'h', to: 'me', amountMinor: 257143);
    const b = Transfer(from: 's', to: 'me', amountMinor: 188571);
    const c = Transfer(from: 'a', to: 'me', amountMinor: 325714);
    const d = Transfer(from: 'b', to: 'me', amountMinor: 188571);
    expect([a, b, c, d]..sort(compareTransfersLargestFirst), [c, a, d, b]);
  });
}
