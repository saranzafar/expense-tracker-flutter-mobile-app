import 'package:drift/drift.dart' show Value;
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
import 'package:xpense_traker/features/groups/ui/group_detail_page.dart';
import 'package:xpense_traker/features/groups/ui/groups_page.dart';
import 'package:xpense_traker/features/home/ui/home_page.dart';
import 'package:xpense_traker/features/money/ui/money_page.dart';
import 'package:xpense_traker/features/people/ui/person_page.dart';
import 'package:xpense_traker/features/records/ui/records_list_page.dart';

/// Hide amounts (§7 #16): with balanceHiddenProvider on, no figure from the
/// ledger may reach the screen or the semantics tree on any money screen.
/// The Groups hero footer used to print "Net +X" through formatMoney.

class _Hidden extends BalanceHiddenNotifier {
  _Hidden(this.v);
  final bool v;
  @override
  bool build() => v;
}

class _Pkr extends CurrencyNotifier {
  @override
  CurrencyOption build() => currencyByCode('PKR');
}

final _pkr = currencyByCode('PKR');

// Distinctive amounts, so a hit can only be a leak.
const _expense = 987600; // I paid, split with Ali: 4,938 each.
const _share = 493800;
const _lent = 246800;
const _income = 1357900;

/// The digit part of a formatted amount ("Rs 9,876" -> "9,876").
String _digits(int minor) =>
    RegExp(r'[\d][\d,.]*').firstMatch(formatMoney(minor, _pkr))!.group(0)!;

final _needles = [_expense, _share, _lent, _income].map(_digits).toList();

Future<AppDatabase> _seed() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final now = DateTime.now();
  await db.upsertGroupFromServer(
    GroupsCompanion(
      id: const Value('g1'),
      name: const Value('Flat 4B'),
      currency: const Value('PKR'),
      joinCode: const Value('ABCDEFGHJ'),
      updatedAt: Value(DateTime(2026)),
    ),
  );
  for (final (id, name) in [('m1', 'Saran'), ('m2', 'Ali')]) {
    await db.upsertMemberFromServer(
      GroupMembersCompanion(
        id: Value(id),
        groupId: const Value('g1'),
        userId: Value('u-$id'),
        displayName: Value(name),
        role: Value(id == 'm1' ? 'owner' : 'member'),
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
      amountMinor: _expense,
      description: const Value('Dinner'),
      categoryName: const Value('Dining'),
      occurredAt: now,
      splitMode: 'equal',
      createdByMemberId: 'm1',
      updatedByMemberId: 'm1',
    ),
    shares: {'m1': _share, 'm2': _share},
    myMemberId: 'm1',
  );
  await db.upsertRecord(
    RecordsCompanion.insert(
      amountMinor: _lent,
      type: RecordType.loanGiven,
      occurredAt: now,
      counterparty: const Value('Ali'),
    ),
  );
  await db.upsertRecord(
    RecordsCompanion.insert(
      amountMinor: _income,
      type: RecordType.income,
      occurredAt: now,
      description: const Value('Salary'),
    ),
  );
  return db;
}

List<Override> _overrides(AppDatabase db, {required bool hidden}) => [
  databaseProvider.overrideWithValue(db),
  groupRealtimeProvider.overrideWith((ref, id) {}),
  supabaseEnabledProvider.overrideWithValue(true),
  isSignedInProvider.overrideWithValue(true),
  currentUserIdProvider.overrideWithValue('u-m1'),
  currencyProvider.overrideWith(_Pkr.new),
  balanceHiddenProvider.overrideWith(() => _Hidden(hidden)),
];

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _finish(WidgetTester t, AppDatabase db) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(milliseconds: 100));
  await db.close();
}

/// Every string the page shows or speaks: text, rich text, field contents
/// and semantics labels.
List<String> _allText() {
  final out = <String>[];
  for (final e in find.byWidgetPredicate((_) => true).evaluate()) {
    final w = e.widget;
    if (w is Text) {
      out.add(w.data ?? w.textSpan?.toPlainText() ?? '');
    } else if (w is RichText) {
      out.add(w.text.toPlainText());
    } else if (w is EditableText) {
      out.add(w.controller.text);
    } else if (w is Semantics) {
      out.add(w.properties.label ?? '');
      out.add(w.properties.value ?? '');
    }
  }
  return out;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final pages = <String, Widget>{
    'Groups': const GroupsPage(),
    'Group detail': const GroupDetailPage(groupId: 'g1'),
    'Home': const HomePage(),
    'Money': const MoneyPage(),
    'Person': const PersonPage(name: 'Ali'),
    'Activity': const RecordsListPage(),
  };

  for (final MapEntry(key: name, value: page) in pages.entries) {
    for (final hidden in [false, true]) {
      testWidgets('$name ${hidden ? 'hides' : 'shows'} amounts', (t) async {
        final db = await _seed();
        t.view.physicalSize = const Size(390 * 3, 2400 * 3);
        t.view.devicePixelRatio = 3;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          ProviderScope(
            overrides: _overrides(db, hidden: hidden),
            child: MaterialApp(theme: buildAppTheme(), home: page),
          ),
        );
        await _settle(t);
        final leaks = [
          for (final s in _allText())
            for (final n in _needles)
              if (s.contains(n)) '"$s" contains $n',
        ];
        if (hidden) {
          expect(leaks, isEmpty, reason: '$name leaked amounts');
        } else {
          // Control: the page really rendered the seeded figures.
          expect(leaks, isNotEmpty, reason: '$name showed no seeded amount');
        }
        expect(t.takeException(), isNull);
        await _finish(t, db);
      });
    }
  }

  testWidgets('Groups hero footer masks the net (fix #16)', (t) async {
    final db = await _seed();
    await t.pumpWidget(
      ProviderScope(
        overrides: _overrides(db, hidden: true),
        child: MaterialApp(theme: buildAppTheme(), home: const GroupsPage()),
      ),
    );
    await _settle(t);
    expect(find.textContaining('Net +'), findsOneWidget);
    expect(find.textContaining(_digits(_share)), findsNothing);
    await _finish(t, db);
  });
}
