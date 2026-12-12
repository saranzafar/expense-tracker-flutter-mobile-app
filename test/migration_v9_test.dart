import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/data/database.dart';

/// A v8 file: v7 tables plus the groups-era column on records. Only the tables
/// this test touches; `onUpgrade` for v9 just adds the bin.
const _v8 = [
  'CREATE TABLE "records" ("id" TEXT NOT NULL, "amount_minor" INTEGER NOT NULL, "type" TEXT NOT NULL, "description" TEXT NULL, "occurred_at" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, "counterparty" TEXT NULL, "expected_return_at" INTEGER NULL, "returned" INTEGER NOT NULL DEFAULT 0 CHECK ("returned" IN (0, 1)), "returned_at" INTEGER NULL, "category_id" TEXT NULL, "project_payment_id" TEXT NULL, "group_expense_id" TEXT NULL, PRIMARY KEY ("id"))',
  'CREATE TABLE "categories" ("id" TEXT NOT NULL, "name" TEXT NOT NULL, "created_at" INTEGER NOT NULL, PRIMARY KEY ("id"))',
  'CREATE TABLE "loan_payments" ("id" TEXT NOT NULL, "loan_id" TEXT NOT NULL, "amount_minor" INTEGER NOT NULL, "note" TEXT NULL, "paid_at" INTEGER NOT NULL, "created_at" INTEGER NOT NULL, PRIMARY KEY ("id"))',
];

void main() {
  test('v8 file migrates to v9 with data intact and an empty bin', () async {
    final executor = NativeDatabase.memory(setup: (raw) {
      for (final ddl in _v8) {
        raw.execute(ddl);
      }
      raw.execute(
          "INSERT INTO records (id, amount_minor, type, description, occurred_at, created_at, category_id) "
          "VALUES ('r1', 12345, 'expense', 'Lunch', 1700000000, 1700000001, 'c1'), "
          "('l1', 5000, 'loanGiven', NULL, 1700000100, 1700000101, NULL)");
      raw.execute(
          "INSERT INTO categories (id, name, created_at) VALUES ('c1', 'Food', 1700000000)");
      raw.execute(
          "INSERT INTO loan_payments (id, loan_id, amount_minor, paid_at, created_at) VALUES ('p1', 'l1', 2000, 1700000200, 1700000201)");
      raw.execute('PRAGMA user_version = 8');
    });
    final db = AppDatabase.forTesting(executor);
    addTearDown(db.close);

    final rows = await db.select(db.records).get();
    expect(rows.map((r) => r.id).toSet(), {'r1', 'l1'});
    expect(rows.firstWhere((r) => r.id == 'r1').amountMinor, 12345);
    expect((await db.select(db.categories).get()).single.name, 'Food');
    expect(await db.repaidTotal('l1'), 2000);
    expect(await db.select(db.trash).get(), isEmpty);

    // The new table is usable straight away.
    await db.deleteRecord('r1');
    expect((await db.select(db.trash).get()).single.kind, 'record');
    expect(db.schemaVersion, 9);
  });
}
