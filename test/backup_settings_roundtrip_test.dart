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
import 'package:xpense_traker/data/features.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/backup/data/backup_format.dart';
import 'package:xpense_traker/features/backup/data/backup_repo.dart';
import 'package:xpense_traker/features/cat/data/cat_prefs.dart';
import 'package:xpense_traker/features/notifications/data/reminder_prefs.dart';

class _FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePaths(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => dir;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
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
    dir = Directory.systemTemp.createTempSync('xpense-settings-');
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

  Uint8List withSettings(Uint8List bytes, void Function(Map s) edit) {
    final doc = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    edit(doc['settings'] as Map);
    return Uint8List.fromList(utf8.encode(jsonEncode(doc)));
  }

  test('features, reminders and the cat all travel in one backup', () async {
    final a = make();
    await a.read(featuresProvider.notifier).set(AppFeature.loans, false);
    await a.read(featuresProvider.notifier).set(AppFeature.insights, false);
    await a.read(reminderPrefsProvider.notifier).setDaily(true);
    await a.read(reminderPrefsProvider.notifier).setMinutes(7 * 60 + 30);
    await a.read(reminderPrefsProvider.notifier).setLoanAlerts(false);
    await a.read(catEnabledProvider.notifier).set(false);
    final bytes = await a.read(backupRepoProvider).exportBytes();

    final s = decodeBackup(bytes).settings!;
    expect((s['features'] as Map)['loans'], false);
    expect((s['features'] as Map)['groups'], true);
    expect((s['reminders'] as Map)['minutes'], 450);
    expect(s['catEnabled'], false);

    // A fresh install with everything at its defaults.
    SharedPreferences.setMockInitialValues({});
    final b = make();
    await b.read(catEnabledProvider.notifier).set(true);
    final r = await b.read(backupRepoProvider).importBytes(bytes);
    expect(r.outcome, RestoreOutcome.success, reason: r.message);

    final f = b.read(featuresProvider);
    expect(f.loans, isFalse);
    expect(f.insights, isFalse);
    expect(f.groups && f.split && f.projects, isTrue);
    final rem = b.read(reminderPrefsProvider);
    expect(rem.dailyEnabled, isTrue);
    expect(rem.minutesOfDay, 450);
    expect(rem.loanAlerts, isFalse);
    expect(b.read(catEnabledProvider), isFalse);

    // And it was persisted, not only held in memory.
    final disk = await FeaturesRepo().read();
    expect(disk.loans, isFalse);
    expect(disk.insights, isFalse);
  });

  test('a backup without a features block leaves the toggles alone', () async {
    final c = make();
    await c.read(featuresProvider.notifier).set(AppFeature.projects, false);
    final bytes = withSettings(
      await c.read(backupRepoProvider).exportBytes(),
      (s) => s.remove('features'),
    );
    final r = await c.read(backupRepoProvider).importBytes(bytes);
    expect(r.outcome, RestoreOutcome.success, reason: r.message);
    expect(c.read(featuresProvider).projects, isFalse);
  });

  test('a features block with junk entries keeps those features on', () async {
    final c = make();
    await c.read(featuresProvider.notifier).set(AppFeature.groups, false);
    final bytes = withSettings(
      await c.read(backupRepoProvider).exportBytes(),
      (s) => s['features'] = {'groups': 'no', 'loans': false, 'bogus': 1},
    );
    final r = await c.read(backupRepoProvider).importBytes(bytes);
    expect(r.outcome, RestoreOutcome.success, reason: r.message);
    final f = c.read(featuresProvider);
    expect(f.groups, isTrue, reason: 'a non-bool entry means on');
    expect(f.loans, isFalse);
  });

  test('the widget balance is never restored as on from a backup', () async {
    final a = make();
    await a.read(reminderPrefsProvider.notifier).setWidgetBalance(true);
    final bytes = await a.read(backupRepoProvider).exportBytes();
    SharedPreferences.setMockInitialValues({});
    final b = make();
    final r = await b.read(backupRepoProvider).importBytes(bytes);
    expect(r.outcome, RestoreOutcome.success, reason: r.message);
    expect(b.read(reminderPrefsProvider).widgetBalance, isFalse);
  });
}
