import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/diagnostics/data/app_logger.dart';
import 'package:xpense_traker/features/diagnostics/data/diagnostics_prefs.dart';
import 'package:xpense_traker/features/diagnostics/data/diagnostics_service.dart';
import 'package:xpense_traker/features/diagnostics/data/log_scrubber.dart';
import 'package:xpense_traker/features/diagnostics/data/log_store.dart';
import 'package:xpense_traker/features/settings/ui/settings_page.dart';

class FakeUploader implements DiagnosticsUploader {
  final batches = <List<Map<String, Object?>>>[];
  bool fail = false;
  int calls = 0;
  @override
  Future<void> insert(List<Map<String, Object?>> rows) async {
    calls++;
    if (fail) throw Exception('offline');
    batches.add(rows);
  }
}

const _ctx = DiagnosticsContext(
  installId: 'abcdef0123456789',
  appVersion: '2.1.0',
  buildNumber: 9,
  os: 'android 11',
  device: 'Test Phone',
);

void main() {
  late Directory dir;
  late DateTime clock;
  late File file;
  late LogStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('diag');
    file = File('${dir.path}/logs/app-log.jsonl');
    clock = DateTime.utc(2026, 12, 15, 12);
    store = LogStore(file: () async => file, now: () => clock);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('scrubber', () {
    test('emails, tokens, digit runs', () {
      expect(scrubMessage('mail ali.k@example.com now'), 'mail <email> now');
      expect(
        scrubMessage('jwt eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.abc_DEF-123 x'),
        'jwt <token> x',
      );
      expect(
        scrubMessage('key a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8 end'),
        'key <token> end',
      );
      expect(scrubMessage('paid 12500 to 03001234567'), 'paid <n> to <n>');
      expect(
        scrubMessage('SqliteException(1): no such column'),
        'SqliteException(1): no such column',
      );
    });
    test('long paths without digits survive; stacks keep numbers', () {
      const p = 'package:xpense_traker/features/backup/data/backup_service';
      expect(scrubMessage(p), p);
      expect(
        scrubStack('#0 main (file.dart:12345:7)'),
        '#0 main (file.dart:12345:7)',
      );
    });
  });

  group('store', () {
    test('drops entries older than 7 days on read and append', () async {
      await store.append('error', 'a', 'old', null);
      clock = clock.add(const Duration(days: 7, minutes: 1));
      expect(await store.take(50), isEmpty);
      expect(file.existsSync(), isFalse);
      await store.append('error', 'a', 'x', null);
      clock = clock.add(const Duration(days: 6));
      await store.append('error', 'a', 'y', null);
      clock = clock.add(const Duration(days: 2));
      await store.append('error', 'a', 'z', null);
      expect((await store.all()).map((e) => e.message), ['y', 'z']);
    });

    test('dedupe bumps count and keeps the first time', () async {
      await store.append('error', 's', 'boom', null);
      final first = clock;
      clock = clock.add(const Duration(hours: 1));
      await store.append('error', 's', 'boom', null);
      await store.append('warning', 's', 'boom', null);
      final all = await store.all();
      expect(all, hasLength(2));
      expect(all.first.count, 2);
      expect(all.first.occurredAt, first);
    });

    test('caps at 300, oldest first', () async {
      for (var i = 0; i < 305; i++) {
        await store.append('error', 's', 'm$i', null);
      }
      final all = await store.all();
      expect(all, hasLength(kLogMaxEntries));
      expect(all.first.message, 'm5');
      expect(all.last.message, 'm304');
    });

    test('removeSent keeps entries bumped during upload', () async {
      await store.append('error', 's', 'a', null);
      final sent = await store.take(50);
      await store.append('error', 's', 'a', null);
      await store.append('error', 's', 'b', null);
      await store.removeSent(sent);
      final left = await store.all();
      expect(left.map((e) => '${e.message}${e.count}'), ['a1', 'b1']);
    });

    test('a failing file never throws', () async {
      final bad = LogStore(
        file: () async => throw StateError('no disk'),
        now: () => clock,
      );
      await bad.append('error', 's', 'm', null);
      expect(await bad.take(5), isEmpty);
      await bad.clear();
      final logger = AppLogger(store: bad);
      logger.record('error', 's', 'm');
      await Future<void>.delayed(Duration.zero);
    });
  });

  group('logger', () {
    test('scrubs, truncates and only keeps failure-like debugPrints', () async {
      final logger = AppLogger(store: store);
      logger.record('error', 'x', 'for a@b.co amount 99999 ${'z' * 3000}');
      logger.recordPrint('[backup] upload failed: 50012');
      logger.recordPrint('[backup] all good');
      logger.recordPrint('no tag but failed');
      await store.all();
      final all = await store.all();
      expect(all, hasLength(2));
      expect(all[0].message.length, 2000);
      expect(all[0].message, startsWith('for <email> amount <n> '));
      expect(all[1].source, 'backup');
      expect(all[1].message, 'upload failed: <n>');
    });

    test('is re-entrancy safe', () async {
      final logger = AppLogger(store: store);
      var calls = 0;
      logger.onLogged = () {
        calls++;
        logger.record('error', 's', 'again');
      };
      logger.record('error', 's', 'first');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(calls, 1);
      expect((await store.all()).map((e) => e.message), ['first']);
    });

    test('disabled records nothing', () async {
      final logger = AppLogger(store: store, enabled: false);
      logger.record('error', 's', 'm');
      expect(await store.all(), isEmpty);
    });
  });

  group('service', () {
    late FakeUploader up;
    var on = true;
    DiagnosticsService make({bool available = true}) => DiagnosticsService(
      store: store,
      uploader: up,
      context: () async => _ctx,
      enabled: () => on,
      available: () => available,
      isOnline: () => true,
      now: () => clock,
    );

    setUp(() {
      up = FakeUploader();
      on = true;
    });

    test('uploads in batches of 50 and deletes what was sent', () async {
      for (var i = 0; i < 120; i++) {
        await store.append('error', 's', 'm$i', 'st');
      }
      await make().flush();
      expect(up.batches.map((b) => b.length), [50, 50, 20]);
      expect(up.batches.first.first['install_id'], 'abcdef0123456789');
      expect(up.batches.first.first['level'], 'error');
      expect(await store.all(), isEmpty);
    });

    test('keeps everything on failure and backs off', () async {
      for (var i = 0; i < 3; i++) {
        await store.append('error', 's', 'm$i', null);
      }
      up.fail = true;
      final s = make();
      await s.flush();
      expect(await store.all(), hasLength(3));
      await s.flush(force: false);
      expect(up.calls, 1, reason: 'backoff blocks unforced retry');
      up.fail = false;
      await s.flush();
      expect(await store.all(), isEmpty);
    });

    test('a failure on the second batch keeps only the unsent', () async {
      for (var i = 0; i < 60; i++) {
        await store.append('error', 's', 'm$i', null);
      }
      final flaky = _FailSecond();
      await DiagnosticsService(
        store: store,
        uploader: flaky,
        context: () async => _ctx,
        enabled: () => true,
        available: () => true,
        isOnline: () => true,
        now: () => clock,
      ).flush();
      expect(await store.all(), hasLength(10));
    });

    test('off or unconfigured uploads nothing', () async {
      await store.append('error', 's', 'm', null);
      on = false;
      await make().flush();
      on = true;
      await make(available: false).flush();
      expect(up.calls, 0);
      expect(await store.all(), hasLength(1));
    });

    test('sync purges expired entries even when unconfigured', () async {
      await store.append('error', 's', 'm', null);
      clock = clock.add(const Duration(days: 8));
      await make(available: false).sync();
      expect(file.existsSync(), isFalse);
    });
  });

  group('switch', () {
    testWidgets('turning it off deletes the file and stops capture', (t) async {
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final logger = AppLogger(store: store);
      await t.runAsync(() => store.append('error', 's', 'm', null));
      final c = ProviderContainer(
        overrides: [
          appLoggerProvider.overrideWithValue(logger),
          errorReportsProvider.overrideWith(() => _On()),
          appVersionProvider.overrideWith((_) async => '2.1.0'),
        ],
      );
      addTearDown(c.dispose);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: buildAppTheme(),
            home: const SettingsPage(),
          ),
        ),
      );
      await t.pumpAndSettle();
      final row = find.text('Send error reports');
      await t.scrollUntilVisible(
        row,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.textContaining('Deleted from this phone once sent'),
        findsOneWidget,
      );
      expect(t.widget<Switch>(find.byType(Switch).last).value, isTrue);
      await t.tap(row);
      await t.pump();
      for (var i = 0; i < 3; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await t.pump();
      }
      expect(c.read(errorReportsProvider), isFalse);
      expect(logger.enabled, isFalse);
      expect(file.existsSync(), isFalse);
      logger.record('error', 's', 'later');
      expect(await t.runAsync(() => store.all()), isEmpty);
    });
  });
}

class _On extends ErrorReportsNotifier {
  @override
  bool build() => true;
}

class _FailSecond implements DiagnosticsUploader {
  int n = 0;
  @override
  Future<void> insert(List<Map<String, Object?>> rows) async {
    if (n++ >= 1) throw Exception('x');
  }
}
