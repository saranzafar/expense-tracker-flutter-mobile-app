/// Wiring: the scheduler, the coordinator that turns app state into a
/// notification plan, and the provider the shell watches to keep it fresh.
library;

import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../data/database.dart';
import '../../../data/features.dart';
import '../../../data/people.dart';
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import 'notification_route.dart';
import 'notification_service.dart';
import 'reminder_plan.dart';
import 'reminder_prefs.dart';
import 'widget_bridge.dart';

final reminderSchedulerProvider = Provider<ReminderScheduler>(
  (_) => LocalNotificationScheduler(),
);

final widgetBridgeProvider = Provider<WidgetBridge>((_) => HomeWidgetBridge());

extension ReminderQueries on AppDatabase {
  /// Has any record been created since [start]? Drives "skip today's reminder
  /// when the day is already logged".
  Future<bool> hasRecordCreatedSince(DateTime start) async {
    final rows =
        await (select(records)
              ..where(
                (r) =>
                    r.createdAt.isBiggerOrEqualValue(start) &
                    // A group mirror arrives with a sync pull, it is not
                    // something the user logged.
                    r.groupExpenseId.isNull(),
              )
              ..limit(1))
            .get();
    return rows.isNotEmpty;
  }
}

enum PermissionOutcome { granted, denied }

class ReminderCoordinator {
  ReminderCoordinator(this._ref);
  final Ref _ref;

  StreamSubscription<NotificationRoute>? _notifSub;
  StreamSubscription<NotificationRoute>? _widgetSub;
  bool _started = false;
  bool _running = false;
  bool _again = false;

  ReminderScheduler get _scheduler => _ref.read(reminderSchedulerProvider);

  void _request(NotificationRoute? r) {
    if (r != null) {
      _ref.read(pendingNotificationRouteProvider.notifier).state = r;
    }
  }

  /// Once per app run, from the shell: arm tap handling (notification and
  /// widget, running and cold start), then bring the schedule up to date.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    await _scheduler.init();
    _notifSub = _scheduler.routes.listen(_request);
    _widgetSub = _ref.read(widgetBridgeProvider).routes.listen(_request);
    _request(await _scheduler.launchRoute());
    _request(await _ref.read(widgetBridgeProvider).launchRoute());
    await reschedule();
    await pushWidget();
  }

  void dispose() {
    _notifSub?.cancel();
    _widgetSub?.cancel();
  }

  /// Asks the OS for notification permission (the Android 13+ prompt).
  Future<PermissionOutcome> requestPermission() async =>
      await _scheduler.requestPermission()
      ? PermissionOutcome.granted
      : PermissionOutcome.denied;

  /// Rebuilds the whole schedule from current prefs and data. Calls overlap
  /// safely: one run at a time, and a call during a run triggers one more.
  Future<void> reschedule() async {
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      do {
        _again = false;
        await _rebuild();
      } while (_again);
    } catch (e) {
      debugPrint('[notify] reschedule failed: $e');
    } finally {
      _running = false;
    }
  }

  Future<void> _rebuild() async {
    final prefs = _ref.read(reminderPrefsProvider);
    if (!prefs.anyScheduled || !await _scheduler.notificationsAllowed()) {
      await _scheduler.cancelAll();
      return;
    }
    final now = _ref.read(clockProvider)();
    final db = _ref.read(databaseProvider);
    final plan = <PlannedNotification>[];
    if (prefs.dailyEnabled) {
      plan.addAll(
        planDailyReminders(
          now: now,
          minutesOfDay: prefs.minutesOfDay,
          loggedToday: await db.hasRecordCreatedSince(dayOf(now)),
        ),
      );
    }
    if (prefs.loanAlerts && _ref.read(featureAvailabilityProvider).loans) {
      final ledger = await db.watchPeopleLedger().first;
      plan.addAll(
        planLoanAlerts(
          loans: ledger.loans,
          now: now,
          currency: _ref.read(currencyProvider),
          hideAmounts: _ref.read(balanceHiddenProvider),
        ),
      );
    }
    await _scheduler.replaceAll(plan);
  }

  /// Writes the balance widget's text (a mask unless opted in and visible).
  Future<void> pushWidget() async {
    try {
      final prefs = _ref.read(reminderPrefsProvider);
      final hidden = _ref.read(balanceHiddenProvider);
      final code = _ref.read(currencyProvider);
      final show = prefs.widgetBalance && !hidden;
      final stats = show
          ? await _ref
                .read(databaseProvider)
                .watchStats(currencyCode: code.code)
                .first
          : null;
      await _ref
          .read(widgetBridgeProvider)
          .showBalance(
            BalanceWidgetText.resolve(
              widgetEnabled: prefs.widgetBalance,
              amountsHidden: hidden,
              formatted: () => formatMoney(stats?.availableBalance ?? 0, code),
            ),
          );
    } catch (e) {
      debugPrint('[widget] push failed: $e');
    }
  }
}

final reminderCoordinatorProvider = Provider<ReminderCoordinator>((ref) {
  final c = ReminderCoordinator(ref);
  ref.onDispose(c.dispose);
  return c;
});

/// Watched once by the shell. Starts the coordinator and re-runs it when
/// anything that changes the plan changes: the prefs, "Hide amounts", the
/// currency, or the data (a new record cancels today's nudge; a settled loan
/// cancels its alerts). Debounced, and silent while nothing is enabled.
final reminderAutoSyncProvider = Provider<void>((ref) {
  final c = ref.watch(reminderCoordinatorProvider);
  Timer? timer;
  void kick(Duration d, {bool widget = false}) {
    timer?.cancel();
    timer = Timer(d, () {
      c.reschedule();
      if (widget) c.pushWidget();
    });
  }

  ref.listen<ReminderPrefs>(reminderPrefsProvider, (prev, next) {
    if (prev == null || prev == next) return;
    kick(const Duration(seconds: 1), widget: true);
  });
  ref.listen<FeatureFlags>(featuresProvider, (prev, next) {
    if (prev == null || prev == next) return;
    kick(const Duration(seconds: 1));
  });
  ref.listen<bool>(balanceHiddenProvider, (_, _) {
    kick(const Duration(seconds: 1), widget: true);
  });
  ref.listen<CurrencyOption>(currencyProvider, (_, _) {
    kick(const Duration(seconds: 1), widget: true);
  });
  ref.listen<AsyncValue<void>>(dataChangeProvider, (_, next) {
    final p = ref.read(reminderPrefsProvider);
    if (next is! AsyncData || !(p.anyScheduled || p.widgetBalance)) return;
    kick(const Duration(seconds: 3), widget: p.widgetBalance);
  });
  ref.onDispose(() => timer?.cancel());

  Future.microtask(c.start);
});
