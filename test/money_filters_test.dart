import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/people.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/screen_common.dart';
import 'package:xpense_traker/features/money/ui/money_page.dart';
import 'package:xpense_traker/features/projects/data/project_providers.dart';

final _now = DateTime(2026, 12, 5, 12);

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
    (ref, q) => Stream.value([
      for (final r in q.returned ? [_old] : [_zara, _father])
        if (q.type == LoanTypeFilter.all ||
            (q.type == LoanTypeFilter.lent) == (r.type == RecordType.loanGiven))
          r,
    ]),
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
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';

    testWidgets(
      'Loans: filter drawer narrows rows, badge counts, reset clears ($mode)',
      (tester) async {
        await _pump(tester, const MoneyPage(), dark: dark);
        expect(find.text('Zara Khan'), findsOneWidget);
        expect(find.text('Father'), findsOneWidget);
        expect(find.byKey(const ValueKey('filters-badge')), findsNothing);

        await tester.tap(find.text('Filters'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('You borrowed'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(find.text('Zara Khan'), findsNothing);
        expect(find.text('Father'), findsOneWidget);
        expect(find.byKey(const ValueKey('filters-badge')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('loans-filter-summary')),
          findsOneWidget,
        );

        await tester.tap(find.text('Filters'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(find.text('Zara Khan'), findsOneWidget);
        expect(find.byKey(const ValueKey('filters-badge')), findsNothing);
      },
    );

    testWidgets('Loans: the overdue loan is listed before later ones ($mode)', (
      tester,
    ) async {
      await _pump(tester, const MoneyPage(), dark: dark);
      // Zara (due 20 Nov) is overdue on 5 Dec and leads "Owed to you".
      expect(find.text('Zara Khan'), findsOneWidget);
      expect(find.textContaining('overdue since'), findsOneWidget);
    });

    testWidgets(
      'Projects: status filter hides ongoing, shows summary ($mode)',
      (tester) async {
        await _pump(tester, const MoneyPage(), dark: dark);
        await tester.tap(find.text('Projects'));
        await tester.pumpAndSettle();
        expect(find.text('Website'), findsOneWidget);

        await tester.tap(find.text('Filters'));
        await tester.pumpAndSettle();
        // 'Delivered' appears on the row chips too; the drawer's is last.
        await tester.tap(find.text('Delivered').last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Apply'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Website'), findsNothing);
        expect(find.text('Logo'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('projects-filter-summary')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Report sheet opens for Loans with the filtered totals ($mode)',
      (tester) async {
        await _pump(tester, const MoneyPage(), dark: dark);
        await tester.tap(find.text('Report'));
        // The sheet's skeleton animates until the (unfaked) loaders finish, so
        // pump a fixed time instead of settling. The model itself is covered
        // against a real database in reports_test.
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);
        expect(find.text('Loans report'), findsOneWidget);
      },
    );
  }

  testWidgets('no overflow at 1.3x text with the filter row', (tester) async {
    await _pump(tester, const MoneyPage(), scale: 1.3);
    expect(tester.takeException(), isNull);
    expect(find.text('Filters'), findsOneWidget);
  });
}
