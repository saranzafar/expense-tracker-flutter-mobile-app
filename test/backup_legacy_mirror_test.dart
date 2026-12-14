import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/features/backup/data/backup_service.dart';
import 'package:xpense_traker/features/backup/data/drive_client.dart';

import 'support/backup_seed.dart';

/// The legacy SQLite mirror (`xpense-backup.sqlite`) is read by v1.0.x and
/// v2.0.0, which know nothing newer. It is honest only while it is tagged with
/// the old schema and the current schema is a pure superset of it. See
/// docs/decisions.md.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('the mirror metadata is tagged kLegacySchemaTag, not the live schema',
      () {
    expect(kLegacySchemaTag, 7);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    expect(kLegacySchemaTag, lessThan(db.schemaVersion));
    final repo = File(
      'lib/features/backup/data/backup_repo.dart',
    ).readAsStringSync();
    expect(
      RegExp(r'legacyMeta:\s*BackupMetadata\(\s*schemaVersion:\s*kLegacySchemaTag')
          .hasMatch(repo),
      isTrue,
      reason: 'the mirror must be uploaded with schemaVersion: kLegacySchemaTag',
    );
  });

  test('a snapshot of today\'s schema keeps every v7 column readable',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await seedLedger(db);
    final scratch = Directory.systemTemp.createTempSync('xpense-mirror-');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final file = File('${scratch.path}/mirror.sqlite');
    await File(file.path).writeAsBytes(await BackupService(db).exportSqlite(scratch));

    final old = sql.sqlite3.open('test/fixtures/backup_v7.sqlite',
        mode: sql.OpenMode.readOnly);
    final now = sql.sqlite3.open(file.path, mode: sql.OpenMode.readOnly);
    addTearDown(() {
      old.dispose();
      now.dispose();
    });

    List<sql.Row> info(sql.Database d, String t) =>
        d.select('PRAGMA table_info("$t")');
    final tables = old
        .select(
          "SELECT name FROM sqlite_master WHERE type='table' "
          "AND name NOT LIKE 'sqlite_%'",
        )
        .map((r) => r['name'] as String);
    expect(tables, isNotEmpty);

    for (final t in tables) {
      final current = {for (final r in info(now, t)) r['name'] as String: r};
      expect(current, isNotEmpty, reason: 'table $t was dropped');
      for (final col in info(old, t)) {
        final name = col['name'] as String;
        expect(current.containsKey(name), isTrue, reason: '$t.$name was dropped');
        expect(
          (current[name]!['type'] as String).toUpperCase(),
          (col['type'] as String).toUpperCase(),
          reason: '$t.$name changed type',
        );
      }
      // An old reader selects exactly its own columns by name.
      final cols = info(old, t).map((r) => '"${r['name']}"').join(', ');
      expect(() => now.select('SELECT $cols FROM "$t"'), returnsNormally);
    }
  });
}
