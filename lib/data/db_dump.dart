import 'package:drift/drift.dart';

import 'database.dart';

/// One table's rows, each keyed by **column name**, holding exactly what SQLite
/// stores: int, double, String, Uint8List or null. A bool is 0/1 and a DateTime
/// is a unix-seconds int, which is what makes a dump restorable without knowing
/// anything about the Dart types.
typedef TableRows = List<Map<String, Object?>>;

/// Thrown when a backup cannot be read or does not fit this database. Nothing
/// has been written to the live database when it is thrown.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Tables that are never carried in a backup. `sync_state` is the pull cursor
/// for group sync: restoring a stale cursor next to restored rows would make the
/// next pull skip changes, so it is dropped and the next pull is a full one.
/// Everything else in `allTables` is included automatically, including tables
/// added by later schema versions.
const kDumpExcludedTables = {'sync_state'};

/// A dump is generic over drift's `allTables`: adding a table to the schema
/// needs no change here.
extension DbDump on AppDatabase {
  /// Every non-excluded table, keyed by SQL table name.
  Future<Map<String, TableRows>> dumpTables() async {
    final out = <String, TableRows>{};
    for (final t in allTables) {
      final name = t.actualTableName;
      if (kDumpExcludedTables.contains(name)) continue;
      final rows = await customSelect('SELECT * FROM "$name"').get();
      out[name] = [for (final r in rows) Map<String, Object?>.of(r.data)];
    }
    return out;
  }

  /// Replaces the contents of every table with [dump], in one transaction.
  ///
  /// Tolerant by design:
  /// * a table in [dump] that this schema does not have is ignored;
  /// * a column in a row that this schema does not have is ignored;
  /// * a column this schema has but the row lacks is left to its default (or
  ///   NULL when nullable);
  /// * a table missing from [dump] ends up empty (the backup predates it).
  ///
  /// It refuses (throws [BackupFormatException]) only for a row that cannot be
  /// stored: a required column with no value and no default, or a clash on a
  /// primary key. Every row is validated before anything is deleted, and the
  /// delete and inserts share one transaction, so a refusal leaves the live
  /// data exactly as it was.
  ///
  /// [beforeWrite] runs after validation and before the first delete: the place
  /// for a safety copy that must only be taken for a file that will be used.
  Future<Map<String, int>> replaceAllFromDump(
    Map<String, TableRows> dump, {
    Future<void> Function()? beforeWrite,
  }) async {
    final plan = <_Insert>[];
    final counts = <String, int>{};
    for (final t in allTables) {
      final name = t.actualTableName;
      if (kDumpExcludedTables.contains(name)) continue;
      final rows = dump[name] ?? const [];
      counts[name] = rows.length;
      for (var i = 0; i < rows.length; i++) {
        plan.add(_prepare(t, i, rows[i]));
      }
    }

    await beforeWrite?.call();

    try {
      await transaction(() async {
        await customStatement('PRAGMA defer_foreign_keys = ON');
        for (final t in allTables) {
          await customStatement('DELETE FROM "${t.actualTableName}"');
        }
        for (final p in plan) {
          await customStatement(p.sql, p.args);
        }
      });
    } on BackupFormatException {
      rethrow;
    } catch (e) {
      throw BackupFormatException('The backup could not be stored: $e');
    }
    // Raw statements do not tell drift's stream queries anything changed.
    markTablesUpdated(allTables);
    return counts;
  }
}

class _Insert {
  const _Insert(this.sql, this.args);
  final String sql;
  final List<Object?> args;
}

_Insert _prepare(TableInfo t, int index, Map<String, Object?> row) {
  final name = t.actualTableName;
  final cols = <String>[];
  final args = <Object?>[];
  for (final c in t.$columns) {
    final has = row.containsKey(c.$name) && row[c.$name] != null;
    if (has) {
      cols.add(c.$name);
      args.add(_sqlValue(row[c.$name]));
      continue;
    }
    if (c.$nullable) {
      // Absent or explicitly null: omit, so a SQL default (if any) applies.
      if (!row.containsKey(c.$name)) continue;
      cols.add(c.$name);
      args.add(null);
      continue;
    }
    final client = c.clientDefault?.call();
    if (client != null) {
      cols.add(c.$name);
      args.add(_sqlValue(client));
    } else if (c.defaultValue == null) {
      throw BackupFormatException(
        'Row ${index + 1} of "$name" has no value for "${c.$name}", which is '
        'required.',
      );
    }
    // else: omitted, the column's SQL default applies.
  }
  if (cols.isEmpty) {
    throw BackupFormatException('Row ${index + 1} of "$name" is empty.');
  }
  final sql = 'INSERT INTO "$name" (${cols.map((c) => '"$c"').join(', ')}) '
      'VALUES (${List.filled(cols.length, '?').join(', ')})';
  return _Insert(sql, args);
}

Object? _sqlValue(Object? v) {
  if (v is bool) return v ? 1 : 0;
  if (v is DateTime) return v.millisecondsSinceEpoch ~/ 1000;
  return v;
}
