import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/backup/data/backup_format.dart';
import 'package:xpense_traker/features/backup/data/backup_repo.dart';
import 'package:xpense_traker/features/backup/data/backup_service.dart';
import 'package:xpense_traker/features/cat/data/cat_prefs.dart';

import 'support/backup_seed.dart';

class _FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePaths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

Uint8List _json(Map<String, Object?> tables) => Uint8List.fromList(
  utf8.encode(
    jsonEncode({
      'format': 'xpense-backup',
      'formatVersion': 1,
      'minReaderVersion': 1,
      'schemaVersion': 8,
      'tables': tables,
    }),
  ),
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('a damaged table fails the restore', () {
    test('a table that is not a list throws', () {
      expect(
        () => decodeBackup(_json({'records': 'oops'})),
        throwsA(
          isA<BackupFormatException>().having(
            (e) => e.message,
            'message',
            'Table "records" is damaged',
          ),
        ),
      );
    });

    test('a row that is not a map throws', () {
      expect(
        () => decodeBackup(_json({'categories': [1, 2]})),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('live data is untouched when the file is refused', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await seedLedger(db);
      final before = await db.countRecords();
      expect(before, greaterThan(0));
      final dir = Directory.systemTemp.createTempSync('xpense-damage-');
      addTearDown(() => dir.deleteSync(recursive: true));
      await expectLater(
        BackupService(db).importBytes(
          _json({'records': 'oops'}),
          safetyDir: dir,
        ),
        throwsA(isA<BackupFormatException>()),
      );
      expect(await db.countRecords(), before);
    });
  });

  group('the cat setting rides in the backup', () {
    late Directory dir;
    late AppDatabase db;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'x',
        packageName: 'x',
        version: '2.1.0',
        buildNumber: '1',
        buildSignature: '',
      );
      dir = Directory.systemTemp.createTempSync('xpense-cat-');
      PathProviderPlatform.instance = _FakePaths(dir.path);
      db = AppDatabase.forTesting(NativeDatabase.memory());
    });
    tearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });

    ProviderContainer make() {
      final c = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('off is exported and restored on another install', () async {
      final a = make();
      await a.read(catEnabledProvider.notifier).set(false);
      final bytes = await a.read(backupRepoProvider).exportBytes();
      expect(decodeBackup(bytes).settings?['catEnabled'], false);

      SharedPreferences.setMockInitialValues({});
      final b = make();
      await b.read(catEnabledProvider.notifier).set(true);
      final r = await b.read(backupRepoProvider).importBytes(bytes);
      expect(r.outcome, RestoreOutcome.success, reason: r.message);
      expect(b.read(catEnabledProvider), isFalse);
    });

    test('an older backup without the key leaves the cat alone', () async {
      final c = make();
      await c.read(catEnabledProvider.notifier).set(true);
      final bytes = await c.read(backupRepoProvider).exportBytes();
      final doc = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      (doc['settings'] as Map).remove('catEnabled');
      final r = await c
          .read(backupRepoProvider)
          .importBytes(Uint8List.fromList(utf8.encode(jsonEncode(doc))));
      expect(r.outcome, RestoreOutcome.success, reason: r.message);
      expect(c.read(catEnabledProvider), isTrue);
    });
  });
}
