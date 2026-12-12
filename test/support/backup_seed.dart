import 'package:drift/drift.dart' show Value;
import 'package:xpense_traker/data/database.dart';

DateTime _t(int day, [int hour = 12]) => DateTime.utc(2026, 5, day, hour);

/// A ledger that touches every kind of row the backup has to carry: plain
/// records, both loan directions with instalments, a project with a payment
/// (and so its mirrored income), and a group with an expense (and so my
/// mirrored share), plus the outbox and the sync cursor.
Future<void> seedLedger(AppDatabase db) async {
  await db.into(db.categories).insert(CategoriesCompanion.insert(
        id: const Value('c-food'),
        name: 'Food',
        createdAt: Value(_t(1)),
      ));
  await db.into(db.categories).insert(CategoriesCompanion.insert(
        id: const Value('c-pay'),
        name: 'Salary',
        createdAt: Value(_t(1)),
      ));

  Future<void> rec(
    String id,
    int amount,
    RecordType type,
    int day, {
    String? desc,
    String? cat,
    String? who,
    DateTime? due,
  }) =>
      db.into(db.records).insert(RecordsCompanion.insert(
            id: Value(id),
            amountMinor: amount,
            type: type,
            description: Value(desc),
            occurredAt: _t(day),
            createdAt: Value(_t(day)),
            categoryId: Value(cat),
            counterparty: Value(who),
            expectedReturnAt: Value(due),
          ));

  await rec('r-lunch', 12345, RecordType.expense, 2, desc: 'Lunch', cat: 'c-food');
  await rec('r-salary', 500000, RecordType.income, 3, desc: 'Salary', cat: 'c-pay');
  await rec('r-lent', 100000, RecordType.loanGiven, 4,
      desc: 'To Ali', who: 'Ali', due: _t(20));
  await rec('r-borrowed', 50000, RecordType.loanTaken, 5,
      desc: 'From Sara', who: 'Sara');
  await db.addLoanPayment(
      loanId: 'r-lent', amountMinor: 25000, note: 'first', paidAt: _t(6));
  await db.addLoanPayment(
      loanId: 'r-borrowed', amountMinor: 10000, paidAt: _t(7));

  await db.upsertProject(ProjectsCompanion.insert(
    id: const Value('p-site'),
    name: 'Website',
    totalAmountMinor: 300000,
    startDate: _t(1),
    createdAt: Value(_t(1)),
  ));
  await db.addProjectPayment(
    projectId: 'p-site',
    projectName: 'Website',
    amountMinor: 100000,
    note: 'Advance',
    paidAt: _t(8),
  );

  final gid = await db.createGroupLocal(
    name: 'Trip',
    currency: 'PKR',
    ownerUserId: 'u1',
    ownerDisplayName: 'Me',
    placeholderNames: ['A', 'B'],
  );
  final members = await db.groupMembersOnce(gid);
  final me = members.firstWhere((m) => m.userId == 'u1').id;
  final a = members.firstWhere((m) => m.displayName == 'A').id;
  final b = members.firstWhere((m) => m.displayName == 'B').id;
  await db.saveGroupExpense(
    expense: GroupExpensesCompanion.insert(
      id: 'ge-1',
      groupId: gid,
      paidByMemberId: a,
      amountMinor: 90000,
      description: const Value('Dinner'),
      occurredAt: _t(9),
      splitMode: 'equal',
      createdByMemberId: me,
      updatedByMemberId: me,
    ),
    shares: {me: 30000, a: 30000, b: 30000},
    myMemberId: me,
  );
  await db.setLastPulledAt(gid, _t(10));
}
