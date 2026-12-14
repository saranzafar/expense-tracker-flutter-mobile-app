import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:xpense_traker/features/notifications/data/notification_service.dart';

void main() {
  setUpAll(tzdata.initializeTimeZones);
  setUp(() => tz.setLocalLocation(tz.getLocation('Pacific/Auckland')));

  test('a working lookup wins', () async {
    await resolveLocalTimezone(zoneName: () async => 'Asia/Karachi');
    expect(tz.local.name, 'Asia/Karachi');
  });

  test('a throwing lookup falls back to the device offset, not UTC', () async {
    final now = DateTime.now();
    await resolveLocalTimezone(
      zoneName: () async => throw Exception('no platform'),
      clock: () => now,
    );
    final ms = now.toUtc().millisecondsSinceEpoch;
    expect(
      tz.local.timeZone(ms).offset,
      now.timeZoneOffset,
    );
  });

  test('an unknown zone name also falls back', () async {
    final now = DateTime.now();
    await resolveLocalTimezone(
      zoneName: () async => 'Mars/Olympus',
      clock: () => now,
    );
    expect(
      tz.local.timeZone(now.toUtc().millisecondsSinceEpoch).offset,
      now.timeZoneOffset,
    );
  });

  test('a fixed-offset location is built when no zone matches', () {
    // +05:17 matches no real zone.
    final odd = _FakeOffset(const Duration(hours: 5, minutes: 17));
    final loc = locationForDeviceOffset(odd);
    expect(
      loc.timeZone(odd.toUtc().millisecondsSinceEpoch).offset,
      const Duration(hours: 5, minutes: 17),
    );
  });
}

class _FakeOffset implements DateTime {
  _FakeOffset(this.timeZoneOffset);
  @override
  final Duration timeZoneOffset;
  @override
  DateTime add(Duration d) => this;
  @override
  DateTime toUtc() => DateTime.utc(2026, 12, 12);
  @override
  String get timeZoneName => 'X';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
