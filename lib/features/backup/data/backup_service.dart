import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../../data/database.dart';
import '../../../data/db_dump.dart';
import 'backup_format.dart';
import 'sqlite_source.dart';

/// What an import did, for the confirmation message and for the caller to apply
/// the settings that rode along.
class ImportReport {
  const ImportReport({
    required this.source,
    required this.rowCounts,
    required this.ignoredTables,
    this.settings,
    this.sourceSchemaVersion,
    this.sourceAppVersion,
    this.safetyCopy,
  });

  final ImportSource source;

  /// Rows written per table of this schema.
  final Map<String, int> rowCounts;

  /// Tables in the file this schema does not have.
  final List<String> ignoredTables;
  final Map<String, dynamic>? settings;
  final int? sourceSchemaVersion;
  final String? sourceAppVersion;

  /// Where the data that was replaced was copied first, or null if the live
  /// database was empty.
  final File? safetyCopy;

  int get totalRows => rowCounts.values.fold(0, (a, b) => a + b);
}

enum ImportSource { json, sqlite }

/// File name of the copy taken before every restore.
const kSafetyCopyName = 'xpense-pre-restore.sqlite';

/// Export and import against one database. No Riverpod and no platform
/// channels, so it is tested against an in-memory database.
class BackupService {
  const BackupService(this.db);
  final AppDatabase db;

  /// The portable JSON backup of everything in the database.
  Future<Uint8List> exportJson({
    required Map<String, dynamic> settings,
    required String appVersion,
    required DateTime now,
  }) async => encodeBackup(
    tables: await db.dumpTables(),
    settings: settings,
    appVersion: appVersion,
    schemaVersion: db.schemaVersion,
    exportedAt: now,
  );

  /// A consistent SQLite copy (the legacy format) of the live database.
  Future<Uint8List> exportSqlite(Directory scratch) async {
    final f = File(p.join(scratch.path, 'xpense-snapshot.sqlite'));
    if (f.existsSync()) f.deleteSync();
    try {
      await db.snapshotTo(f.path);
      return await f.readAsBytes();
    } finally {
      if (f.existsSync()) f.deleteSync();
    }
  }

  /// Replaces everything with the contents of [bytes]: a JSON backup, or a
  /// legacy SQLite file of any schema version.
  ///
  /// Order matters. The file is parsed and every row validated before the live
  /// data is touched, then a copy of the live database is written to
  /// [safetyDir], then one transaction swaps the contents. Any failure before
  /// the transaction leaves everything as it was, and a failure inside it rolls
  /// back. The only refusal on version grounds is a file whose
  /// `minReaderVersion` is above this reader's ([BackupTooNewException]).
  Future<ImportReport> importBytes(
    Uint8List bytes, {
    required Directory safetyDir,
    Map<String, dynamic>? settingsFallback,
  }) async {
    final Map<String, TableRows> tables;
    final ImportSource source;
    Map<String, dynamic>? settings;
    int? schema;
    String? appVersion;

    if (looksLikeSqlite(bytes)) {
      source = ImportSource.sqlite;
      final tmp = await Directory.systemTemp.createTemp('xpense-import-');
      try {
        final f = File(p.join(tmp.path, 'in.sqlite'));
        await f.writeAsBytes(bytes, flush: true);
        final dump = readSqliteDump(f.path, db.allTables);
        tables = dump.tables;
        schema = dump.userVersion;
      } finally {
        try {
          await tmp.delete(recursive: true);
        } catch (_) {}
      }
      settings = settingsFallback;
    } else {
      source = ImportSource.json;
      final d = decodeBackup(bytes);
      tables = d.tables;
      settings = d.settings ?? settingsFallback;
      schema = d.schemaVersion;
      appVersion = d.appVersion;
    }

    final known = {for (final t in db.allTables) t.actualTableName};
    final ignored = [
      for (final n in tables.keys)
        if (!known.contains(n)) n,
    ];

    // replaceAllFromDump validates every row first, then calls back so the
    // safety copy is only taken for a file that will actually be used. A
    // failure to write it aborts the restore.
    File? safety;
    final counts = await db.replaceAllFromDump(
      tables,
      beforeWrite: () async => safety = await _safetyCopy(safetyDir),
    );
    return ImportReport(
      source: source,
      rowCounts: counts,
      ignoredTables: ignored,
      settings: settings,
      sourceSchemaVersion: schema,
      sourceAppVersion: appVersion,
      safetyCopy: safety,
    );
  }

  /// Copies the live database to [dir]/[kSafetyCopyName], replacing any older
  /// safety copy. Null when there is nothing to protect.
  Future<File?> _safetyCopy(Directory dir) async {
    if (await db.isEmpty() && !await _hasAnyRows()) return null;
    await dir.create(recursive: true);
    final f = File(p.join(dir.path, kSafetyCopyName));
    if (f.existsSync()) f.deleteSync();
    await db.snapshotTo(f.path);
    return f;
  }

  Future<bool> _hasAnyRows() async {
    for (final t in db.allTables) {
      if (kDumpExcludedTables.contains(t.actualTableName)) continue;
      final r = await db
          .customSelect('SELECT 1 FROM "${t.actualTableName}" LIMIT 1')
          .get();
      if (r.isNotEmpty) return true;
    }
    return false;
  }
}
