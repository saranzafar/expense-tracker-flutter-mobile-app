import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/date_range.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/activity_filter.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/records/data/activity_data.dart';
import 'package:xpense_traker/features/records/ui/records_list_page.dart';
import 'package:xpense_traker/features/records/widgets/record_tile.dart';
import 'package:xpense_traker/features/shared/money.dart';

RecordRow _row(
  String id,
  RecordType type,
  int amount, {
  String? description,
  DateTime? at,
  String? groupExpenseId,
}) => RecordRow(
  id: id,
  amountMinor: amount,
  type: type,
  description: description,
  occurredAt: at ?? DateTime(2026, 1, 5, 12),
  createdAt: DateTime(2026, 1, 5, 12),
  returned: false,
  groupExpenseId: groupExpenseId,
);

void main() {
  group('undoable delete', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    test(
      'a project-payment income comes back with its payment and ids',
      () async {
        await db.upsertProject(
          ProjectsCompanion.insert(
            id: const Value('p1'),
            name: 'Site',
            totalAmountMinor: 100000,
            startDate: DateTime(2026, 1, 1),
          ),
        );
        await db.addProjectPayment(
          projectId: 'p1',
          projectName: 'Site',
          amountMinor: 30000,
          paidAt: DateTime(2026, 1, 3),
        );
        final income = (await db.select(db.records).get()).single;
        final payment = (await db.select(db.projectPayments).get()).single;

        final snap = await db.deleteRecordForUndo(income.id);
        expect(snap, isNotNull);
        expect(await db.select(db.records).get(), isEmpty);
        expect(
          await db.select(db.projectPayments).get(),
          isEmpty,
          reason: 'deleteRecord drops the payment with its income',
        );

        await db.restoreDeletedRecord(snap!);
        final back = (await db.select(db.records).get()).single;
        final backPay = (await db.select(db.projectPayments).get()).single;
        expect(back.id, income.id);
        expect(back.projectPaymentId, payment.id);
        expect(backPay.id, payment.id);
        expect(backPay.amountMinor, 30000);
      },
    );

    test('restoring after the project is gone yields plain income', () async {
      await db.upsertProject(
        ProjectsCompanion.insert(
          id: const Value('p1'),
          name: 'Site',
          totalAmountMinor: 100000,
          startDate: DateTime(2026, 1, 1),
        ),
      );
      await db.addProjectPayment(
        projectId: 'p1',
        projectName: 'Site',
        amountMinor: 30000,
        paidAt: DateTime(2026, 1, 3),
      );
      final income = (await db.select(db.records).get()).single;
      final snap = await db.deleteRecordForUndo(income.id);
      await db.deleteProject('p1');
      await db.restoreDeletedRecord(snap!);
      final back = (await db.select(db.records).get()).single;
      expect(back.projectPaymentId, isNull);
      expect(await db.select(db.projectPayments).get(), isEmpty);
    });

    test('a restored loan gets its instalments back', () async {
      await db.upsertRecord(
        RecordsCompanion.insert(
          id: const Value('l1'),
          amountMinor: 10000,
          type: RecordType.loanGiven,
          occurredAt: DateTime(2026, 1, 1),
          counterparty: const Value('Ali'),
        ),
      );
      await db.addLoanPayment(
        loanId: 'l1',
        amountMinor: 4000,
        paidAt: DateTime(2026, 1, 2),
      );
      final snap = await db.deleteRecordForUndo('l1');
      await db.restoreDeletedRecord(snap!);
      expect(await db.repaidTotal('l1'), 4000);
    });

    test('a group mirror is refused like deleteRecord', () async {
      await db.upsertRecord(
        RecordsCompanion.insert(
          id: const Value('m1'),
          amountMinor: 1200,
          type: RecordType.expense,
          occurredAt: DateTime(2026, 1, 1),
          groupExpenseId: const Value('e1'),
        ),
      );
      await expectLater(
        db.deleteRecordForUndo('m1'),
        throwsA(isA<GroupMirrorLockedException>()),
      );
      expect(await db.select(db.records).get(), hasLength(1));
    });

    test('duplicate is a personal copy with a new id', () async {
      await db.upsertRecord(
        RecordsCompanion.insert(
          id: const Value('r1'),
          amountMinor: 450,
          type: RecordType.expense,
          description: const Value('Coffee'),
          occurredAt: DateTime(2026, 1, 1),
        ),
      );
      final r1 = (await db.select(db.records).get()).single;
      final at = DateTime(2026, 2, 1, 9);
      final id = await db.duplicateRecord(r1, at: at);
      final copy = await (db.select(
        db.records,
      )..where((r) => r.id.equals(id))).getSingle();
      expect(copy.id, isNot('r1'));
      expect(copy.amountMinor, 450);
      expect(copy.description, 'Coffee');
      expect(copy.occurredAt, at);
      expect(copy.projectPaymentId, isNull);
      expect(copy.groupExpenseId, isNull);
    });
  });

  group('sort', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('watchRecords orders by the requested sort', () async {
      for (final (id, amount, day) in [
        ('a', 300, 1),
        ('b', 900, 2),
        ('c', 100, 3),
      ]) {
        await db.upsertRecord(
          RecordsCompanion.insert(
            id: Value(id),
            amountMinor: amount,
            type: RecordType.expense,
            occurredAt: DateTime(2026, 1, day),
          ),
        );
      }
      Future<List<String>> ids(RecordSort s) async => [
        for (final r in await db.watchRecords(sort: s).first) r.id,
      ];
      expect(await ids(RecordSort.newest), ['c', 'b', 'a']);
      expect(await ids(RecordSort.oldest), ['a', 'b', 'c']);
      expect(await ids(RecordSort.largest), ['b', 'a', 'c']);
    });

    test('sort is part of the RecordsQuery key', () {
      const a = RecordsQuery(
        type: RecordsFilter.all,
        range: DateRangeFilter.all,
      );
      const b = RecordsQuery(
        type: RecordsFilter.all,
        range: DateRangeFilter.all,
        sort: RecordSort.largest,
      );
      expect(a == b, isFalse);
      expect(
        a,
        const RecordsQuery(type: RecordsFilter.all, range: DateRangeFilter.all),
      );
    });
  });

  group('ranges and signs', () {
    final now = DateTime(2026, 12, 5);

    test('the default month is named, and equal builds are equal keys', () {
      expect(activityThisMonth(now), activityThisMonth(DateTime(2026, 12, 20)));
      expect(activityRangeLabel(activityThisMonth(now), now), 'December');
      expect(activityRangePhrase(activityThisMonth(now), now), 'in December');
      expect(
        activityRangeLabel(activityMonthOf(2025, 11), now),
        'November 2025',
      );
      expect(activityRangeLabel(DateRangeFilter.all, now), 'All time');
      expect(activityRangePhrase(DateRangeFilter.all, now), '');
      expect(activityRangeLabel(DateRangeFilter.month, now), 'Last 30 days');
      // A month that rolls over the year boundary.
      expect(
        activityRangeLabel(activityMonthOf(2026, 0), now),
        'December 2025',
      );
    });

    test('the month window covers the whole month', () {
      final r = activityThisMonth(now).resolve(now);
      expect(r.start, DateTime(2026, 12, 1));
      expect(r.end.isBefore(DateTime(2027, 1, 1)), isTrue);
      expect(r.end.isAfter(DateTime(2026, 12, 31, 23, 59)), isTrue);
    });

    test('cash direction: borrowed money comes in, lent money goes out', () {
      expect(cashDelta(_row('1', RecordType.income, 500)), 500);
      expect(cashDelta(_row('2', RecordType.expense, 500)), -500);
      expect(cashDelta(_row('3', RecordType.loanTaken, 500)), 500);
      expect(cashDelta(_row('4', RecordType.loanGiven, 500)), -500);
    });
  });

  group('Activity page', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<void> pump(
      WidgetTester tester,
      List<Override> overrides, {
      ActivityFilter? initialFilter,
      bool dark = false,
      double textScale = 1,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('scope'),
          overrides: overrides,
          child: MaterialApp(
            theme: dark ? buildDarkAppTheme() : buildAppTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
            home: RecordsListPage(initialFilter: initialFilter),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> unmount(WidgetTester tester, List<Override> overrides) =>
        tester.pumpWidget(
          ProviderScope(
            key: const ValueKey('scope'),
            overrides: overrides,
            child: const SizedBox(),
          ),
        );

    testWidgets(
      'empty state names the month and "Show all time" widens the range',
      (tester) async {
        final old = _row(
          'r1',
          RecordType.expense,
          1000,
          description: 'Old lunch',
          at: DateTime(2020, 1, 1),
        );
        final queries = <RecordsQuery>[];
        final overrides = [
          filteredRecordsProvider.overrideWith((ref, q) {
            queries.add(q);
            return Stream.value(isAllTime(q.range) ? [old] : const []);
          }),
          filteredTotalsProvider.overrideWith(
            (ref, q) => Stream.value(
              isAllTime(q.range)
                  ? const RecordsTotals(
                      incomeMinor: 0,
                      expenseMinor: 1000,
                      count: 1,
                    )
                  : RecordsTotals.zero,
            ),
          ),
          categoriesProvider.overrideWith((ref) => Stream.value(const [])),
          recordMirrorsProvider.overrideWith((ref) => Stream.value(const {})),
        ];
        await pump(tester, overrides);

        final month = activityRangeLabel(
          activityThisMonth(DateTime.now()),
          DateTime.now(),
        );
        // The active range is visible as a chip, and the empty state knows it.
        expect(find.text(month), findsOneWidget);
        expect(find.text('Nothing in $month'), findsOneWidget);
        expect(find.text('No records yet'), findsNothing);

        await tester.tap(find.text('Show all time'));
        await tester.pumpAndSettle();
        expect(find.text('Old lunch'), findsOneWidget);
        expect(find.text('All time'), findsOneWidget);
        expect(queries.last.range, DateRangeFilter.all);

        await unmount(tester, overrides);
      },
    );

    testWidgets('the date chip opens an inline panel, not a sheet', (
      tester,
    ) async {
      final overrides = [
        filteredRecordsProvider.overrideWith(
          (ref, q) => Stream.value(const []),
        ),
        filteredTotalsProvider.overrideWith(
          (ref, q) => Stream.value(RecordsTotals.zero),
        ),
        categoriesProvider.overrideWith((ref) => Stream.value(const [])),
        recordMirrorsProvider.overrideWith((ref) => Stream.value(const {})),
      ];
      await pump(tester, overrides);
      expect(find.text('Last 7 days'), findsNothing);
      await tester.tap(
        find.text(
          activityRangeLabel(activityThisMonth(DateTime.now()), DateTime.now()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Last 7 days'), findsOneWidget);

      await tester.tap(find.text('Last 7 days'));
      await tester.pumpAndSettle();
      // Chosen: the panel closes and the chip says what is applied.
      expect(find.text('Last 7 days'), findsOneWidget);
      expect(find.text('Nothing in the last 7 days'), findsOneWidget);

      await unmount(tester, overrides);
    });

    testWidgets('an initial filter (Home / Insights) is applied', (
      tester,
    ) async {
      final queries = <RecordsQuery>[];
      final overrides = [
        filteredRecordsProvider.overrideWith((ref, q) {
          queries.add(q);
          return Stream.value(const []);
        }),
        filteredTotalsProvider.overrideWith(
          (ref, q) => Stream.value(RecordsTotals.zero),
        ),
        categoriesProvider.overrideWith((ref) => Stream.value(const [])),
        recordMirrorsProvider.overrideWith((ref) => Stream.value(const {})),
      ];
      await pump(
        tester,
        overrides,
        initialFilter: ActivityFilter(
          type: RecordsFilter.incomeOnly,
          range: DateRangeFilter.year,
        ),
      );
      expect(queries.last.type, RecordsFilter.incomeOnly);
      expect(queries.last.range, DateRangeFilter.year);
      expect(find.text('Income'), findsOneWidget);
      expect(find.text('No income in the last 12 months'), findsOneWidget);
      await unmount(tester, overrides);
    });

    testWidgets('a request on activityFilterProvider is applied once', (
      tester,
    ) async {
      final queries = <RecordsQuery>[];
      final overrides = [
        filteredRecordsProvider.overrideWith((ref, q) {
          queries.add(q);
          return Stream.value(const []);
        }),
        filteredTotalsProvider.overrideWith(
          (ref, q) => Stream.value(RecordsTotals.zero),
        ),
        categoriesProvider.overrideWith((ref) => Stream.value(const [])),
        recordMirrorsProvider.overrideWith((ref) => Stream.value(const {})),
      ];
      await pump(tester, overrides);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(RecordsListPage)),
      );
      container
          .read(activityFilterProvider.notifier)
          .request(ActivityFilter(type: RecordsFilter.expenseOnly));
      await tester.pumpAndSettle();
      expect(queries.last.type, RecordsFilter.expenseOnly);
      expect(container.read(activityFilterProvider), isNull);
      await unmount(tester, overrides);
    });

    testWidgets('Filters drawer: tapping Expenses lists only expenses', (
      tester,
    ) async {
      final queries = <RecordsQuery>[];
      final overrides = [
        filteredRecordsProvider.overrideWith((ref, q) {
          queries.add(q);
          return Stream.value(const []);
        }),
        filteredTotalsProvider.overrideWith(
          (ref, q) => Stream.value(RecordsTotals.zero),
        ),
        categoriesProvider.overrideWith((ref) => Stream.value(const [])),
        recordMirrorsProvider.overrideWith((ref) => Stream.value(const {})),
      ];
      tester.view.physicalSize = const Size(390, 844) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(tester, overrides);
      expect(find.text('All types'), findsOneWidget);

      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Expenses'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();

      expect(queries.last.type, RecordsFilter.expenseOnly);
      expect(find.text('Expenses'), findsOneWidget); // the Type chip
      expect(find.text('All types'), findsNothing);
      await unmount(tester, overrides);
    });

    for (final dark in [false, true]) {
      testWidgets(
        'Filters drawer: loan types, amount range and due-date sort reach the query (${dark ? 'dark' : 'light'})',
        (tester) async {
          final queries = <RecordsQuery>[];
          final overrides = [
            filteredRecordsProvider.overrideWith((ref, q) {
              queries.add(q);
              return Stream.value(const []);
            }),
            filteredTotalsProvider.overrideWith(
              (ref, q) => Stream.value(RecordsTotals.zero),
            ),
            categoriesProvider.overrideWith((ref) => Stream.value(const [])),
            recordMirrorsProvider.overrideWith((ref) => Stream.value(const {})),
          ];
          tester.view.physicalSize = const Size(390, 844) * 3;
          tester.view.devicePixelRatio = 3;
          addTearDown(tester.view.reset);
          await pump(tester, overrides, dark: dark);
          expect(find.byKey(const ValueKey('filters-badge')), findsNothing);

          await tester.tap(find.text('Filters'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Loans given'));
          await tester.tap(find.text('Loans given'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Due date'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Due date'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Apply'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          expect(queries.last.sort, RecordSort.dueDate);
          expect(queries.last.type.types, contains(RecordType.loanGiven));
          expect(find.byKey(const ValueKey('filters-badge')), findsOneWidget);

          // Reset returns to the page's defaults: no badge, chronological.
          await tester.tap(find.text('Filters'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Reset'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Apply'));
          await tester.pumpAndSettle();
          expect(queries.last.sort, RecordSort.newest);
          expect(find.byKey(const ValueKey('filters-badge')), findsNothing);
          await unmount(tester, overrides);
        },
      );
    }

    testWidgets(
      'day header total follows the rows, and a mirror shows its group',
      (tester) async {
        final day = DateTime.now();
        final rows = [
          _row('a', RecordType.income, 50000, description: 'Pay', at: day),
          _row(
            'b',
            RecordType.expense,
            120000,
            description: 'Dinner',
            at: day,
            groupExpenseId: 'e1',
          ),
        ];
        final overrides = [
          filteredRecordsProvider.overrideWith((ref, q) => Stream.value(rows)),
          filteredTotalsProvider.overrideWith(
            (ref, q) => Stream.value(
              const RecordsTotals(
                incomeMinor: 50000,
                expenseMinor: 120000,
                count: 2,
              ),
            ),
          ),
          categoriesProvider.overrideWith((ref) => Stream.value(const [])),
          recordMirrorsProvider.overrideWith(
            (ref) => Stream.value(const {
              'e1': RecordMirror(
                groupId: 'g1',
                groupName: 'Flat 4B',
                totalMinor: 480000,
                currencyCode: 'PKR',
              ),
            }),
          ),
        ];
        await pump(tester, overrides);
        expect(find.text('Today'), findsOneWidget);
        // +500 − 1,200 = − 700, signed like the rows.
        expect(find.textContaining('700'), findsOneWidget);
        expect(find.textContaining('Flat 4B'), findsOneWidget);
        expect(find.textContaining('of '), findsOneWidget);
        await unmount(tester, overrides);

        // Dark, at text scale 1.3, on a narrow phone: no overflow.
        tester.view.physicalSize = const Size(360, 740) * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await pump(tester, overrides, dark: true, textScale: 1.3);
        expect(tester.takeException(), isNull);
        // The toolbar scrolls sideways at this size, so the Type chip may be
        // off screen; the Filters chip is always first.
        await tester.tap(find.text('Filters'));
        await tester.pumpAndSettle();
        expect(find.text('Apply'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await unmount(tester, overrides);
      },
    );

    testWidgets(
      'summary strip: one size for every value, a gutter, 2x2 at large text',
      (tester) async {
        final overrides = [
          filteredRecordsProvider.overrideWith(
            (ref, q) => Stream.value([
              _row('r1', RecordType.expense, 145000, at: DateTime.now()),
            ]),
          ),
          filteredTotalsProvider.overrideWith(
            (ref, q) => Stream.value(
              const RecordsTotals(
                incomeMinor: 22250000,
                expenseMinor: 11460000,
                count: 11,
              ),
            ),
          ),
          categoriesProvider.overrideWith((ref) => Stream.value(const [])),
        ];
        Finder value(String prefix) => find.byWidgetPredicate(
          (w) => w is AppRollingMoney && w.semanticsPrefix == prefix,
        );
        tester.view.physicalSize = const Size(390, 844) * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);

        for (final scale in [1.0, 1.3]) {
          await pump(tester, overrides, textScale: scale);
          final cells = [for (final p in ['In', 'Out', 'Net']) value(p)];
          final sizes = {
            for (final c in cells)
              tester.widget<AppRollingMoney>(c).style!.fontSize,
          };
          expect(sizes, hasLength(1), reason: 'one shared size at $scale');
          final rects = [for (final c in cells) tester.getRect(c)];
          // Rendered, not just declared: a per-cell FittedBox once drew Net
          // smaller than In and Out.
          for (final r in rects.skip(1)) {
            expect(r.height, closeTo(rects.first.height, 0.5),
                reason: 'rendered sizes differ at $scale');
          }
          for (var i = 0; i < rects.length; i++) {
            for (var j = i + 1; j < rects.length; j++) {
              expect(rects[i].overlaps(rects[j]), isFalse,
                  reason: 'values touch at $scale');
            }
          }
          if (scale > 1) {
            expect(rects[2].top, greaterThan(rects[0].bottom),
                reason: 'Net wraps under In: a 2x2 grid');
          }
          await unmount(tester, overrides);
        }
        await tester.pump(const Duration(seconds: 1));
      },
    );
  });
}
