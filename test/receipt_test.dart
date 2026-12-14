// drift exports SQL `isNull`/`isNotNull` expressions that collide with the
// matcher package's identically-named matchers.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/currency.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/features/shared/receipt/receipt_data.dart';
import 'package:xpense_traker/features/shared/receipt/receipt_text.dart';

final _pkr = currencyByCode('PKR');
final _usd = currencyByCode('USD');
final _issued = DateTime(2026, 12, 12);

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  var seq = 0;
  Future<RecordRow> loan({
    RecordType type = RecordType.loanGiven,
    int amountMinor = 100000,
    String who = 'Ali',
    DateTime? due,
    String? note,
  }) async {
    final id = 'a1b2c3d4-0000-0000-0000-${(seq++).toString().padLeft(12, '0')}';
    await db.into(db.records).insert(
          RecordsCompanion.insert(
            id: Value(id),
            amountMinor: amountMinor,
            type: type,
            occurredAt: DateTime(2026, 11, 1),
            counterparty: Value(who),
            expectedReturnAt: Value(due),
            description: Value(note),
          ),
        );
    return (db.select(db.records)..where((r) => r.id.equals(id))).getSingle();
  }

  Future<RecordRow> reloadLoan(String id) =>
      (db.select(db.records)..where((r) => r.id.equals(id))).getSingle();

  Future<List<LoanPayment>> pays(String loanId) =>
      db.watchLoanPayments(loanId).first;

  group('loan statement', () {
    test('zero instalments: everything is still remaining', () async {
      final l = await loan(due: DateTime(2026, 12, 20));
      final d = ReceiptData.loan(
        loan: l,
        payments: await pays(l.id),
        currency: _pkr,
        issuedAt: _issued,
      );
      expect(d.heading, 'You owe me');
      expect(d.lines, isEmpty);
      expect(d.paidMinor, 0);
      expect(d.remainingMinor, 100000);
      expect(d.dueAt, DateTime(2026, 12, 20));
      expect(d.reference, 'A1B2C3D4');
      final t = receiptText(d);
      expect(t, contains('Nothing paid yet.'));
      expect(t, contains('You owe me ${formatMoney(100000, _pkr)}'));
    });

    test('borrowed loan reads "I owe you"', () async {
      final l = await loan(type: RecordType.loanTaken, who: 'Father');
      final d = ReceiptData.loan(
        loan: l,
        payments: const [],
        currency: _pkr,
        issuedAt: _issued,
      );
      expect(d.heading, 'I owe you');
      expect(receiptText(d), contains('I owe you'));
    });

    test('partial repayments: paid and remaining match loanOutstanding',
        () async {
      final l = await loan();
      await db.addLoanPayment(
          loanId: l.id, amountMinor: 30000, paidAt: DateTime(2026, 11, 10));
      await db.addLoanPayment(
          loanId: l.id, amountMinor: 20000, paidAt: DateTime(2026, 11, 20));
      final d = ReceiptData.loan(
        loan: await reloadLoan(l.id),
        payments: await pays(l.id),
        currency: _pkr,
        issuedAt: _issued,
      );
      expect(d.lines.map((x) => x.amountMinor), [30000, 20000]);
      expect(d.paidMinor, 50000);
      expect(d.remainingMinor, 50000);
      expect(d.extraMinor, 0);
      expect(d.settled, isFalse);
    });

    test('settled by repayments: remaining 0, no due date', () async {
      final l = await loan(due: DateTime(2026, 12, 20));
      await db.addLoanPayment(
          loanId: l.id, amountMinor: 100000, paidAt: DateTime(2026, 11, 10));
      final d = ReceiptData.loan(
        loan: await reloadLoan(l.id),
        payments: await pays(l.id),
        currency: _pkr,
        issuedAt: _issued,
      );
      expect(d.settled, isTrue);
      expect(d.remainingMinor, 0);
      expect(d.dueAt, isNull);
      expect(receiptText(d), contains('Status: Settled'));
    });

    test('forgiven early: settled with money unpaid still says 0 remaining',
        () async {
      final l = await loan();
      await db.addLoanPayment(
          loanId: l.id, amountMinor: 40000, paidAt: DateTime(2026, 11, 10));
      await db.markLoanReturned(l.id, returned: true);
      final d = ReceiptData.loan(
        loan: await reloadLoan(l.id),
        payments: await pays(l.id),
        currency: _pkr,
        issuedAt: _issued,
      );
      expect(d.paidMinor, 40000);
      expect(d.remainingMinor, 0);
      expect(d.settled, isTrue);
      expect(d.closedShortMinor, 60000);
      expect(receiptText(d), contains('Closed with'));
      expect(receiptText(d), contains('not repaid'));
    });

    test('marked returned with no instalments: nothing reported unpaid',
        () async {
      final l = await loan();
      await db.markLoanReturned(l.id, returned: true);
      final d = ReceiptData.loan(
        loan: await reloadLoan(l.id),
        payments: await pays(l.id),
        currency: _pkr,
        issuedAt: _issued,
      );
      expect(d.settled, isTrue);
      expect(d.closedShortMinor, 0);
      expect(receiptText(d), isNot(contains('not repaid')));
    });

    test('fully repaid loan has no "not repaid" line', () async {
      final l = await loan();
      await db.addLoanPayment(
          loanId: l.id, amountMinor: 100000, paidAt: DateTime(2026, 11, 10));
      final d = ReceiptData.loan(
        loan: await reloadLoan(l.id),
        payments: await pays(l.id),
        currency: _pkr,
        issuedAt: _issued,
      );
      expect(d.closedShortMinor, 0);
      expect(receiptText(d), isNot(contains('not repaid')));
    });

    test('over-paid: remaining clamps at 0 and the extra is shown', () async {
      final l = await loan();
      await db.addLoanPayment(
          loanId: l.id, amountMinor: 70000, paidAt: DateTime(2026, 11, 10));
      await db.addLoanPayment(
          loanId: l.id, amountMinor: 50000, paidAt: DateTime(2026, 11, 20));
      final d = ReceiptData.loan(
        loan: await reloadLoan(l.id),
        payments: await pays(l.id),
        currency: _pkr,
        issuedAt: _issued,
      );
      expect(d.paidMinor, 120000);
      expect(d.remainingMinor, 0);
      expect(d.extraMinor, 20000);
      expect(receiptText(d),
          contains('Paid beyond the amount: ${formatMoney(20000, _pkr)}'));
    });

    test('an instalment statement is cut at that instalment', () async {
      final l = await loan();
      await db.addLoanPayment(
          loanId: l.id, amountMinor: 30000, paidAt: DateTime(2026, 11, 10));
      await db.addLoanPayment(
          loanId: l.id, amountMinor: 20000, paidAt: DateTime(2026, 11, 20));
      final all = await pays(l.id);
      final first = all.firstWhere((p) => p.amountMinor == 30000);
      final d = ReceiptData.loan(
        loan: await reloadLoan(l.id),
        payments: all,
        currency: _pkr,
        issuedAt: _issued,
        focusPaymentId: first.id,
      );
      expect(d.instalmentNumber, 1);
      expect(d.lines, hasLength(1));
      expect(d.lines.single.highlight, isTrue);
      expect(d.paidMinor, 30000);
      expect(d.remainingMinor, 70000);
    });

    test('the loan description is included, instalment notes never are',
        () async {
      final l = await loan(note: 'Bike deposit');
      await db.addLoanPayment(
          loanId: l.id,
          amountMinor: 10000,
          note: 'wedding gift money',
          paidAt: DateTime(2026, 11, 10));
      final d = ReceiptData.loan(
        loan: l,
        payments: await pays(l.id),
        currency: _pkr,
        issuedAt: _issued,
      );
      expect(d.note, 'Bike deposit');
      expect(receiptText(d), isNot(contains('wedding')));
    });
  });

  group('currencies', () {
    test('PKR has no decimals, USD has two', () async {
      final l = await loan(amountMinor: 123456);
      final pkr = receiptText(ReceiptData.loan(
          loan: l, payments: const [], currency: _pkr, issuedAt: _issued));
      final usd = receiptText(ReceiptData.loan(
          loan: l, payments: const [], currency: _usd, issuedAt: _issued));
      expect(pkr, contains(formatMoney(123456, _pkr)));
      expect(formatMoney(123456, _pkr), isNot(contains('.')));
      expect(usd, contains(formatMoney(123456, _usd)));
      expect(formatMoney(123456, _usd), endsWith('1,234.56'));
    });
  });

  group('project statement', () {
    Future<ProjectRow> project({DateTime? end, bool complete = false}) async {
      await db.into(db.projects).insert(
            ProjectsCompanion.insert(
              id: const Value('p1p1p1p1-0000-0000-0000-000000000000'),
              name: 'Website',
              totalAmountMinor: 100000,
              startDate: DateTime(2026, 10, 1),
              endDate: Value(end),
            ),
          );
      if (complete) await db.setProjectCompleted('p1p1p1p1-0000-0000-0000-000000000000', completed: true);
      return (db.select(db.projects)).getSingle();
    }

    Future<List<ProjectPaymentRow>> ppays(String id) =>
        db.watchProjectPayments(id).first;

    test('the 1000 / 500 / 500 case', () async {
      final p = await project(end: DateTime(2026, 12, 31));
      await db.addProjectPayment(
        projectId: p.id,
        projectName: p.name,
        amountMinor: 50000,
        paidAt: DateTime(2026, 11, 5),
      );
      final d = ReceiptData.project(
        project: p,
        payments: await ppays(p.id),
        currency: _pkr,
        issuedAt: _issued,
      );
      expect(d.heading, 'Project statement');
      expect(d.principalMinor, 100000);
      expect(d.paidMinor, 50000);
      expect(d.remainingMinor, 50000);
      expect(d.dueAt, DateTime(2026, 12, 31));
      final t = receiptText(d);
      expect(t, contains('Project: Website'));
      expect(t, contains('Project total: ${formatMoney(100000, _pkr)}'));
      expect(t, contains(': ${formatMoney(50000, _pkr)}'));
      expect(t, contains('Remaining: ${formatMoney(50000, _pkr)}'));
    });

    test('zero payments and a completed mark', () async {
      final p = await project(complete: true);
      final d = ReceiptData.project(
        project: p,
        payments: const [],
        currency: _usd,
        issuedAt: _issued,
      );
      expect(d.remainingMinor, 100000);
      expect(d.statusLabel, 'Completed');
    });
  });

  group('wording', () {
    test('never claims success or carries a transaction id', () async {
      final l = await loan();
      await db.addLoanPayment(
          loanId: l.id, amountMinor: 100000, paidAt: DateTime(2026, 11, 10));
      final t = receiptText(ReceiptData.loan(
        loan: await reloadLoan(l.id),
        payments: await pays(l.id),
        currency: _pkr,
        issuedAt: _issued,
      )).toLowerCase();
      expect(t, isNot(contains('success')));
      expect(t, isNot(contains('transaction')));
      expect(t, isNot(contains('tid')));
    });

    test('right-to-left names are isolated, plain names are not', () {
      expect(isolate('Ali'), 'Ali');
      final u = isolate('علی خان');
      expect(u.runes.first, 0x2068);
      expect(u.runes.last, 0x2069);
    });
  });
}
