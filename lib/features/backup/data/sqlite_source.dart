import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show TableInfo;
import 'package:sqlite3/sqlite3.dart' as sql;

import 'backup_format.dart';

/// "SQLite format 3" followed by a NUL: the first 16 bytes of every SQLite file.
bool looksLikeSqlite(Uint8List bytes) {
  const magic = 'SQLite format 3';
  if (bytes.length < 16) return false;
  for (var i = 0; i < magic.length; i++) {
    if (bytes[i] != magic.codeUnitAt(i)) return false;
  }
  return bytes[15] == 0;
}

/// What was read out of an old-style backup file.
class SqliteDump {
  const SqliteDump({required this.tables, required this.userVersion});
  final Map<String, TableRows> tables;

  /// The drift schema version the file was written at (v7 for v1.0.x, v8 for
  /// v2.0.0, and so on). Informational: the import never branches on it.
  final int userVersion;
}

/// Reads the legacy `.sqlite` backups (a v1.0.x/v2.0.0 Drive file, or a
/// snapshot of this app) into the same shape the JSON format decodes to.
///
/// Read-only, and by **column intersection**: for each table this schema has,
/// only the columns present in both the file and this schema are read. A file
/// from an older schema simply lacks the newer columns and tables (they take
/// their defaults); a file from a newer schema carries extra columns and tables
/// that are ignored. The file's own version number is never compared.
///
/// Throws [BackupFormatException] if the file is not a healthy database.
SqliteDump readSqliteDump(String path, Iterable<TableInfo> schema) {
  sql.Database? db;
  try {
    db = sql.sqlite3.open(path, mode: sql.OpenMode.readOnly);
    final check = db.select('PRAGMA quick_check(1)');
    if (check.isEmpty || check.first.values.first != 'ok') {
      throw const BackupFormatException(
        'The backup database is damaged, so it was not used.',
      );
    }
    final present = {
      for (final r in db.select(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
      ))
        r['name'] as String,
    };
    final out = <String, TableRows>{};
    for (final t in schema) {
      final name = t.actualTableName;
      if (!present.contains(name)) continue;
      final fileCols = {
        for (final r in db.select('PRAGMA table_info("$name")'))
          r['name'] as String,
      };
      final cols = [
        for (final c in t.$columns)
          if (fileCols.contains(c.$name)) c.$name,
      ];
      if (cols.isEmpty) continue;
      final rows = db.select(
        'SELECT ${cols.map((c) => '"$c"').join(', ')} FROM "$name"',
      );
      out[name] = [for (final r in rows) Map<String, Object?>.of(r)];
    }
    final uv = db.select('PRAGMA user_version').first.values.first as int;
    return SqliteDump(tables: out, userVersion: uv);
  } on BackupFormatException {
    rethrow;
  } on sql.SqliteException catch (e) {
    throw BackupFormatException(
      'The backup database could not be read: ${e.message}',
    );
  } on FileSystemException {
    throw const BackupFormatException('The backup file could not be opened.');
  } finally {
    db?.dispose();
  }
}
