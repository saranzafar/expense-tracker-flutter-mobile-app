import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/data/database.dart';

/// The v7 schema exactly as drift generated it before groups existed.
const _v7 = [
  'CREATE TABLE "records" ("id" TEXT NOT NULL, "amount_minor" INTEGER NOT NULL, "type" TEXT NOT NULL, "description" TEXT NULL, "occurred_at" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, "counterparty" TEXT NULL, "expected_return_at" INTEGER NULL, "returned" INTEGER NOT NULL DEFAULT 0 CHECK ("returned" IN (0, 1)), "returned_at" INTEGER NULL, "category_id" TEXT NULL, "project_payment_id" TEXT NULL, PRIMARY KEY ("id"))',
  'CREATE TABLE "categories" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, "created_at" INTEGER NOT NULL, PRIMARY KEY ("id"))',
  'CREATE TABLE "projects" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, "description" TEXT NULL, "category_id" TEXT NULL, "total_amount_minor" INTEGER NOT NULL, "start_date" INTEGER NOT NULL, "end_date" INTEGER NULL, "completed_at" INTEGER NULL, "created_at" INTEGER NOT NULL, PRIMARY KEY ("id"))',
  'CREATE TABLE "project_payments" ("id" TEXT NOT NULL, "project_id" TEXT NOT NULL, "amount_minor" INTEGER NOT NULL, "note" TEXT NULL, "paid_at" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, PRIMARY KEY ("id"))',
  'CREATE TABLE "loan_payments" ("id" TEXT NOT NULL, "loan_id" TEXT NOT NULL, "amount_minor" INTEGER NOT NULL, "note" TEXT NULL, "paid_at" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, PRIMARY KEY ("id"))',
];

void main() {
  test('v7 file migrates to v8 with every record untouched', () async {
    final executor = NativeDatabase.memory(setup: (raw) {
      for (final ddl in _v7) {
        raw.execute(ddl);
      }
      raw.execute(
          "INSERT INTO records (id, amount_minor, type, description, occurred_at, created_at, category_id, project_payment_id) "
          "VALUES ('r1', 12345, 'expense', 'Lunch', 1700000000, 1700000001, 'c1', NULL), "
          "('r2', 999, 'income', 'Project: X', 1700000100, 1700000101, NULL, 'pp1')");
      raw.execute(
          "INSERT INTO categories (id, name, created_at) VALUES ('c1', 'Food', 1700000000)");
      raw.execute('PRAGMA user_version = 7');
    });
    final db = AppDatabase.forTesting(executor);
    addTearDown(db.close);

    final rows = await (db.select(db.records)
          ..orderBy([(r) => OrderingTerm.asc(r.id)]))
        .get();
    expect(rows.map((r) => r.id), ['r1', 'r2']);
    expect(rows[0].amountMinor, 12345);
    expect(rows[0].type, RecordType.expense);
    expect(rows[0].description, 'Lunch');
    expect(rows[0].categoryId, 'c1');
    expect(rows[0].groupExpenseId, isNull);
    expect(rows[1].projectPaymentId, 'pp1');
    expect(rows[1].groupExpenseId, isNull);
    expect((await db.select(db.categories).get()).single.name, 'Food');

    final tables = (await db
            .customSelect("SELECT name FROM sqlite_master WHERE type='table'")
            .get())
        .map((r) => r.read<String>('name'))
        .toSet();
    expect(
        tables,
        containsAll([
          'groups',
          'group_members',
          'group_expenses',
          'expense_shares',
          'settlements',
          'pending_ops',
          'sync_state',
        ]));
    // New tables are usable and empty.
    expect(await db.select(db.groups).get(), isEmpty);
    expect(await db.sendableOps(), isEmpty);
    final cols = (await db.customSelect('PRAGMA table_info(pending_ops)').get())
        .map((r) => r.read<String>('name'))
        .toSet();
    expect(cols, contains('user_id'));
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    // Chains on through v9 (the recycle bin), which adds a table and nothing else.
    expect(v.read<int>('user_version'), 9);
  });
}
