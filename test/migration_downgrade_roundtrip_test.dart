import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as s3;
import 'package:xpense_traker/data/database.dart';

/// 2.1 -> 1.0.x -> 2.1 round trip.
///
/// 1.0.x restores a Drive backup by swapping the whole SQLite file in. The
/// file 2.1 uploads is a full v9 database (tagged schema 7 in its metadata so
/// old apps accept it). 1.0.x opens it, finds user_version 9, runs no
/// migration step and stamps user_version 7. The file still holds every v8
/// and v9 table and column. When 2.1 is installed over that, onUpgrade runs
/// from 7 and must cope with the tables and columns already being there.
void main() {
  test('a v9 file stamped v7 by an older app opens on 2.1 with its data', () async {
    final dir = await Directory.systemTemp.createTemp('xpense_rt');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/xpense.sqlite';

    // 1. 2.1 writes a full v9 file with a record, a group row and a bin entry.
    final first = AppDatabase.forTesting(NativeDatabase(File(path)));
    await first.customStatement(
        "INSERT INTO records (id, amount_minor, type, occurred_at, created_at) VALUES ('r1', 12345, 'expense', 1764547200, 1764547200)");
    await first.customStatement(
        "INSERT INTO trash (id, kind, title, deleted_at, payload_json) VALUES ('t1', 'record', 'x', 1, '{}')");
    await first.close();

    // 2. What 1.0.x leaves behind: same tables, user_version 7.
    final raw = s3.sqlite3.open(path);
    raw.execute('PRAGMA user_version = 7');
    raw.dispose();

    // 3. 2.1 installed over it.
    final db = AppDatabase.forTesting(NativeDatabase(File(path)));
    addTearDown(db.close);
    final rows = await db.select(db.records).get();
    expect(rows.single.amountMinor, 12345);
    expect((await db.select(db.trash).get()).single.id, 't1');
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.read<int>('user_version'), 9);
  });

  test('every migration column step goes through _addColumnIfMissing', () {
    final src = File('lib/data/database.dart').readAsStringSync();
    final bare = RegExp(r'await m\.addColumn\(').allMatches(src).length;
    // The one inside the helper itself.
    expect(bare, 1);
  });
}
