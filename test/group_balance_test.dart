import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/data/database.dart';

/// Every row of the cash table from the local-cache-and-sync plan (see docs/decisions.md).
/// Amounts are minor units: 1000 means "₹1000".
void main() {
  late AppDatabase db;
  late String gid;
  late String me;
  late List<String> others; // 4 placeholders

  const base = 50000;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db
        .into(db.records)
        .insert(
          RecordsCompanion.insert(
            amountMinor: base,
            type: RecordType.income,
            occurredAt: DateTime(2026, 1, 1),
          ),
        );
    gid = await db.createGroupLocal(
      name: 'Flat',
      currency: 'INR',
      ownerUserId: 'u1',
      ownerDisplayName: 'Me',
      placeholderNames: ['A', 'B', 'C', 'D'],
    );
    final ms = await db.select(db.groupMembers).get();
    me = ms.firstWhere((m) => m.userId == 'u1').id;
    others = [
      for (final m in ms)
        if (m.id != me) m.id,
    ];
  });
  tearDown(() => db.close());

  Future<DashboardStats> stats({String? currency = 'INR'}) async {
    // Let the combined streams settle on the latest tables.
    return db.watchStats(currencyCode: currency).first;
  }

  Future<void> expense(String id, {required String paidBy}) =>
      db.saveGroupExpense(
        expense: GroupExpensesCompanion.insert(
          id: id,
          groupId: gid,
          paidByMemberId: paidBy,
          amountMinor: 1000,
          occurredAt: DateTime(2026, 5, 1),
          splitMode: 'equal',
          createdByMemberId: me,
          updatedByMemberId: me,
        ),
        shares: {me: 200, for (final o in others) o: 200},
        myMemberId: me,
      );

  test(
    'I pay 1000, 5 ways: balance falls by 1000, others owe me 800',
    () async {
      await expense('e1', paidBy: me);
      final s = await stats();
      expect(s.expenseMinor, 200); // ledger holds only my share
      expect(s.groupOwedToYou, 800);
      expect(s.groupYouOwe, 0);
      expect(s.availableBalance, base - 1000);
    },
  );

  test(
    'a friend pays 1000, 5 ways incl. me: balance unchanged, I owe 200',
    () async {
      await expense('e1', paidBy: others.first);
      final s = await stats();
      expect(s.expenseMinor, 200);
      expect(s.groupOwedToYou, 0);
      expect(s.groupYouOwe, 200);
      // −200 expense, +200 (debt is not cash that left): net 0 change.
      expect(s.availableBalance, base);
    },
  );

  test('I settle 200 to that friend: balance falls by a further 200', () async {
    await expense('e1', paidBy: others.first);
    final before = (await stats()).availableBalance;
    await db.recordSettlement(
      groupId: gid,
      fromMemberId: me,
      toMemberId: others.first,
      amountMinor: 200,
    );
    final s = await stats();
    expect(s.groupYouOwe, 0);
    expect(s.groupOwedToYou, 0);
    expect(s.availableBalance, before - 200);
    expect(s.availableBalance, base - 200);
  });

  test('a friend settles 800 to me: balance rises by 800', () async {
    await expense('e1', paidBy: me);
    final before = (await stats()).availableBalance; // base - 1000
    // The four others each owe 200; one friend settles the whole 800.
    await db.recordSettlement(
      groupId: gid,
      fromMemberId: others.first,
      toMemberId: me,
      amountMinor: 800,
    );
    final s = await stats();
    expect(s.availableBalance, before + 800);
    expect(s.groupOwedToYou, 0);
    expect(s.groupYouOwe, 0);
  });

  test(
    'everyone settles their 200: net position is 0, balance = base - 200',
    () async {
      await expense('e1', paidBy: me);
      for (final o in others) {
        await db.recordSettlement(
          groupId: gid,
          fromMemberId: o,
          toMemberId: me,
          amountMinor: 200,
        );
      }
      final s = await stats();
      expect(s.groupOwedToYou, 0);
      expect(s.availableBalance, base - 200);
    },
  );

  test('deleting the expense or settlement restores the balance', () async {
    await expense('e1', paidBy: me);
    final sid = await db.recordSettlement(
      groupId: gid,
      fromMemberId: others.first,
      toMemberId: me,
      amountMinor: 200,
    );
    await db.deleteSettlement(sid);
    expect((await stats()).availableBalance, base - 1000);
    await db.deleteGroupExpense('e1');
    final s = await stats();
    expect(s.availableBalance, base);
    expect(s.expenseMinor, 0);
  });

  test('a group in another currency is left out of the balance', () async {
    await expense('e1', paidBy: me);
    final s = await stats(currency: 'USD');
    expect(s.groupOwedToYou, 0);
    expect(s.groupYouOwe, 0);
    expect(s.availableBalance, base - 200); // ledger share only
  });

  test('loans keep working alongside groups', () async {
    await db
        .into(db.records)
        .insert(
          RecordsCompanion.insert(
            amountMinor: 5000,
            type: RecordType.loanGiven,
            occurredAt: DateTime(2026, 2, 1),
          ),
        );
    await expense('e1', paidBy: me);
    final s = await stats();
    expect(s.outstandingLoanMinor, 5000);
    expect(s.availableBalance, base - 5000 - 1000);
  });

  test('watchStats re-emits when a settlement lands', () async {
    await expense('e1', paidBy: me);
    final emissions = <int>[];
    final sub = db
        .watchStats(currencyCode: 'INR')
        .listen((s) => emissions.add(s.availableBalance));
    await pumpEventQueue();
    await db.recordSettlement(
      groupId: gid,
      fromMemberId: others.first,
      toMemberId: me,
      amountMinor: 200,
    );
    await pumpEventQueue();
    await sub.cancel();
    expect(emissions.first, base - 1000);
    expect(emissions.last, base - 800);
  });
}
