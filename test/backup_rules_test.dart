import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Keystore keys are never backed up. If Auto Backup restores the encrypted
/// remembered-accounts file onto a phone without its key, it can never be
/// decrypted (seen on a real device). Keep secure storage out of backups.
void main() {
  const res = 'android/app/src/main/res/xml/';
  const secure = [
    'FlutterSecureStorage.xml',
    'FlutterSecureKeyStorage.xml',
    'FlutterSecureStorageConfiguration.xml',
  ];

  test('the manifest points at both rule files', () {
    final m = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(m, contains('android:fullBackupContent="@xml/backup_rules"'));
    expect(
      m,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
  });

  for (final name in ['backup_rules.xml', 'data_extraction_rules.xml']) {
    test('$name excludes the secure storage files, not the database', () {
      final x = File('$res$name').readAsStringSync();
      for (final f in secure) {
        expect(x, contains('<exclude domain="sharedpref" path="$f"'));
      }
      expect(x, isNot(contains('FlutterSharedPreferences')));
      expect(x, isNot(contains('domain="database"')));
    });
  }
}
