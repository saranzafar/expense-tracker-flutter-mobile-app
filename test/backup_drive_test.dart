import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/features/backup/data/backup_service.dart';
import 'package:xpense_traker/features/backup/data/drive_client.dart';
import 'package:xpense_traker/features/backup/data/sqlite_source.dart';

import 'support/backup_seed.dart';
import 'support/fake_drive.dart';

Uint8List _b(String s) => Uint8List.fromList(utf8.encode(s));

BackupMetadata _meta(
  int schema, {
  DateTime? at,
  String app = '2.1.0',
  int? format,
  Map<String, dynamic>? settings,
}) => BackupMetadata(
  schemaVersion: schema,
  createdAt: at ?? DateTime.utc(2026, 12, 12),
  recordCount: 3,
  appVersion: app,
  formatVersion: format,
  settings: settings,
);

RemoteBackupInfo _info({
  required BackupMetadata? meta,
  BackupSlot slot = BackupSlot.latest,
  DateTime? modified,
}) => RemoteBackupInfo(
  fileId: 'x',
  slot: slot,
  sizeBytes: 1,
  modifiedAt: modified ?? DateTime.utc(2026, 12, 12),
  metadata: meta,
);

void main() {
  late FakeDrive drive;
  late DriveClient client;

  setUp(() {
    drive = FakeDrive();
    client = DriveClient(
      () async => {'Authorization': 'Bearer t'},
      httpClient: drive.client,
    );
  });

  Future<void> up(
    String json, {
    required bool rotate,
    String legacy = 'sqlite',
    DateTime? at,
  }) => client.upload(
    json: _b(json),
    jsonMeta: _meta(8, at: at, format: 1),
    rotate: rotate,
    legacySqlite: _b(legacy),
    legacyMeta: _meta(kLegacySchemaTag, at: at, settings: {'displayName': 'A'}),
  );

  String content(String name) => utf8.decode(drive.named(name)!.bytes);

  group('Drive keeps the previous copy', () {
    test('first upload writes the JSON and the legacy mirror', () async {
      await up('one', rotate: false);
      expect(drive.names,
          [kBackupJsonName, kBackupFileName]..sort());
      expect(content(kBackupJsonName), 'one');
      expect(drive.named(kBackupPrevName), isNull);
    });

    test('a rotating upload moves the old latest to "previous"', () async {
      await up('one', rotate: false);
      await up('two', rotate: true);
      expect(content(kBackupJsonName), 'two');
      expect(content(kBackupPrevName), 'one');
      expect(drive.names,
          [kBackupJsonName, kBackupPrevName, kBackupFileName]..sort());
    });

    test('a third rotation drops only the oldest', () async {
      await up('one', rotate: false);
      await up('two', rotate: true);
      await up('three', rotate: true);
      expect(content(kBackupJsonName), 'three');
      expect(content(kBackupPrevName), 'two');
      expect(drive.files.length, 3);
    });

    test('a non-rotating upload overwrites latest and leaves previous alone',
        () async {
      await up('one', rotate: false);
      await up('two', rotate: true);
      await up('two-b', rotate: false);
      expect(content(kBackupJsonName), 'two-b');
      expect(content(kBackupPrevName), 'one');
    });

    test('the first upload after v2.0.0 keeps the old SQLite as "previous"',
        () async {
      // A v2.0.0 user: only the legacy file exists, and it is about to be
      // overwritten with new data.
      drive.add(kBackupFileName, _b('old-v8-sqlite'),
          description: _meta(8, app: '2.0.0').toJsonString());
      await up('first-json', rotate: false, legacy: 'new-sqlite');
      expect(content(kBackupPrevName), 'old-v8-sqlite');
      expect(content(kBackupFileName), 'new-sqlite');
      expect(content(kBackupJsonName), 'first-json');
      // And the copy kept its description, so the restore sheet can describe it.
      expect(BackupMetadata.tryParse(drive.named(kBackupPrevName)!.description)!
          .appVersion, '2.0.0');
    });
  });

  group('legacy mirror', () {
    test('is tagged schema 7 so v1.0.x and v2.0.0 accept it', () async {
      await up('one', rotate: false);
      final m = BackupMetadata.tryParse(drive.named(kBackupFileName)!.description)!;
      expect(m.schemaVersion, kLegacySchemaTag);
      expect(kLegacySchemaTag, lessThanOrEqualTo(7),
          reason: 'v1.0.5 refuses anything above its own schema (7)');
      expect(m.settings, {'displayName': 'A'},
          reason: 'old readers take settings from the description');
      expect(m.formatVersion, isNull);
    });

    test('the JSON file carries the real schema version and format', () async {
      await up('one', rotate: false);
      final m = BackupMetadata.tryParse(drive.named(kBackupJsonName)!.description)!;
      expect(m.schemaVersion, 8);
      expect(m.formatVersion, 1);
    });

    test('the mirror is a real SQLite file an old reader can open', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await seedLedger(db);
      final dir = Directory.systemTemp.createTempSync('xpense-mirror-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final bytes = await BackupService(db).exportSqlite(dir);
      expect(looksLikeSqlite(bytes), isTrue);
    });

    test('only additive schema changes since v7 (columns are never dropped)',
        () async {
      // The mirror claims "v7" so a v1.0.x app will open a newer file. That is
      // honest only while the schema grows by addition. A migration that drops
      // or renames a v7 or v8 column fails here: stop writing the mirror (see
      // docs/decisions.md) instead of silently breaking downgrade restores.
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final now = {
        for (final t in db.allTables)
          t.actualTableName: {for (final c in t.$columns) c.$name},
      };
      for (final fixture in [
        'test/fixtures/backup_v7.sqlite',
        'test/fixtures/backup_v8.sqlite',
      ]) {
        _columnsOf(fixture).forEach((table, cols) {
          expect(now[table], isNotNull, reason: '$fixture: $table was dropped');
          expect(now[table]!.containsAll(cols), isTrue,
              reason: '$fixture: $table lost ${cols.difference(now[table]!)}');
        });
      }
    });
  });

  group('restore picks the right file', () {
    test('JSON first, then previous, then the legacy SQLite', () async {
      drive.add(kBackupFileName, _b('legacy'),
          description: _meta(8, app: '2.0.0').toJsonString());
      var all = await client.listBackups();
      expect(all.best!.slot, BackupSlot.legacy);

      await up('json', rotate: false);
      all = await client.listBackups();
      expect(all.best!.slot, BackupSlot.latest);
      expect(utf8.decode(await client.download(all.best!.fileId)), 'json');

      // If the newest JSON vanished, the previous one is what is offered.
      drive.files.removeWhere((_, f) => f.name == kBackupJsonName);
      all = await client.listBackups();
      expect(all.best!.slot, BackupSlot.previous);
    });

    test('an empty folder has nothing to restore', () async {
      expect((await client.listBackups()).best, isNull);
      expect(await client.findBackup(), isNull);
    });
  });

  group('shouldRotate', () {
    final now = DateTime.utc(2026, 12, 12, 12);
    bool rotate(RemoteBackupInfo? l, {String app = '2.1.0', int schema = 8}) =>
        shouldRotate(l, now: now, appVersion: app, schemaVersion: schema);

    test('nothing to rotate on a first upload', () {
      expect(rotate(null), isFalse);
    });
    test('a two-minute-old latest is simply overwritten', () {
      final l = _info(meta: _meta(8, at: now.subtract(const Duration(minutes: 2))));
      expect(rotate(l), isFalse);
    });
    test('a day-old latest is kept as previous', () {
      final l = _info(meta: _meta(8, at: now.subtract(const Duration(hours: 25))));
      expect(rotate(l), isTrue);
    });
    test('a latest from another app version is always kept (the downgrade case)',
        () {
      final l = _info(
          meta: _meta(8, at: now.subtract(const Duration(minutes: 1)), app: '2.0.0'));
      expect(rotate(l), isTrue);
    });
    test('a latest from another schema is always kept', () {
      final l = _info(meta: _meta(7, at: now.subtract(const Duration(minutes: 1))));
      expect(rotate(l), isTrue);
    });
    test('a latest with no readable metadata is kept', () {
      expect(rotate(_info(meta: null)), isTrue);
    });
  });
}

Map<String, Set<String>> _columnsOf(String path) {
  final raw = sql.sqlite3.open(path, mode: sql.OpenMode.readOnly);
  try {
    final out = <String, Set<String>>{};
    final tables = raw
        .select("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")
        .map((r) => r['name'] as String);
    for (final t in tables) {
      out[t] = {
        for (final r in raw.select('PRAGMA table_info("$t")')) r['name'] as String,
      };
    }
    return out;
  } finally {
    raw.dispose();
  }
}
