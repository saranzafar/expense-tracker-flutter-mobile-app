import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/data/database.dart';

void main() {
  late AppDatabase db;
  late String gid;
  late String me;
  late String a;
  late String b;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    gid = await db.createGroupLocal(
      name: 'Trip',
      currency: 'INR',
      ownerUserId: 'u1',
      ownerDisplayName: 'Me',
      placeholderNames: ['A', 'B'],
    );
    final members = await db.select(db.groupMembers).get();
    me = members.firstWhere((m) => m.userId == 'u1').id;
    a = members.firstWhere((m) => m.displayName == 'A').id;
    b = members.firstWhere((m) => m.displayName == 'B').id;
  });
  tearDown(() => db.close());

  GroupExpensesCompanion expense(
    String id,
    int amount, {
    String? category,
    DateTime? at,
    String? desc = 'Dinner',
  }) => GroupExpensesCompanion.insert(
    id: id,
    groupId: gid,
    paidByMemberId: a,
    amountMinor: amount,
    description: Value(desc),
    categoryName: Value(category),
    occurredAt: at ?? DateTime(2026, 5, 1),
    splitMode: 'equal',
    createdByMemberId: me,
    updatedByMemberId: me,
  );

  Future<List<RecordRow>> mirrors() =>
      (db.select(db.records)..where((r) => r.groupExpenseId.isNotNull())).get();

  Future<void> save(
    String id,
    int amount,
    Map<String, int> shares, {
    String? category,
    String? localCategoryId,
    DateTime? at,
  }) => db.saveGroupExpense(
    expense: expense(id, amount, category: category, at: at),
    shares: shares,
    myMemberId: me,
    localCategoryId: localCategoryId,
  );

  test(
    'a share for me creates exactly one mirror with the expense fields',
    () async {
      await save('e1', 900, {me: 300, a: 300, b: 300});
      final m = await mirrors();
      expect(m, hasLength(1));
      expect(m.single.type, RecordType.expense);
      expect(m.single.amountMinor, 300);
      expect(m.single.groupExpenseId, 'e1');
      expect(m.single.description, 'Dinner');
      expect(m.single.occurredAt, DateTime(2026, 5, 1));
    },
  );

  test(
    'editing the amount updates the same mirror, never a second one',
    () async {
      await save('e1', 900, {me: 300, a: 300, b: 300});
      final first = (await mirrors()).single.id;
      await save('e1', 1200, {
        me: 400,
        a: 400,
        b: 400,
      }, at: DateTime(2026, 5, 3));
      final m = await mirrors();
      expect(m, hasLength(1));
      expect(m.single.id, first);
      expect(m.single.amountMinor, 400);
      expect(m.single.occurredAt, DateTime(2026, 5, 3));
    },
  );

  test(
    'a share of 0 removes the mirror; a positive share brings it back',
    () async {
      await save('e1', 900, {me: 300, a: 300, b: 300});
      await save('e1', 900, {me: 0, a: 450, b: 450});
      expect(await mirrors(), isEmpty);
      await save('e1', 900, {me: 100, a: 400, b: 400});
      expect((await mirrors()).single.amountMinor, 100);
    },
  );

  test('paid by someone else with me not in the split: no mirror', () async {
    await save('e1', 600, {a: 300, b: 300});
    expect(await mirrors(), isEmpty);
  });

  test(
    'deleting the expense removes the mirror and tombstones the row',
    () async {
      await save('e1', 900, {me: 300, a: 300, b: 300});
      await db.deleteGroupExpense('e1');
      expect(await mirrors(), isEmpty);
      final row = await (db.select(db.groupExpenses)).getSingle();
      expect(row.deletedAt, isNotNull);
    },
  );

  test(
    'applyGroupExpenseDeleted removes the mirror (sync tombstone path)',
    () async {
      await save('e1', 900, {me: 300, a: 300, b: 300});
      await db.applyGroupExpenseDeleted('e1');
      expect(await mirrors(), isEmpty);
    },
  );

  test('deleteRecord on a mirror is refused and changes nothing', () async {
    await save('e1', 900, {me: 300, a: 300, b: 300});
    final m = (await mirrors()).single;
    await expectLater(
      db.deleteRecord(m.id),
      throwsA(isA<GroupMirrorLockedException>()),
    );
    expect(await mirrors(), hasLength(1));
  });

  test(
    'upsertRecord refuses amount/date edits but allows the category',
    () async {
      await save('e1', 900, {me: 300, a: 300, b: 300});
      final m = (await mirrors()).single;
      await expectLater(
        db.upsertRecord(
          RecordsCompanion(id: Value(m.id), amountMinor: const Value(1)),
        ),
        throwsA(isA<GroupMirrorLockedException>()),
      );
      await expectLater(
        db.upsertRecord(
          RecordsCompanion(id: Value(m.id), occurredAt: Value(DateTime(2020))),
        ),
        throwsA(isA<GroupMirrorLockedException>()),
      );

      final cat = await db.addCategory('Travel');
      // A full-form submit that only changes the category goes through.
      await db.upsertRecord(
        RecordsCompanion(
          id: Value(m.id),
          amountMinor: Value(m.amountMinor),
          type: Value(m.type),
          description: Value(m.description),
          occurredAt: Value(m.occurredAt),
          categoryId: Value(cat.id),
        ),
      );
      final after = (await mirrors()).single;
      expect(after.categoryId, cat.id);
      expect(after.amountMinor, 300);
      expect(after.groupExpenseId, 'e1');
    },
  );

  test(
    'category resolves by name case-insensitively; local choice survives',
    () async {
      final food = await db.addCategory('Food');
      await save('e1', 900, {me: 300, a: 300, b: 300}, category: 'fOOd');
      expect((await mirrors()).single.categoryId, food.id);

      final other = await db.addCategory('Other');
      await db.upsertRecord(
        RecordsCompanion(
          id: Value((await mirrors()).single.id),
          categoryId: Value(other.id),
        ),
      );
      // Re-applying the expense (edit / pull) keeps the user's local category.
      await save('e1', 900, {me: 300, a: 300, b: 300}, category: 'Food');
      expect((await mirrors()).single.categoryId, other.id);
    },
  );

  test('unknown category name leaves the mirror uncategorised', () async {
    await save('e1', 900, {me: 300, a: 300, b: 300}, category: 'Nope');
    expect((await mirrors()).single.categoryId, isNull);
  });

  test('leaving the group keeps the mirrors (they are my history)', () async {
    await save('e1', 900, {me: 300, a: 300, b: 300});
    await db.leaveGroup(gid);
    expect(await mirrors(), hasLength(1));
  });

  test('every write enqueued exactly one op in order', () async {
    await save('e1', 900, {me: 300, a: 300, b: 300});
    await db.deleteGroupExpense('e1');
    final ops = await db.sendableOps();
    expect(ops.map((o) => o.kind), [
      'createGroup',
      'upsertExpense',
      'deleteExpense',
    ]);
  });

  test('shares that do not sum to the amount are rejected locally', () {
    expect(() => save('e1', 900, {me: 100, a: 100}), throwsArgumentError);
  });
}
