/// The one place that touches flutter_local_notifications.
///
/// [ReminderScheduler] is the seam: the coordinator and the tests talk to it,
/// and only [LocalNotificationScheduler] knows about the plugin, time zones
/// and Android channels. Every plugin call is guarded, so a platform without
/// the plugin (tests, desktop) degrades to "nothing scheduled" instead of
/// throwing.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../../core/theme.dart';
import 'notification_route.dart';
import 'reminder_plan.dart';

abstract class ReminderScheduler {
  /// Idempotent: time zones, channels, tap handlers.
  Future<void> init();

  /// Whether the OS will currently show our notifications.
  Future<bool> notificationsAllowed();

  /// Shows the Android 13+ permission prompt. True when granted (or when the
  /// OS needs no prompt). The system shows the dialog at most twice per
  /// install, after which this returns false without UI.
  Future<bool> requestPermission();

  /// Replaces everything we have scheduled with [plan].
  Future<void> replaceAll(List<PlannedNotification> plan);

  Future<void> cancelAll();

  /// Taps while the app is running.
  Stream<NotificationRoute> get routes;

  /// The tap that launched the app from a killed state, if any.
  Future<NotificationRoute?> launchRoute();
}

const _kDailyChannelId = 'daily_reminder';
const _kLoansChannelId = 'loans_due';

class LocalNotificationScheduler implements ReminderScheduler {
  LocalNotificationScheduler({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  final _routes = StreamController<NotificationRoute>.broadcast();
  Future<void>? _init;

  @override
  Stream<NotificationRoute> get routes => _routes.stream;

  @override
  Future<void> init() => _init ??= _doInit();

  Future<void> _doInit() async {
    if (!Platform.isAndroid) return; // the only platform we ship
    try {
      tzdata.initializeTimeZones();
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (e) {
      debugPrint('[notify] timezone setup failed: $e');
    }
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_xpense'),
        ),
        onDidReceiveNotificationResponse: (r) {
          final route = routeFromNotification(r.actionId, r.payload);
          if (route != null) _routes.add(route);
        },
      );
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      // Created up front so both appear in system settings, where either can
      // be muted on its own.
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _kDailyChannelId,
          'Daily reminder',
          description: 'A gentle nudge to note the day.',
        ),
      );
      await android?.createNotificationChannel(
        const AndroidNotificationChannel(
          _kLoansChannelId,
          'Loans due',
          description: 'Loans that are coming due or overdue.',
        ),
      );
    } catch (e) {
      debugPrint('[notify] init failed: $e');
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool> notificationsAllowed() async {
    if (!Platform.isAndroid) return false;
    try {
      await init();
      return await _android?.areNotificationsEnabled() ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) return false;
    try {
      await init();
      return await _android?.requestNotificationsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<NotificationRoute?> launchRoute() async {
    if (!Platform.isAndroid) return null;
    try {
      await init();
      final d = await _plugin.getNotificationAppLaunchDetails();
      final r = d?.notificationResponse;
      if (d == null || !d.didNotificationLaunchApp || r == null) return null;
      return routeFromNotification(r.actionId, r.payload);
    } catch (_) {
      return null;
    }
  }

  NotificationDetails _details(ReminderChannel c) {
    // The mint accent follows the palette; no colour literal lives here.
    final accent = AppPalette.of(Brightness.dark).brand;
    if (c == ReminderChannel.daily) {
      return NotificationDetails(
        android: AndroidNotificationDetails(
          _kDailyChannelId,
          'Daily reminder',
          channelDescription: 'A gentle nudge to note the day.',
          icon: 'ic_stat_xpense',
          color: accent,
          category: AndroidNotificationCategory.reminder,
          actions: const [
            AndroidNotificationAction(
              kActionAddExpense,
              'Expense',
              showsUserInterface: true,
            ),
            AndroidNotificationAction(
              kActionAddIncome,
              'Income',
              showsUserInterface: true,
            ),
          ],
        ),
      );
    }
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _kLoansChannelId,
        'Loans due',
        channelDescription: 'Loans that are coming due or overdue.',
        icon: 'ic_stat_xpense',
        color: accent,
        category: AndroidNotificationCategory.reminder,
      ),
    );
  }

  bool _ours(int id) =>
      (id >= kDailyIdBase && id <= kDailyIdBase + kDailyWindow + 1) ||
      id >= kLoanIdBase;

  @override
  Future<void> replaceAll(List<PlannedNotification> plan) async {
    if (!Platform.isAndroid) return;
    try {
      await init();
      final pending = await _plugin.pendingNotificationRequests();
      for (final p in pending) {
        if (_ours(p.id)) await _plugin.cancel(id: p.id);
      }
      for (final n in plan) {
        await _plugin.zonedSchedule(
          id: n.id,
          title: n.title,
          body: n.body,
          scheduledDate: tz.TZDateTime(
            tz.local,
            n.at.year,
            n.at.month,
            n.at.day,
            n.at.hour,
            n.at.minute,
          ),
          notificationDetails: _details(n.channel),
          // Inexact on purpose: no SCHEDULE_EXACT_ALARM / USE_EXACT_ALARM.
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: n.payload,
        );
      }
    } catch (e) {
      debugPrint('[notify] schedule failed: $e');
    }
  }

  @override
  Future<void> cancelAll() async {
    if (!Platform.isAndroid) return;
    try {
      await init();
      await _plugin.cancelAllPendingNotifications();
    } catch (e) {
      debugPrint('[notify] cancel failed: $e');
    }
  }
}
