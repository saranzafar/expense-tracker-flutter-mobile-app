// drift exports SQL `isNull`/`isNotNull` expressions that collide with the
// matcher package's identically-named matchers.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/data/database.dart';

/// Undo paths on the loan and project detail pages put back exactly what was
/// there: original ids, original timestamps, nothing for a deleted project.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<ProjectRow> insertProject() async {
    await db
        .into(db.projects)
        .insert(
          ProjectsCompanion.insert(
            name: 'Bakery POS App',
            totalAmountMinor: 30000000,
            startDate: DateTime(2026, 2, 5),
          ),
        );
    return (db.select(db.projects)..limit(1)).getSingle();
  }

  Future<ProjectPaymentRow> onlyPayment() =>
      (db.select(db.projectPayments)..limit(1)).getSingle();

  Future<List<RecordRow>> allRecords() => db.select(db.records).get();

  test('payment undo restores both rows with their ids and edits', () async {
    final p = await insertProject();
    await db.addProjectPayment(
      projectId: p.id,
      projectName: p.name,
      amountMinor: 500000,
      note: 'Advance',
      paidAt: DateTime(2026, 3, 1),
    );
    final pay = await onlyPayment();
    final income = (await allRecords()).single;
    // An edit made to the mirrored income from the Records screen.
    await (db.update(db.records)..where((r) => r.id.equals(income.id))).write(
      const RecordsCompanion(description: Value('Renamed')),
    );

    final deleted = await db.deleteProjectPaymentForUndo(pay.id);
    expect(deleted, isNotNull);
    expect(await allRecords(), isEmpty);

    await db.restoreProjectPayment(deleted!);
    expect((await onlyPayment()).id, pay.id);
    final back = (await allRecords()).single;
    expect(back.id, income.id);
    expect(back.projectPaymentId, pay.id);
    expect(back.description, 'Renamed');
  });

  test('payment undo does nothing once the project is deleted', () async {
    final p = await insertProject();
    await db.addProjectPayment(
      projectId: p.id,
      projectName: p.name,
      amountMinor: 500000,
      paidAt: DateTime(2026, 3, 1),
    );
    final deleted = await db.deleteProjectPaymentForUndo(
      (await onlyPayment()).id,
    );
    await db.deleteProject(p.id);

    await db.restoreProjectPayment(deleted!);
    expect(await db.select(db.projectPayments).get(), isEmpty);
    expect(await allRecords(), isEmpty, reason: 'no orphan income');
  });

  test('restoreProjectCompletedAt puts the original date back', () async {
    final p = await insertProject();
    final original = DateTime(2026, 4, 2, 10);
    await db.restoreProjectCompletedAt(p.id, original);
    await db.setProjectCompleted(p.id, completed: false);
    await db.restoreProjectCompletedAt(p.id, original);
    expect((await db.watchProject(p.id).first)!.completedAt, original);
  });

  test('restoreLoanReturned puts the original settle date back', () async {
    await db
        .into(db.records)
        .insert(
          RecordsCompanion.insert(
            id: const Value('loan-1'),
            amountMinor: 100000,
            type: RecordType.loanGiven,
            occurredAt: DateTime(2026, 1, 1),
            counterparty: const Value('Ali'),
          ),
        );
    final settledOn = DateTime(2026, 2, 3, 9);
    await db.restoreLoanReturned(
      'loan-1',
      returned: true,
      returnedAt: settledOn,
    );
    await db.markLoanReturned('loan-1', returned: false);
    await db.restoreLoanReturned(
      'loan-1',
      returned: true,
      returnedAt: settledOn,
    );
    final loan = await (db.select(
      db.records,
    )..where((r) => r.id.equals('loan-1'))).getSingle();
    expect(loan.returned, isTrue);
    expect(loan.returnedAt, settledOn);
  });
}
