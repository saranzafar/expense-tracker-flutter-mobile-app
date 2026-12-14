import 'dart:convert';
import 'dart:typed_data';

import '../../../data/db_dump.dart';

export '../../../data/db_dump.dart' show BackupFormatException, TableRows;

/// The `format` field of every backup file this app writes.
const kBackupFormat = 'xpense-backup';

/// The newest file layout this build can write.
const kBackupFormatVersion = 1;

/// The newest file layout this build can **read**. A file is refused only when
/// its `minReaderVersion` is above this. It is bumped only for a change an old
/// reader could not survive (it should be about never): unknown tables, unknown
/// columns and missing columns are all tolerated by design and need no bump.
const kReaderFormatVersion = 1;

/// A file written by a newer format than this build can read. The message says
/// what to do, because "update the app" alone strands someone who is going
/// backwards.
class BackupTooNewException implements Exception {
  const BackupTooNewException(this.required);
  final int required;

  String get message =>
      'This file needs a newer backup format (v$required) than this version '
      'of the app reads (v$kReaderFormatVersion). Open it in the newer app and '
      'use Export there, or update this app. Your data on this phone was not '
      'changed.';

  @override
  String toString() => message;
}

/// A parsed backup file. [tables] holds only tables whose rows were well
/// formed; it may include tables this schema does not have, which the importer
/// ignores.
class DecodedBackup {
  const DecodedBackup({
    required this.formatVersion,
    required this.minReaderVersion,
    required this.tables,
    this.appVersion,
    this.schemaVersion,
    this.exportedAt,
    this.settings,
  });

  final int formatVersion;
  final int minReaderVersion;
  final String? appVersion;
  final int? schemaVersion;
  final DateTime? exportedAt;
  final Map<String, dynamic>? settings;
  final Map<String, TableRows> tables;
}

const _blobKey = r'$blob';

/// Writes the versioned JSON backup.
///
/// ```json
/// { "format": "xpense-backup", "formatVersion": 1, "minReaderVersion": 1,
///   "appVersion": "2.1.0", "schemaVersion": 8, "exportedAt": "2026-12-12T...Z",
///   "settings": { ... },
///   "tables": { "records": [ { "id": "...", "amount_minor": 1200, ... } ] } }
/// ```
///
/// Rows are keyed by column name, never position. Money stays integer minor
/// units. Dates and booleans are the integers SQLite stores (unix seconds, 0/1),
/// so a round trip is exact.
Uint8List encodeBackup({
  required Map<String, TableRows> tables,
  required Map<String, dynamic> settings,
  required String appVersion,
  required int schemaVersion,
  required DateTime exportedAt,
}) {
  final doc = <String, Object?>{
    'format': kBackupFormat,
    'formatVersion': kBackupFormatVersion,
    'minReaderVersion': 1,
    'appVersion': appVersion,
    'schemaVersion': schemaVersion,
    'exportedAt': exportedAt.toUtc().toIso8601String(),
    'settings': settings,
    'tables': tables,
  };
  return Uint8List.fromList(utf8.encode(jsonEncode(doc, toEncodable: _enc)));
}

Object? _enc(Object? v) {
  if (v is Uint8List) return {_blobKey: base64Encode(v)};
  if (v is DateTime) return v.toUtc().toIso8601String();
  throw JsonUnsupportedObjectError(v);
}

/// Parses [bytes] as a backup file. Throws [BackupFormatException] when it is
/// not one (or is truncated) and [BackupTooNewException] when its
/// `minReaderVersion` is above [kReaderFormatVersion]. Never touches a
/// database.
DecodedBackup decodeBackup(Uint8List bytes) {
  final Object? root;
  try {
    var text = utf8.decode(bytes);
    if (text.isNotEmpty && text.codeUnitAt(0) == 0xFEFF) {
      text = text.substring(1);
    }
    root = jsonDecode(text);
  } on FormatException {
    throw const BackupFormatException(
      'This is not a readable backup file. It may be damaged or incomplete.',
    );
  }
  if (root is! Map || root['format'] != kBackupFormat) {
    throw const BackupFormatException('This file is not an Xpense backup.');
  }
  final formatVersion = _int(root['formatVersion']) ?? 1;
  final minReader = _int(root['minReaderVersion']) ?? 1;
  if (minReader > kReaderFormatVersion) {
    throw BackupTooNewException(minReader);
  }

  final rawTables = root['tables'];
  if (rawTables is! Map) {
    throw const BackupFormatException('The backup has no data in it.');
  }
  final tables = <String, TableRows>{};
  rawTables.forEach((name, rows) {
    if (name is! String) return;
    // A damaged table must fail the whole restore: skipping it would empty the
    // table on this phone and still report success.
    if (rows is! List) {
      throw BackupFormatException('Table "$name" is damaged');
    }
    final out = <Map<String, Object?>>[];
    for (final r in rows) {
      if (r is! Map) throw BackupFormatException('Table "$name" is damaged');
      out.add({
        for (final e in r.entries) '${e.key}': _decodeValue(e.value),
      });
    }
    tables[name] = out;
  });

  final settings = root['settings'];
  final exported = root['exportedAt'];
  final appVersion = root['appVersion'];
  return DecodedBackup(
    formatVersion: formatVersion,
    minReaderVersion: minReader,
    appVersion: appVersion is String ? appVersion : null,
    schemaVersion: _int(root['schemaVersion']),
    exportedAt: exported is String ? DateTime.tryParse(exported) : null,
    settings: settings is Map ? Map<String, dynamic>.from(settings) : null,
    tables: tables,
  );
}

int? _int(Object? v) => v is int ? v : (v is num ? v.toInt() : null);

Object? _decodeValue(Object? v) {
  if (v is Map && v.length == 1 && v[_blobKey] is String) {
    return base64Decode(v[_blobKey] as String);
  }
  if (v is double && v == v.truncateToDouble()) {
    // A JSON writer that turned 5 into 5.0. The columns are INTEGER or TEXT,
    // and an integral double belongs to the former.
    return v.toInt();
  }
  return v;
}
