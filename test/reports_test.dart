import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/date_range.dart';
import 'package:xpense_traker/core/report_model.dart';
import 'package:xpense_traker/core/report_pdf.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/filters.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/reports/data/report_actions.dart';
import 'package:xpense_traker/features/reports/data/report_builders.dart';
import 'package:xpense_traker/features/reports/data/report_loaders.dart';

String fmt(int m) => 'Rs ${(m / 100).toStringAsFixed(2)}';

ReportFonts loadFonts() {
  Uint8List b(String p) => File(p).readAsBytesSync();
  return ReportFonts(
    regular: b('assets/fonts/inter/Inter-Regular.ttf'),
    bold: b('assets/fonts/inter/Inter-Bold.ttf'),
    arabic: b('assets/fonts/noto_naskh/NotoNaskhArabic-Regular.ttf'),
    arabicBold: b('assets/fonts/noto_naskh/NotoNaskhArabic-Bold.ttf'),
  );
}

void main() {
  final now = DateTime(2026, 12, 10, 12);

  group('report model: numbers equal the screen', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> rec(
      String id,
      int amt,
      RecordType t, {
      String? cat,
      String? who,
      DateTime? at,
    }) => db
        .into(db.records)
        .insert(
          RecordsCompanion.insert(
            id: Value(id),
            amountMinor: amt,
            type: t,
            occurredAt: at ?? DateTime(2026, 12, 3),
            categoryId: Value(cat),
            counterparty: Value(who),
          ),
        );

    String? name(String? id) => switch (id) {
      'food' => 'Food',
      'fuel' => 'Fuel',
      _ => null,
    };

    test(
      'Activity: totals are exactly the strip, rows are not paged',
      () async {
        // 120 rows: more than Activity's page size of 50.
        for (var i = 0; i < 100; i++) {
          await rec(
            'e$i',
            100,
            RecordType.expense,
            cat: i.isEven ? 'food' : 'fuel',
          );
        }
        for (var i = 0; i < 20; i++) {
          await rec('i$i', 1000, RecordType.income);
        }
        final paged = await db.watchRecords(limit: 50).first;
        final all = await db.watchRecords().first;
        expect(paged.length, 50);

        final m = buildActivityReport(
          rows: all,
          categoryName: name,
          fmt: fmt,
          currencyCode: 'PKR',
          filterSummary: const ['Date: December'],
          periodLabel: 'December',
          now: now,
        );
        final strip = recordsTotalsOf(all);
        expect(m.rowCount, 120);
        expect(m.stats[0].value, strip.incomeMinor);
        expect(m.stats[1].value, strip.expenseMinor);
        expect(m.stats[2].value, strip.netMinor);
        expect(m.stats[3].value, strip.count);
        expect(strip.incomeMinor, 20000);
        expect(strip.expenseMinor, 10000);
        expect(m.categories.map((b) => b.label), ['Food', 'Fuel']);
        expect(m.categories.first.share, closeTo(0.5, 1e-9));
        expect(
          m.categories.fold<int>(0, (a, b) => a + b.value),
          strip.expenseMinor,
        );
      },
    );

    test('Activity: top people merge names that differ in case or spacing',
        () async {
      await rec('p1', 1000, RecordType.loanGiven, who: 'Ali Khan');
      await rec('p2', 500, RecordType.loanTaken, who: '  ali   khan ');
      await rec('p3', 200, RecordType.loanGiven, who: 'Sara');
      final all = await db.watchRecords().first;
      final m = buildActivityReport(
        rows: all,
        categoryName: name,
        fmt: fmt,
        currencyCode: 'PKR',
        filterSummary: const [],
        periodLabel: 'December',
        now: now,
      );
      expect(m.people.map((b) => b.label), ['Ali Khan', 'Sara']);
      expect(m.people.first.value, 1500);
    });

    test('Activity: previous period comparison', () async {
      await rec('now1', 500, RecordType.expense, at: DateTime(2026, 12, 2));
      await rec('prev1', 200, RecordType.expense, at: DateTime(2026, 11, 20));
      final w = previousWindow(activityMonthOfDec, now)!;
      expect(w.from, DateTime(2026, 11, 1));
      final prev = await db.watchRecords(from: w.from, to: w.to).first;
      final cur = await db
          .watchRecords(from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 31))
          .first;
      final m = buildActivityReport(
        rows: cur,
        previousRows: prev,
        categoryName: name,
        fmt: fmt,
        currencyCode: 'PKR',
        filterSummary: const [],
        periodLabel: 'December',
        now: now,
      );
      final spent = m.comparisons.firstWhere((c) => c.label == 'Spent');
      expect(spent.currentMinor, 500);
      expect(spent.previousMinor, 200);
      expect(spent.deltaPercent, 150);
    });

    test('previousWindow: month, year, rolling and all time', () {
      expect(previousWindow(DateRangeFilter.all, now), isNull);
      final y = previousWindow(DateRangeFilter.calendarYear(2026), now)!;
      expect(y.from, DateTime(2025));
      expect(y.to.year, 2025);
      final rolling = previousWindow(DateRangeFilter.week, now)!;
      final cur = DateRangeFilter.week.resolve(now);
      expect(rolling.to.isBefore(cur.start), isTrue);
      expect(
        cur.end.difference(cur.start),
        rolling.to
            .add(const Duration(microseconds: 1))
            .difference(rolling.from),
      );
    });

    test(
      'Loans report: totals match summarizeLoans, rows match the filter',
      () async {
        await db
            .into(db.records)
            .insert(
              RecordsCompanion.insert(
                id: const Value('g1'),
                amountMinor: 5000,
                type: RecordType.loanGiven,
                occurredAt: DateTime(2026, 11, 1),
                counterparty: const Value('Ali'),
                expectedReturnAt: Value(DateTime(2026, 12, 1)),
              ),
            );
        await db
            .into(db.records)
            .insert(
              RecordsCompanion.insert(
                id: const Value('t1'),
                amountMinor: 2000,
                type: RecordType.loanTaken,
                occurredAt: DateTime(2026, 11, 1),
                counterparty: const Value('Sara'),
              ),
            );
        final split = splitLoans(
          openRows: await db
              .watchRecords(
                typesIn: LoanTypeFilter.all.types,
                loanReturned: false,
              )
              .first,
          settledRows: const [],
          repaid: const {'g1': 1000},
          filter: LoansFilter.none,
          now: now,
        );
        final sum = summarizeLoans(split, {'g1': 1000}, now);
        final m = buildLoansReport(
          split: split,
          repaid: {'g1': 1000},
          categoryName: name,
          fmt: fmt,
          currencyCode: 'PKR',
          filterSummary: const [],
          periodLabel: '',
          now: now,
        );
        expect(m.stats[0].value, sum.owedOutstandingMinor);
        expect(sum.owedOutstandingMinor, 4000);
        expect(m.stats[1].value, sum.oweOutstandingMinor);
        expect(m.stats[2].value, 1);
        expect(m.rowCount, split.total);
        expect(m.people.map((b) => b.label), ['Ali', 'Sara']);
        expect(m.rows.first.detail, contains('overdue'));
      },
    );

    test('Projects report', () {
      ProjectRow p(String id, int total, {DateTime? done}) => ProjectRow(
        id: id,
        name: id,
        totalAmountMinor: total,
        startDate: DateTime(2026, 6, 1),
        completedAt: done,
        createdAt: DateTime(2026),
      );
      final m = buildProjectsReport(
        projects: [
          p('a', 1000),
          p('b', 500, done: DateTime(2026, 11, 1)),
        ],
        received: const {'a': 400, 'b': 500},
        categoryName: name,
        fmt: fmt,
        currencyCode: 'PKR',
        filterSummary: const [],
        periodLabel: '',
        now: now,
      );
      expect(m.stats.map((s) => s.value), [1500, 900, 600, 2]);
      expect(m.rowCount, 2);
      expect(m.rows.first.title, 'a'); // ongoing before delivered
    });
  });

  group('PDF', () {
    ReportModel model(int rows, {String who = 'Ali'}) => ReportModel(
      title: 'Activity report',
      periodLabel: 'December',
      generatedAt: now,
      currencyCode: 'PKR',
      filterSummary: const ['Date: December', 'Types: Expenses, Income'],
      stats: const [
        ReportStat('Income', 100000, 'Rs 1,000.00'),
        ReportStat('Records', 3, '3', isCount: true),
      ],
      categories: [ReportBar('Food', 5000, 'Rs 50.00', 0.5)],
      comparisons: const [
        ReportComparison(
          label: 'Spent',
          currentMinor: 5,
          previousMinor: 2,
          currentText: 'Rs 0.05',
          previousText: 'Rs 0.02',
        ),
      ],
      rows: [
        for (var i = 0; i < rows; i++)
          ReportRow(
            date: DateTime(2026, 12, 1).add(Duration(days: i % 28)),
            title: '$who $i',
            detail: 'Expense | Food',
            amountMinor: -100,
            amountText: '- Rs 1.00',
          ),
      ],
    );

    test('bytes are a PDF and the row count is the filter total', () async {
      final r = await buildReportPdf(model(120), loadFonts());
      expect(String.fromCharCodes(r.bytes.take(5)), '%PDF-');
      expect(r.rowCount, 120);
      expect(r.pageCount, greaterThan(1));
      expect(r.bytes.length, greaterThan(5000));
    });

    test(
      'an empty filter still produces a one-page PDF with zero rows',
      () async {
        final r = await buildReportPdf(model(0), loadFonts());
        expect(r.rowCount, 0);
        expect(r.pageCount, 1);
      },
    );

    test('Urdu names are accepted and set in the Arabic font', () async {
      expect(hasArabicScript('احمد علی'), isTrue);
      expect(hasArabicScript('Ahmed'), isFalse);
      expect(startsRtl('احمد Ali'), isTrue);
      expect(startsRtl('Ali احمد'), isFalse);
      expect(startsRtl('12 احمد'), isTrue);
      final r = await buildReportPdf(model(5, who: 'احمد علی'), loadFonts());
      expect(r.rowCount, 5);
      // Plain bytes: the Naskh face was embedded.
      expect(String.fromCharCodes(r.bytes), contains('NotoNaskhArabic'));
    });

    test('mixed Urdu and English splits into script runs', () {
      final runs = splitScriptRuns('Sara Khan (سارہ)');
      expect(runs.map((r) => r.text), ['Sara Khan', '(سارہ)']);
      expect(runs.map((r) => r.arabic), [false, true]);
      expect(runs.first.spaceAfter, isTrue);
      final lead = splitScriptRuns('احمد - Ali');
      expect(lead.map((r) => r.text), ['احمد -', 'Ali']);
      expect(lead.first.arabic, isTrue);
      expect(splitScriptRuns('Plain text').single.arabic, isFalse);
      expect(splitScriptRuns('12 احمد').single.text, '12 احمد');
    });

    test('mixed-script rows build without losing a row', () async {
      final r = await buildReportPdf(model(7, who: 'Sara (سارہ)'), loadFonts());
      expect(r.rowCount, 7);
    });

    test('renderReportPdf builds off the calling isolate', () async {
      final r = await renderReportPdf(model(40), loadFonts());
      expect(r.rowCount, 40);
      expect(String.fromCharCodes(r.bytes.take(4)), '%PDF');
    });

    test('a 5,000-row export completes', () async {
      final sw = Stopwatch()..start();
      final r = await renderReportPdf(model(5000), loadFonts());
      expect(r.rowCount, 5000);
      expect(r.pageCount, greaterThan(50));
      // Generous: the point is that it finishes, off the UI isolate.
      expect(sw.elapsed, lessThan(const Duration(seconds: 90)));
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('file names are safe and dated', () {
      expect(reportFileName(model(0)), 'xpense-activity-report-20261210.pdf');
    });
  });
}

final activityMonthOfDec = DateRangeFilter.custom(
  DateTime(2026, 12, 1),
  DateTime(2027, 1, 1).subtract(const Duration(microseconds: 1)),
);
