import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/currency.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/core/widgets/swipe_action_row.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/people.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/screen_common.dart';
import 'package:xpense_traker/features/money/ui/money_page.dart';
import 'package:xpense_traker/features/people/ui/person_page.dart';
import 'package:xpense_traker/features/projects/data/project_providers.dart';

final _now = DateTime(2026, 12, 5, 12);
final _pkr = kCurrencies[0];

RecordRow _loan(
  String id,
  RecordType type,
  int amount,
  String who, {
  DateTime? due,
  String? note,
  bool returned = false,
}) => RecordRow(
  id: id,
  amountMinor: amount,
  type: type,
  description: note,
  occurredAt: DateTime(2026, 10, 1),
  createdAt: DateTime(2026, 10, 1),
  counterparty: who,
  expectedReturnAt: due,
  returned: returned,
);

final _zara = _loan(
  'z',
  RecordType.loanGiven,
  3000000,
  'Zara Khan',
  due: DateTime(2026, 11, 20),
  note: 'Advance for trip',
);
final _father = _loan(
  'f',
  RecordType.loanTaken,
  9500000,
  'Father',
  note: 'Bike down payment',
);
final _old = _loan('o', RecordType.loanGiven, 100000, 'Usman', returned: true);

List<Override> _overrides() => [
  clockProvider.overrideWithValue(() => _now),
  loansProvider.overrideWith(
    (ref, q) => Stream.value(q.returned ? [_old] : [_zara, _father]),
  ),
  loanRepaidTotalsProvider.overrideWith((ref) => Stream.value({'z': 1200000})),
  dashboardStatsProvider.overrideWith(
    (ref) => Stream.value(
      const DashboardStats(
        incomeMinor: 0,
        expenseMinor: 0,
        outstandingLoanMinor: 1800000,
        outstandingBorrowedMinor: 9500000,
        monthIncomeMinor: 0,
        monthExpenseMinor: 0,
        outstandingLoanCount: 1,
        outstandingBorrowedCount: 1,
      ),
    ),
  ),
  categoriesProvider.overrideWith((ref) => Stream.value(const [])),
  projectsProvider.overrideWith(
    (ref) => Stream.value([
      ProjectRow(
        id: 'p1',
        name: 'Website',
        totalAmountMinor: 30000000,
        startDate: DateTime(2026, 9, 1),
        endDate: DateTime(2026, 11, 1),
        createdAt: DateTime(2026, 9, 1),
      ),
      ProjectRow(
        id: 'p2',
        name: 'Logo',
        totalAmountMinor: 5000000,
        startDate: DateTime(2026, 9, 1),
        completedAt: DateTime(2026, 10, 1),
        createdAt: DateTime(2026, 9, 1),
      ),
    ]),
  ),
  receivedByProjectProvider.overrideWith(
    (ref) => Stream.value({'p1': 12000000}),
  ),
  projectPaymentAmountsProvider.overrideWith(
    (ref) => Stream.value({
      'p1': [5000000, 7000000],
    }),
  ),
  peopleLedgerProvider.overrideWith(
    (ref) => Stream.value(
      PeopleLedger(
        loans: [
          LoanLedgerEntry(loan: _zara, repaidMinor: 1200000),
          LoanLedgerEntry(loan: _father, repaidMinor: 0),
        ],
        groups: const [],
      ),
    ),
  ),
];

Future<void> _pump(
  WidgetTester tester,
  Widget page, {
  bool dark = false,
  double scale = 1,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: _overrides(),
      child: MaterialApp(
        theme: buildAppTheme(),
        darkTheme: buildDarkAppTheme(),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: scale,
          maxScaleFactor: scale,
          child: page,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('loan rows show what is outstanding, principal on the sub-line', (
    tester,
  ) async {
    await _pump(tester, const MoneyPage());
    // Fix #2: 30,000 lent, 12,000 back → the row says 18,000 of 30,000.
    expect(find.text(formatMoney(1800000, _pkr)), findsWidgets);
    expect(find.text('of ${formatMoney(3000000, _pkr)}'), findsOneWidget);
    expect(find.text('Owed to you'), findsWidgets);
    expect(find.text('You owe'), findsWidgets);
    // Overdue is said in words, not only in colour.
    expect(find.textContaining('overdue since'), findsOneWidget);
    expect(find.byType(SwipeActionRow), findsNWidgets(2));
    expect(find.text('Show 1 settled loan'), findsOneWidget);
  });

  testWidgets('Projects segment shows state chips', (tester) async {
    await _pump(tester, const MoneyPage());
    await tester.tap(find.text('Projects'));
    await tester.pumpAndSettle();
    expect(find.text('Website'), findsOneWidget);
    expect(find.text('Overdue'), findsOneWidget);
    expect(find.text('Delivered'), findsWidgets);
  });

  for (final dark in [false, true]) {
    testWidgets('no overflow at text scale 1.3 (${dark ? 'dark' : 'light'})', (
      tester,
    ) async {
      await _pump(tester, const MoneyPage(), dark: dark, scale: 1.3);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Projects'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _pump(
        tester,
        const PersonPage(name: ' zara  khan'),
        dark: dark,
        scale: 1.3,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Person page matches the name loosely and sums outstanding', (
    tester,
  ) async {
    await _pump(tester, const PersonPage(name: 'ZARA KHAN '));
    expect(find.text('Zara Khan'), findsWidgets);
    expect(find.text('Zara Khan owes you in total'), findsOneWidget);
    expect(find.text('Record payment'), findsOneWidget);
  });
}
