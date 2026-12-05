import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/currency.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/insights.dart';
import 'package:xpense_traker/data/people.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/screen_common.dart';
import 'package:xpense_traker/data/settings_repo.dart';
import 'package:xpense_traker/features/account/data/account_providers.dart';
import 'package:xpense_traker/features/home/data/home_providers.dart';
import 'package:xpense_traker/features/home/ui/home_page.dart';
import 'package:xpense_traker/features/home/ui/widgets/home_tiles.dart';
import 'package:xpense_traker/features/insights/ui/insights_page.dart';

class _FixedCurrency extends CurrencyNotifier {
  _FixedCurrency(this.code);
  final String code;
  @override
  CurrencyOption build() => currencyByCode(code);
}

/// Thursday evening. Its week runs Mon 7 – Sun 13 December 2026.
final _now = DateTime(2026, 12, 10, 19);

void main() {
  group('pure helpers', () {
    test('compactMoney', () {
      expect(compactMoney(45000), '450');
      expect(compactMoney(9300000), '93k');
      expect(compactMoney(125000), '1.3k');
      expect(compactMoney(11700000), '117k');
      expect(compactMoney(120000000), '1.2M');
      expect(compactMoney(-9300000), '93k');
      expect(compactMoney(0), '0');
    });

    test('greetingFor follows the hour', () {
      expect(greetingFor(DateTime(2026, 1, 1, 8)), 'Good morning');
      expect(greetingFor(DateTime(2026, 1, 1, 13)), 'Good afternoon');
      expect(greetingFor(DateTime(2026, 1, 1, 19)), 'Good evening');
      expect(greetingFor(DateTime(2026, 1, 1, 2)), 'Good evening');
    });

    test('weekStartOf is Monday midnight', () {
      expect(weekStartOf(_now), DateTime(2026, 12, 7));
      expect(weekStartOf(DateTime(2026, 12, 7)), DateTime(2026, 12, 7));
    });
  });

  group('home providers (in-memory db)', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    ProviderContainer container() {
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        currencyProvider.overrideWith(() => _FixedCurrency('PKR')),
        clockProvider.overrideWithValue(() => _now),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    Future<T> settle<T>(
        ProviderContainer c, ProviderListenable<AsyncValue<T>> p) async {
      final done = Completer<T>();
      final sub = c.listen<AsyncValue<T>>(p, (_, next) {
        if (done.isCompleted) return;
        if (next.hasError) done.completeError(next.error!);
        if (next.hasValue) done.complete(next.value as T);
      }, fireImmediately: true);
      try {
        return await done.future.timeout(const Duration(seconds: 5));
      } finally {
        sub.close();
      }
    }

    Future<String> record(RecordType type, int amount, DateTime at,
        {String? counterparty, DateTime? due, bool returned = false}) async {
      final row = await db.into(db.records).insertReturning(
          RecordsCompanion.insert(
            amountMinor: amount,
            type: type,
            occurredAt: at,
            counterparty: Value(counterparty),
            expectedReturnAt: Value(due),
            returned: Value(returned),
          ));
      return row.id;
    }

    test('week cash flow follows cash direction, this week only', () async {
      await record(RecordType.income, 100000, DateTime(2026, 12, 8));
      await record(RecordType.expense, 30000, DateTime(2026, 12, 9));
      await record(RecordType.loanGiven, 20000, DateTime(2026, 12, 7));
      await record(RecordType.loanTaken, 5000, DateTime(2026, 12, 10));
      await record(RecordType.expense, 99900, DateTime(2026, 12, 6)); // last week
      final c = container();
      expect(await settle(c, weekCashFlowProvider), 100000 - 30000 - 20000 + 5000);
    });

    test('loans summary counts overdue and due-soon open loans', () async {
      await record(RecordType.loanGiven, 1000, DateTime(2026, 11, 1),
          counterparty: 'Ali', due: DateTime(2026, 12, 1)); // overdue
      await record(RecordType.loanTaken, 1000, DateTime(2026, 11, 1),
          counterparty: 'Father', due: DateTime(2026, 12, 12)); // soon
      await record(RecordType.loanGiven, 1000, DateTime(2026, 11, 1),
          counterparty: 'Sara', due: DateTime(2027, 3, 1)); // later
      await record(RecordType.loanGiven, 1000, DateTime(2026, 11, 1),
          counterparty: 'Bo', due: DateTime(2026, 11, 2), returned: true);
      final repaid = await record(RecordType.loanGiven, 1000,
          DateTime(2026, 11, 1),
          counterparty: 'Cy', due: DateTime(2026, 11, 2));
      await db.addLoanPayment(
          loanId: repaid, amountMinor: 1000, paidAt: DateTime(2026, 11, 5));

      final c = container();
      final ledger = await settle(c, peopleLedgerProvider);
      final s = loansSummaryOf(ledger, _now);
      expect(s.overdue, 1);
      expect(s.dueSoon, 1);
      expect(s.due, 2);
    });

    test('monthIncomeCount counts this month only', () async {
      await record(RecordType.income, 100, DateTime(2026, 12, 1));
      await record(RecordType.income, 100, DateTime(2026, 12, 9));
      await record(RecordType.income, 100, DateTime(2026, 11, 30));
      final c = container();
      expect(await settle(c, monthIncomeCountProvider), 2);
    });
  });

  group('screens render', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    final stats = DashboardStats(
      incomeMinor: 500000,
      expenseMinor: 120000,
      outstandingLoanMinor: 9300000,
      outstandingBorrowedMinor: 0,
      monthIncomeMinor: 0,
      monthExpenseMinor: 120000,
      outstandingLoanCount: 1,
      outstandingBorrowedCount: 0,
    );

    final food = CategoryRow(id: 'c1', name: 'Food', createdAt: DateTime(2026));
    RecordRow rec(String id, int amt, DateTime at, {String? cat = 'c1'}) =>
        RecordRow(
          id: id,
          amountMinor: amt,
          type: RecordType.expense,
          description: 'Lunch',
          occurredAt: at,
          createdAt: at,
          returned: false,
          categoryId: cat,
        );
    final rows = [
      rec('r3', 30000, DateTime(2026, 12, 9, 12)),
      rec('r2', 4500, DateTime(2026, 12, 3, 12)),
      rec('r1', 120000, DateTime(2026, 12, 1, 12)),
      rec('r0', 10000, DateTime(2026, 11, 20, 12), cat: null),
    ];
    final catMap = {food.id: food};
    Insights insightsFor(InsightsQuery q) =>
        computeInsights(query: q, rows: rows, categories: catMap, now: _now);

    List<Override> overrides({bool hidden = false}) => [
          currencyProvider.overrideWith(() => _FixedCurrency('PKR')),
          clockProvider.overrideWithValue(() => _now),
          dashboardStatsProvider.overrideWith((ref) => Stream.value(stats)),
          supabaseEnabledProvider.overrideWithValue(false),
          balanceHiddenProvider.overrideWith(() => _Hidden(hidden)),
          recentRecordsProvider.overrideWith((ref) => Stream.value(rows)),
          categoriesProvider.overrideWith((ref) => Stream.value([food])),
          monthSoFarProvider.overrideWith((ref) => Stream.value(monthSoFarFrom(
              insightsFor(InsightsQuery(InsightsPeriod.month, _now))))),
          insightsProvider
              .overrideWith((ref, q) => Stream.value(insightsFor(q))),
          peopleLedgerProvider
              .overrideWith((ref) => Stream.value(PeopleLedger.empty)),
          projectsProvider.overrideWith((ref) => Stream.value(const [])),
          receivedByProjectProvider
              .overrideWith((ref) => Stream.value(const {})),
          weekCashFlowProvider.overrideWith((ref) => Stream.value(-30000)),
          monthIncomeCountProvider.overrideWith((ref) => Stream.value(0)),
        ];

    Future<void> pumpFor(WidgetTester t, Widget home, List<Override> o,
        {double textScale = 1}) async {
      await t.pumpWidget(ProviderScope(
        overrides: o,
        child: MaterialApp(
          theme: buildAppTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: home,
        ),
      ));
      await settleFrames(t);
    }

    testWidgets('Home shows greeting, hero, tiles, donut and recent days',
        (t) async {
      await pumpFor(t, const HomePage(), overrides());
      expect(find.text('Good evening'), findsOneWidget);
      expect(find.text('Available balance'), findsOneWidget);
      expect(find.text('Income · Dec'), findsOneWidget);
      expect(find.text('Spent · Dec'), findsOneWidget);
      expect(find.text('Loans'), findsOneWidget);
      // Groups off: the fourth tile is Projects.
      expect(find.text('Projects'), findsOneWidget);
      expect(find.text('+93k / −0'), findsOneWidget);
      final scroll = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text('December so far'), 200,
          scrollable: scroll);
      await t.scrollUntilVisible(find.text('Yesterday'), 200,
          scrollable: scroll);
      expect(t.takeException(), isNull);
    });

    testWidgets('hide amounts reaches the tiles and the donut (fix #16)',
        (t) async {
      await pumpFor(t, const HomePage(), overrides(hidden: true));
      final scroll = find.byType(Scrollable).first;
      await t.scrollUntilVisible(find.text('Yesterday'), 200,
          scrollable: scroll);
      expect(find.textContaining('Rs'), findsNothing);
      expect(find.textContaining('93k'), findsNothing);
      expect(t.takeException(), isNull);
    });

    testWidgets('Spent tile opens Insights', (t) async {
      await pumpFor(t, const HomePage(), overrides());
      await t.tap(find.text('Spent · Dec'));
      await settleFrames(t);
      expect(find.byType(InsightsPage), findsOneWidget);
      expect(find.text('Spent in December'), findsOneWidget);
    });

    testWidgets('Insights: month total, categories, week and year',
        (t) async {
      await pumpFor(t, const InsightsPage(), overrides());
      expect(find.text('Spent in December'), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Uncategorised'), findsNothing); // November only
      expect(find.text('By category'), findsOneWidget);
      expect(find.text('Biggest day'), findsOneWidget);

      await t.tap(find.text('Week'));
      await settleFrames(t);
      expect(find.text('Spent this week'), findsOneWidget);

      await t.tap(find.text('Year'));
      await settleFrames(t);
      expect(find.text('Spent in 2026'), findsOneWidget);
      expect(find.text('Uncategorised'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('Home and Insights fit a small phone at text scale $scale',
          (t) async {
        t.view.physicalSize = const Size(360, 780);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await pumpFor(t, const HomePage(), overrides(), textScale: scale);
        expect(t.takeException(), isNull);
        await pumpFor(t, const InsightsPage(), overrides(), textScale: scale);
        expect(t.takeException(), isNull);
      });
    }
  });
}

/// Lets streams emit and entrance animations finish without pumpAndSettle,
/// which never settles while a skeleton pulses.
Future<void> settleFrames(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

class _Hidden extends BalanceHiddenNotifier {
  _Hidden(this.v);
  final bool v;
  @override
  bool build() => v;
}
