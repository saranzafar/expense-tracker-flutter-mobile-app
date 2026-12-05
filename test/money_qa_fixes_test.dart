// drift exports SQL `isNull`/`isNotNull` expressions that collide with the
// matcher package's identically-named matchers.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/currency.dart';
import 'package:xpense_traker/core/split.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/features/loans/ui/loan_row.dart';
import 'package:xpense_traker/features/money/ui/money_common.dart';
import 'package:xpense_traker/features/projects/ui/projects_board.dart';

Widget _host(Widget child, {double width = 400, double scale = 1}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );

/// The detail line as AppListRow hosts it: inherited style, one line,
/// ellipsis.
Widget _detail(Widget child) => DefaultTextStyle(
  style: const TextStyle(fontSize: 14, color: Color(0xFF000000)),
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
  child: child,
);

void main() {
  group('splits in zero-decimal currencies are whole units', () {
    final pkr = currencyByCode('PKR');
    final jpy = currencyByCode('JPY');
    final usd = currencyByCode('USD');

    test('splitStepMinor', () {
      expect(splitStepMinor(pkr), 100);
      expect(splitStepMinor(jpy), 100);
      expect(splitStepMinor(usd), 1);
    });

    test('Rs 100 three ways is 34/33/33 rupees', () {
      expect(
        computeShares(10000, const EqualSplit({'a', 'b', 'c'}), stepMinor: 100),
        {'a': 3400, 'b': 3300, 'c': 3300},
      );
    });

    test('percent and shares also split whole yen', () {
      final pc = computeShares(
        100000,
        const PercentSplit({'a': 3333, 'b': 3333, 'c': 3334}),
        stepMinor: 100,
      );
      expect(pc.values.every((v) => v % 100 == 0), isTrue);
      expect(pc.values.fold(0, (a, b) => a + b), 100000);

      final sh = computeShares(
        70000,
        const SharesSplit({'a': 1, 'b': 1, 'c': 1}),
        stepMinor: 100,
      );
      expect(sh.values.every((v) => v % 100 == 0), isTrue);
      expect(sh.values.fold(0, (a, b) => a + b), 70000);
    });

    test('a total that is not whole units still sums exactly', () {
      final out = computeShares(
        10050,
        const EqualSplit({'a', 'b', 'c'}),
        stepMinor: 100,
      );
      expect(out.values.fold(0, (a, b) => a + b), 10050);
    });

    test('two-decimal currencies are unchanged', () {
      expect(computeShares(10000, const EqualSplit({'a', 'b', 'c'})), {
        'a': 3334,
        'b': 3333,
        'c': 3333,
      });
    });

    test('exact amounts are taken as typed', () {
      expect(
        computeShares(
          10000,
          const ExactSplit({'a': 6000, 'b': 4000}),
          stepMinor: 100,
        ),
        {'a': 6000, 'b': 4000},
      );
    });
  });

  group('repayment delete / undo keeps the loan as it was', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<RecordRow> loan() =>
        (db.select(db.records)..where((r) => r.id.equals('loan'))).getSingle();

    Future<void> insertLoan() => db
        .into(db.records)
        .insert(
          RecordsCompanion.insert(
            id: const Value('loan'),
            amountMinor: 100000,
            type: RecordType.loanGiven,
            occurredAt: DateTime(2026, 3, 1),
            counterparty: const Value('Ali'),
          ),
        );

    Future<LoanPayment> onlyPayment() => db.select(db.loanPayments).getSingle();

    test('a forgiven loan stays settled when a repayment is deleted', () async {
      await insertLoan();
      await db.addLoanPayment(
        loanId: 'loan',
        amountMinor: 40000,
        paidAt: DateTime(2026, 4, 1),
      );
      await db.markLoanReturned('loan', returned: true);
      final settledAt = (await loan()).returnedAt;
      final pay = await onlyPayment();

      await db.deleteLoanPayment(pay.id);
      expect((await loan()).returned, isTrue);
      expect((await loan()).returnedAt, settledAt);

      await db.restoreLoanPayment(
        pay,
        loanReturned: true,
        loanReturnedAt: settledAt,
      );
      expect((await loan()).returned, isTrue);
      expect(await onlyPayment(), pay);
    });

    test('adding a partial repayment never re-opens a forgiven loan', () async {
      await insertLoan();
      await db.markLoanReturned('loan', returned: true);
      await db.addLoanPayment(
        loanId: 'loan',
        amountMinor: 10000,
        paidAt: DateTime(2026, 4, 1),
      );
      expect((await loan()).returned, isTrue);
    });

    test(
      'an auto-settled loan round-trips exactly through delete + undo',
      () async {
        await insertLoan();
        await db.addLoanPayment(
          loanId: 'loan',
          amountMinor: 100000,
          paidAt: DateTime(2026, 4, 1),
        );
        final before = await loan();
        final pay = await onlyPayment();
        expect(before.returned, isTrue);

        await db.deleteLoanPayment(pay.id);
        expect((await loan()).returned, isFalse, reason: 're-opens');

        await db.restoreLoanPayment(
          pay,
          loanReturned: before.returned,
          loanReturnedAt: before.returnedAt,
        );
        final after = await loan();
        expect(after.returned, isTrue);
        expect(after.returnedAt, before.returnedAt);
        expect(await onlyPayment(), pay, reason: 'same id and createdAt');
      },
    );
  });

  group('ProjectDetailLine', () {
    const money = 'Rs 315,000 of Rs 450,000';
    const compact = 'Rs 315,000 of 450,000';

    testWidgets('narrow at 1.3x: the amounts are never ellipsised', (
      tester,
    ) async {
      for (final width in [260.0, 200.0, 160.0, 120.0, 60.0]) {
        await tester.pumpWidget(
          _host(
            _detail(
              const ProjectDetailLine(
                money: money,
                compactMoney: compact,
                due: 'due 2 Sep',
              ),
            ),
            width: width,
            scale: 1.3,
          ),
        );
        expect(tester.takeException(), isNull, reason: 'width $width');
        final amount = find.byWidgetPredicate(
          (w) => w is Text && (w.data == money || w.data == compact),
        );
        expect(amount, findsOneWidget, reason: 'width $width');
        final para = tester.renderObject<RenderParagraph>(
          find.descendant(of: amount, matching: find.byType(RichText)),
        );
        expect(para.didExceedMaxLines, isFalse, reason: 'width $width');
        expect(tester.getRect(amount).width, lessThanOrEqualTo(width + 0.01));
      }
    });
  });

  group('LoanDetailLine', () {
    testWidgets('the note gives way; the due date stays whole', (tester) async {
      for (final scale in [1.0, 1.3]) {
        await tester.pumpWidget(
          _host(
            _detail(
              const LoanDetailLine(
                lead: 'Car service advance for the long trip',
                due: 'overdue 10 days',
                dueColor: Color(0xFFFF0000),
              ),
            ),
            width: 400,
            scale: scale,
          ),
        );
        expect(tester.takeException(), isNull);
        final due = find.text(' · overdue 10 days');
        expect(due, findsOneWidget, reason: 'scale $scale');
        final para = tester.renderObject<RenderParagraph>(
          find.descendant(of: due, matching: find.byType(RichText)),
        );
        expect(para.didExceedMaxLines, isFalse);
        expect(tester.widget<Text>(due).style?.color, const Color(0xFFFF0000));
        final lead = tester.widget<Text>(
          find.text('Car service advance for the long trip'),
        );
        expect(lead.style?.color, isNull, reason: 'only the due part is red');
      }
    });
  });

  testWidgets('MoneyButton wraps rather than cutting its label at 1.3x', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        MoneyButton(label: 'Record payment', onPressed: () {}),
        width: 180,
        scale: 1.3,
      ),
    );
    expect(tester.takeException(), isNull);
    final para = tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.text('Record payment'),
        matching: find.byType(RichText),
      ),
    );
    expect(para.didExceedMaxLines, isFalse);
  });
}
