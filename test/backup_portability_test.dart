import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/db_dump.dart';
import 'package:xpense_traker/features/backup/data/backup_format.dart';
import 'package:xpense_traker/features/backup/data/backup_service.dart';
import 'package:xpense_traker/features/backup/data/sqlite_source.dart';

import 'support/backup_seed.dart';

const _settings = {
  'currencyCode': 'PKR',
  'themeMode': 'dark',
  'displayName': 'Ada',
  'balanceHidden': true,
};

Uint8List _json(Map<String, Object?> doc) =>
    Uint8List.fromList(utf8.encode(jsonEncode(doc)));

Map<String, Object?> _doc({
  Map<String, Object?>? tables,
  int minReader = 1,
  int schema = 8,
}) => {
  'format': 'xpense-backup',
  'formatVersion': 1,
  'minReaderVersion': minReader,
  'appVersion': '9.9.9',
  'schemaVersion': schema,
  'exportedAt': '2030-01-01T00:00:00Z',
  'tables': tables ?? {},
};

void main() {
  // Several in-memory databases per test is the point here.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late Directory dir;
  late BackupService svc;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    svc = BackupService(db);
    dir = Directory.systemTemp.createTempSync('xpense-backup-test-');
  });
  tearDown(() async {
    await db.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<Uint8List> export() => svc.exportJson(
    settings: _settings,
    appVersion: '2.1.0',
    now: DateTime.utc(2026, 12, 12),
  );

  Future<AppDatabase> fresh() async =>
      AppDatabase.forTesting(NativeDatabase.memory());

  Future<int> count(AppDatabase d, String table) async =>
      (await d.customSelect('SELECT COUNT(*) AS c FROM "$table"').getSingle())
          .read<int>('c');

  /// Project payments and group shares must still have their mirrored record.
  Future<void> expectInvariants(AppDatabase d) async {
    final payments = await d.select(d.projectPayments).get();
    for (final p in payments) {
      final mirror = await (d.select(d.records)
            ..where((r) => r.projectPaymentId.equals(p.id)))
          .get();
      expect(mirror, hasLength(1), reason: 'income mirror of ${p.id}');
      expect(mirror.single.type, RecordType.income);
      expect(mirror.single.amountMinor, p.amountMinor);
    }
    final mirrors = await (d.select(d.records)
          ..where((r) => r.groupExpenseId.isNotNull()))
        .get();
    final expenses = await d.select(d.groupExpenses).get();
    expect(mirrors.map((m) => m.groupExpenseId).toSet(),
        expenses.map((e) => e.id).toSet());
  }

  group('round trip', () {
    test('export, wipe, import gives an identical dataset', () async {
      await seedLedger(db);
      final bytes = await export();
      final before = await db.dumpTables();
      final statsBefore = await db.watchStats(currencyCode: 'PKR').first;

      await db.replaceAllFromDump({}); // wipe
      expect(await count(db, 'records'), 0);

      final report = await svc.importBytes(bytes, safetyDir: dir);
      expect(report.source, ImportSource.json);
      expect(report.settings, _settings);
      expect(await db.dumpTables(), equals(before));
      final statsAfter = await db.watchStats(currencyCode: 'PKR').first;
      expect(statsAfter.availableBalance, statsBefore.availableBalance);
      expect(statsAfter.incomeMinor, statsBefore.incomeMinor);
      expect(statsAfter.expenseMinor, statsBefore.expenseMinor);
      await expectInvariants(db);
    });

    test('import into a different empty database matches the source',
        () async {
      await seedLedger(db);
      final bytes = await export();
      final other = await fresh();
      addTearDown(other.close);
      await BackupService(other).importBytes(bytes, safetyDir: dir);
      expect(await other.dumpTables(), equals(await db.dumpTables()));
      await expectInvariants(other);
    });

    test('the sync cursor is not carried, so the next pull is a full one',
        () async {
      await seedLedger(db);
      expect(await count(db, 'sync_state'), 1);
      final bytes = await export();
      final other = await fresh();
      addTearDown(other.close);
      await BackupService(other).importBytes(bytes, safetyDir: dir);
      expect(await count(other, 'sync_state'), 0);
      expect(await count(other, 'groups'), 1);
    });

    test('the file is versioned and keyed by column name', () async {
      await seedLedger(db);
      final doc = jsonDecode(utf8.decode(await export())) as Map;
      expect(doc['format'], 'xpense-backup');
      expect(doc['formatVersion'], 1);
      expect(doc['minReaderVersion'], 1);
      expect(doc['appVersion'], '2.1.0');
      expect(doc['exportedAt'], '2026-12-12T00:00:00.000Z');
      final rec = (doc['tables'] as Map)['records'] as List;
      expect(rec.first, containsPair('amount_minor', 12345));
      expect(rec.first, isA<Map>());
    });

    test('every table of the schema is in the dump automatically', () async {
      final dump = await db.dumpTables();
      final expected = {
        for (final t in db.allTables) t.actualTableName,
      }..removeAll(kDumpExcludedTables);
      expect(dump.keys.toSet(), expected);
    });

    test('v1 golden file (committed) still imports and keeps the invariants',
        () async {
      final bytes = File('test/fixtures/backup_v1.json').readAsBytesSync();
      final report = await svc.importBytes(bytes, safetyDir: dir);
      expect(report.source, ImportSource.json);
      expect(report.settings!['displayName'], 'Ada');
      expect(await count(db, 'records'), 6);
      expect(await count(db, 'loan_payments'), 2);
      expect(await count(db, 'group_expenses'), 1);
      await expectInvariants(db);
    });

    test('blobs and unicode survive the JSON round trip', () {
      final bytes = encodeBackup(
        tables: {
          'x': [
            {'a': Uint8List.fromList([0, 1, 255]), 'b': 'Zürich — 日本'},
          ],
        },
        settings: const {},
        appVersion: '1',
        schemaVersion: 1,
        exportedAt: DateTime.utc(2026),
      );
      final row = decodeBackup(bytes).tables['x']!.single;
      expect(row['a'], Uint8List.fromList([0, 1, 255]));
      expect(row['b'], 'Zürich — 日本');
    });
  });

  group('tolerance', () {
    test('an extra table, an extra column and a missing nullable column import',
        () async {
      final report = await svc.importBytes(
        _json(_doc(tables: {
          'records': [
            {
              // no description, no category, no loan fields: all nullable.
              'id': 'r1',
              'amount_minor': 777,
              'type': 'expense',
              'occurred_at': 1777723200,
              'created_at': 1777723200,
              // not a column of this schema:
              'from_the_future': 'ignored',
              'tags': ['a', 'b'],
            },
          ],
          // not a table of this schema:
          'zzz_future': [
            {'id': 1},
          ],
          'trash_v99': 'not even rows',
        })),
        safetyDir: dir,
      );
      expect(report.ignoredTables, contains('zzz_future'));
      final r = await db.select(db.records).getSingle();
      expect(r.id, 'r1');
      expect(r.amountMinor, 777);
      expect(r.description, isNull);
      expect(r.returned, isFalse); // SQL default for a column the file lacked
    });

    test('a newer schemaVersion is not a reason to refuse', () async {
      final report = await svc.importBytes(
        _json(_doc(schema: 99, tables: {'categories': []})),
        safetyDir: dir,
      );
      expect(report.sourceSchemaVersion, 99);
    });

    test('tables absent from the file end up empty (older backup)', () async {
      await seedLedger(db);
      await svc.importBytes(
        _json(_doc(tables: {
          'categories': [
            {'id': 'c1', 'name': 'Only', 'created_at': 1777723200},
          ],
        })),
        safetyDir: dir,
      );
      expect(await count(db, 'categories'), 1);
      expect(await count(db, 'records'), 0);
      expect(await count(db, 'groups'), 0);
    });

    test('integral doubles and booleans are accepted', () async {
      await svc.importBytes(
        _json(_doc(tables: {
          'records': [
            {
              'id': 'r1',
              'amount_minor': 500.0,
              'type': 'income',
              'occurred_at': 1777723200.0,
              'created_at': 1777723200,
              'returned': true,
            },
          ],
        })),
        safetyDir: dir,
      );
      final r = await db.select(db.records).getSingle();
      expect(r.amountMinor, 500);
      expect(r.returned, isTrue);
    });

    test('minReaderVersion above the reader is the only version refusal',
        () async {
      await seedLedger(db);
      final before = await db.dumpTables();
      await expectLater(
        svc.importBytes(_json(_doc(minReader: 2)), safetyDir: dir),
        throwsA(
          isA<BackupTooNewException>()
              .having((e) => e.required, 'required', 2)
              .having((e) => e.message, 'message', contains('Export')),
        ),
      );
      expect(await db.dumpTables(), equals(before));
    });

    test('a required column with no value and no default is refused whole',
        () async {
      await seedLedger(db);
      final before = await db.dumpTables();
      await expectLater(
        svc.importBytes(
          _json(_doc(tables: {
            'records': [
              {'id': 'bad', 'type': 'expense', 'occurred_at': 1},
            ],
          })),
          safetyDir: dir,
        ),
        throwsA(isA<BackupFormatException>()),
      );
      expect(await db.dumpTables(), equals(before));
    });
  });

  group('corrupt input leaves the data untouched', () {
    Future<void> expectRejected(Uint8List bytes) async {
      await seedLedger(db);
      final before = await db.dumpTables();
      await expectLater(
        svc.importBytes(bytes, safetyDir: dir),
        throwsA(isA<BackupFormatException>()),
      );
      expect(await db.dumpTables(), equals(before));
    }

    test('truncated JSON', () async {
      final bytes = await export();
      await expectRejected(bytes.sublist(0, bytes.length ~/ 2));
    });
    test('random bytes', () async {
      await expectRejected(
          Uint8List.fromList(List.generate(300, (i) => (i * 37) % 256)));
    });
    test('empty file', () => expectRejected(Uint8List(0)));
    test('JSON that is not a backup', () => expectRejected(_json({'hello': 'world'})));
    test('a JSON array', () =>
        expectRejected(Uint8List.fromList(utf8.encode('[1,2,3]'))));
    test('a backup with no tables', () => expectRejected(_json({
          'format': 'xpense-backup',
          'formatVersion': 1,
        })));
    test('duplicate primary keys roll the whole import back', () async {
      final row = {
        'id': 'dup',
        'amount_minor': 1,
        'type': 'expense',
        'occurred_at': 1,
        'created_at': 1,
      };
      await expectRejected(_json(_doc(tables: {
        'records': [row, row],
      })));
    });
    test('a SQLite header followed by garbage', () async {
      final bad = Uint8List(4096)
        ..setRange(0, 16, [...'SQLite format 3'.codeUnits, 0]);
      await expectRejected(bad);
    });
    test('a truncated real SQLite backup', () async {
      final real = File('test/fixtures/backup_v8.sqlite').readAsBytesSync();
      await expectRejected(real.sublist(0, real.length ~/ 3));
    });
    test('no safety copy is written for a file that is rejected up front',
        () async {
      await seedLedger(db);
      await expectLater(
        svc.importBytes(Uint8List(0), safetyDir: dir),
        throwsA(isA<BackupFormatException>()),
      );
      expect(File('${dir.path}/$kSafetyCopyName').existsSync(), isFalse);
    });
  });

  group('safety copy', () {
    test('the live data is copied before it is replaced', () async {
      await seedLedger(db);
      final before = await db.dumpTables();
      final report = await svc.importBytes(
        _json(_doc(tables: {'categories': []})),
        safetyDir: dir,
      );
      final copy = report.safetyCopy!;
      expect(copy.path, endsWith(kSafetyCopyName));
      expect(await count(db, 'records'), 0);

      // The copy is a complete, readable backup of what was replaced.
      final back = readSqliteDump(copy.path, db.allTables);
      expect(back.tables['records'], hasLength(6));
      final restored = await fresh();
      addTearDown(restored.close);
      await BackupService(restored)
          .importBytes(copy.readAsBytesSync(), safetyDir: dir);
      final after = await restored.dumpTables();
      for (final t in before.keys) {
        expect(after[t], equals(before[t]), reason: t);
      }
    });

    test('restoring over an emptied database keeps the earlier safety copy',
        () async {
      await seedLedger(db);
      await svc.importBytes(_json(_doc(tables: {})), safetyDir: dir);
      // Now empty: nothing to protect, so the earlier copy is left alone.
      final r2 = await svc.importBytes(_json(_doc(tables: {})), safetyDir: dir);
      expect(r2.safetyCopy, isNull);
      expect(File('${dir.path}/$kSafetyCopyName').existsSync(), isTrue);
    });

    test('an empty database needs no safety copy', () async {
      final r = await svc.importBytes(_json(_doc(tables: {})), safetyDir: dir);
      expect(r.safetyCopy, isNull);
    });
  });

  group('SQLite files from any version', () {
    test('a v8 file (v2.0.0 Drive backup) imports', () async {
      final bytes = File('test/fixtures/backup_v8.sqlite').readAsBytesSync();
      final report = await svc.importBytes(
        bytes,
        safetyDir: dir,
        settingsFallback: {'displayName': 'FromDriveMeta'},
      );
      expect(report.source, ImportSource.sqlite);
      expect(report.sourceSchemaVersion, 8);
      expect(report.settings, {'displayName': 'FromDriveMeta'});
      expect(await count(db, 'records'), 6);
      expect(await count(db, 'group_expenses'), 1);
      expect(await count(db, 'sync_state'), 0);
      await expectInvariants(db);
    });

    test('a v7 file (v1.0.x) imports; the newer tables stay empty', () async {
      final bytes = File('test/fixtures/backup_v7.sqlite').readAsBytesSync();
      final report = await svc.importBytes(bytes, safetyDir: dir);
      expect(report.sourceSchemaVersion, 7);
      expect(await count(db, 'records'), 3);
      expect(await count(db, 'groups'), 0);
      final lunch = await (db.select(db.records)
            ..where((r) => r.id.equals('r-lunch')))
          .getSingle();
      expect(lunch.amountMinor, 12345);
      expect(lunch.groupExpenseId, isNull);
      expect(lunch.returned, isFalse);
      await expectInvariants(db);
    });

    test('a file from a NEWER schema (extra column, extra table) imports',
        () async {
      final path = '${dir.path}/newer.sqlite';
      final raw = sql.sqlite3.open(path);
      raw.execute(
          'CREATE TABLE categories (id TEXT NOT NULL PRIMARY KEY, name TEXT NOT NULL, created_at INTEGER NOT NULL, emoji TEXT)');
      raw.execute("INSERT INTO categories VALUES ('c1', 'Food', 1777723200, '🍕')");
      raw.execute(
          'CREATE TABLE future_feature (id TEXT PRIMARY KEY, payload TEXT, deleted_at INTEGER)');
      raw.execute("INSERT INTO future_feature VALUES ('t1', '{}', 1)");
      raw.execute('PRAGMA user_version = 99');
      raw.dispose();
      final report = await svc.importBytes(
        File(path).readAsBytesSync(),
        safetyDir: dir,
      );
      expect(report.sourceSchemaVersion, 99);
      expect((await db.select(db.categories).getSingle()).name, 'Food');
    });

    test('looksLikeSqlite recognises the header only', () {
      expect(looksLikeSqlite(File('test/fixtures/backup_v7.sqlite').readAsBytesSync()), isTrue);
      expect(looksLikeSqlite(Uint8List.fromList(utf8.encode('{"a":1}'))), isFalse);
      expect(looksLikeSqlite(Uint8List(3)), isFalse);
    });
  });

  group('legacy export', () {
    test('exportSqlite is a complete SQLite file older apps can open',
        () async {
      await seedLedger(db);
      final bytes = await svc.exportSqlite(dir);
      expect(looksLikeSqlite(bytes), isTrue);
      final other = await fresh();
      addTearDown(other.close);
      await BackupService(other).importBytes(bytes, safetyDir: dir);
      expect(await count(other, 'records'), 6);
    });
  });
}
