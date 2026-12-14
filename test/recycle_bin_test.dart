import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/recycle_bin.dart';

void main() {
  late AppDatabase db;
  var now = DateTime(2026, 12, 12, 10);

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    now = DateTime(2026, 12, 12, 10);
    db.binClock = () => now;
  });
  tearDown(() => db.close());

  Future<void> project({int paid = 30000}) async {
    await db.upsertProject(ProjectsCompanion.insert(
      id: const Value('p1'),
      name: 'Site',
      totalAmountMinor: 100000,
      startDate: DateTime(2026, 1, 1),
      categoryId: const Value('c1'),
    ));
    await db.addProjectPayment(
      projectId: 'p1',
      projectName: 'Site',
      projectCategoryId: 'c1',
      amountMinor: paid,
      paidAt: DateTime(2026, 1, 3),
    );
  }

  Future<void> invariantHolds() async {
    final pays = await db.select(db.projectPayments).get();
    final incomes = (await db.select(db.records).get())
        .where((r) => r.projectPaymentId != null)
        .toList();
    expect(incomes.map((r) => r.projectPaymentId).toSet(),
        pays.map((p) => p.id).toSet());
    expect(incomes.length, pays.length);
  }

  Future<void> loan() async {
    await db.upsertRecord(RecordsCompanion.insert(
      id: const Value('l1'),
      amountMinor: 10000,
      type: RecordType.loanGiven,
      occurredAt: DateTime(2026, 1, 1),
      counterparty: const Value('Ali'),
    ));
    await db.addLoanPayment(
        loanId: 'l1', amountMinor: 4000, paidAt: DateTime(2026, 1, 2));
  }

  test('record round trip keeps every field', () async {
    await db.upsertRecord(RecordsCompanion.insert(
      id: const Value('r1'),
      amountMinor: 1234,
      type: RecordType.expense,
      description: const Value('Lunch'),
      occurredAt: DateTime(2026, 3, 4, 12, 30),
      categoryId: const Value('c1'),
    ));
    final before = await db.select(db.records).getSingle();
    final binId = await db.deleteRecord('r1');
    expect(binId, isNotNull);
    expect(await db.select(db.records).get(), isEmpty);
    final t = await db.select(db.trash).getSingle();
    expect((t.kind, t.title, t.amountMinor), ('record', 'Lunch', 1234));
    expect(t.deletedAt, now);

    final r = await db.restoreFromBin(binId!);
    expect(r.ok, isTrue);
    expect(await db.select(db.records).getSingle(), before);
    expect(await db.select(db.trash).get(), isEmpty);
  });

  test('loan takes its instalments, restores flags and instalments', () async {
    await loan();
    await db.markLoanReturned('l1', returned: true);
    final loanBefore = await db.select(db.records).getSingle();
    final payBefore = await db.select(db.loanPayments).getSingle();
    final binId = await db.deleteRecord('l1');
    expect(await db.select(db.loanPayments).get(), isEmpty,
        reason: 'no orphan instalments');
    expect((await db.select(db.trash).getSingle()).kind, 'loan');

    await db.restoreFromBin(binId!);
    expect(await db.select(db.records).getSingle(), loanBefore);
    expect(await db.select(db.loanPayments).getSingle(), payBefore);
  });

  test('project with payments and income comes back whole', () async {
    await project();
    await db.addProjectPayment(
        projectId: 'p1',
        projectName: 'Site',
        amountMinor: 500,
        paidAt: DateTime(2026, 2, 1));
    final p0 = await db.select(db.projects).getSingle();
    final pays0 = await db.select(db.projectPayments).get();
    final recs0 = await db.select(db.records).get();

    final binId = await db.deleteProject('p1');
    expect(await db.select(db.projects).get(), isEmpty);
    expect(await db.select(db.projectPayments).get(), isEmpty);
    expect(await db.select(db.records).get(), isEmpty);
    expect((await db.select(db.trash).getSingle()).kind, 'project');

    expect((await db.restoreFromBin(binId!)).ok, isTrue);
    expect(await db.select(db.projects).getSingle(), p0);
    expect((await db.select(db.projectPayments).get()).toSet(), pays0.toSet());
    expect((await db.select(db.records).get()).toSet(), recs0.toSet());
    await invariantHolds();
  });

  test('project payment: income mirror goes and returns, invariant holds',
      () async {
    await project();
    final pay = await db.select(db.projectPayments).getSingle();
    final income = await db.select(db.records).getSingle();
    final binId = await db.deleteProjectPayment(pay.id);
    await invariantHolds();
    expect(await db.select(db.records).get(), isEmpty);

    await db.restoreFromBin(binId!);
    expect(await db.select(db.projectPayments).getSingle(), pay);
    expect(await db.select(db.records).getSingle(), income);
    await invariantHolds();
  });

  test('payment whose project is binned is blocked, nothing orphaned',
      () async {
    await project();
    final pay = await db.select(db.projectPayments).getSingle();
    final payBin = await db.deleteProjectPayment(pay.id);
    final projBin = await db.deleteProject('p1');

    final r = await db.restoreFromBin(payBin!);
    expect(r.status, BinRestoreStatus.blocked);
    expect(r.message, contains('project first'));
    expect(await db.select(db.projectPayments).get(), isEmpty);
    expect(await db.select(db.records).get(), isEmpty);
    expect(await db.select(db.trash).get(), hasLength(2));

    await db.restoreFromBin(projBin!);
    expect((await db.restoreFromBin(payBin)).ok, isTrue);
    await invariantHolds();
  });

  test('income record binned, then project binned: record restore is blocked',
      () async {
    await project();
    final income = await db.select(db.records).getSingle();
    final recBin = await db.deleteRecord(income.id);
    await db.deleteProject('p1');
    expect((await db.restoreFromBin(recBin!)).status, BinRestoreStatus.blocked);
    expect(await db.select(db.records).get(), isEmpty);
  });

  test('loan payment: restores the loan settled mark exactly', () async {
    await loan();
    await db.addLoanPayment(
        loanId: 'l1', amountMinor: 6000, paidAt: DateTime(2026, 1, 5));
    final settled = await db.select(db.records).getSingle();
    expect(settled.returned, isTrue);
    final pay = (await db.select(db.loanPayments).get())
        .firstWhere((p) => p.amountMinor == 6000);

    final binId = await db.deleteLoanPayment(pay.id);
    expect((await db.select(db.records).getSingle()).returned, isFalse);
    await db.restoreFromBin(binId!);
    expect(await db.select(db.records).getSingle(), settled);
    expect(await db.repaidTotal('l1'), 10000);
  });

  test('loan payment restore never re-opens a loan settled since', () async {
    await loan(); // 10000 lent, 4000 repaid, still open
    final pay = await db.select(db.loanPayments).getSingle();
    final binId = await db.deleteLoanPayment(pay.id); // snapshot: returned=false
    await db.markLoanReturned('l1', returned: true); // forgiven afterwards
    final settled = await db.select(db.records).getSingle();
    expect(settled.returned, isTrue);

    await db.restoreFromBin(binId!);
    expect(await db.select(db.records).getSingle(), settled);
    expect(await db.repaidTotal('l1'), 4000);
  });

  test('loan payment restore settles when repayments now cover the loan',
      () async {
    await loan();
    final pay = await db.select(db.loanPayments).getSingle();
    final binId = await db.deleteLoanPayment(pay.id);
    await db.addLoanPayment(
        loanId: 'l1', amountMinor: 6000, paidAt: DateTime(2026, 1, 5));
    expect((await db.select(db.records).getSingle()).returned, isFalse);
    await db.restoreFromBin(binId!); // 6000 + 4000 covers 10000
    expect((await db.select(db.records).getSingle()).returned, isTrue);
  });

  test('loan payment whose loan is binned is blocked', () async {
    await loan();
    final pay = await db.select(db.loanPayments).getSingle();
    final payBin = await db.deleteLoanPayment(pay.id);
    await db.deleteRecord('l1');
    final r = await db.restoreFromBin(payBin!);
    expect(r.status, BinRestoreStatus.blocked);
    expect(await db.select(db.loanPayments).get(), isEmpty);
  });

  test('category restore re-links only rows still uncategorised', () async {
    await db.into(db.categories).insert(
        CategoriesCompanion.insert(id: const Value('c1'), name: 'Food'));
    await db.into(db.categories).insert(
        CategoriesCompanion.insert(id: const Value('c2'), name: 'Fuel'));
    for (final id in ['a', 'b']) {
      await db.upsertRecord(RecordsCompanion.insert(
        id: Value(id),
        amountMinor: 100,
        type: RecordType.expense,
        occurredAt: DateTime(2026, 1, 1),
        categoryId: const Value('c1'),
      ));
    }
    final binId = await db.deleteCategory('c1');
    expect((await db.select(db.records).get()).every((r) => r.categoryId == null),
        isTrue);
    // The user re-categorises b in the meantime.
    await (db.update(db.records)..where((r) => r.id.equals('b')))
        .write(const RecordsCompanion(categoryId: Value('c2')));

    await db.restoreFromBin(binId!);
    final byId = {for (final r in await db.select(db.records).get()) r.id: r};
    expect(byId['a']!.categoryId, 'c1');
    expect(byId['b']!.categoryId, 'c2');
    expect(
        (await db.select(db.categories).get()).map((c) => c.name).toSet(),
        {'Food', 'Fuel'});
  });

  test('undo of an add (bin: false) leaves the bin empty', () async {
    await loan();
    final pay = await db.select(db.loanPayments).getSingle();
    expect(await db.deleteLoanPayment(pay.id, bin: false), isNull);
    expect(await db.deleteRecord('l1', bin: false), isNull);
    expect(await db.select(db.trash).get(), isEmpty);
  });

  test('purge drops entries past retention and orphan instalments', () async {
    await db.upsertRecord(RecordsCompanion.insert(
        id: const Value('old'),
        amountMinor: 1,
        type: RecordType.expense,
        occurredAt: DateTime(2026, 1, 1)));
    await db.deleteRecord('old');
    now = now.add(const Duration(days: 20));
    await db.upsertRecord(RecordsCompanion.insert(
        id: const Value('new'),
        amountMinor: 1,
        type: RecordType.expense,
        occurredAt: DateTime(2026, 1, 1)));
    await db.deleteRecord('new');
    // A legacy orphan from before the bin.
    await db.into(db.loanPayments).insert(LoanPaymentsCompanion.insert(
        loanId: 'ghost', amountMinor: 5, paidAt: DateTime(2026, 1, 1)));

    expect(await db.purgeExpiredBin(now.add(const Duration(days: 9))), 0);
    expect(await db.purgeExpiredBin(now.add(const Duration(days: 11))), 1);
    final left = await db.select(db.trash).get();
    expect(left.single.title, 'Expense');
    expect(binDaysLeft(left.single, now), 30);
    expect(binDaysLeft(left.single, now.add(const Duration(days: 29, hours: 1))), 1);
    expect(await db.select(db.loanPayments).get(), isEmpty);
  });

  test('empty bin and double restore are safe', () async {
    await db.upsertRecord(RecordsCompanion.insert(
        id: const Value('r'),
        amountMinor: 1,
        type: RecordType.expense,
        occurredAt: DateTime(2026, 1, 1)));
    final binId = await db.deleteRecord('r');
    expect((await db.restoreFromBin(binId!)).ok, isTrue);
    expect((await db.restoreFromBin(binId)).status, BinRestoreStatus.gone);
    expect(await db.select(db.records).get(), hasLength(1));
    await db.deleteRecord('r');
    expect(await db.emptyBin(), 1);
    expect(await db.select(db.trash).get(), isEmpty);
  });
}
