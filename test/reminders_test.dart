import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xpense_traker/data/features.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/currency.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/people.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/screen_common.dart';
import 'package:xpense_traker/data/settings_repo.dart';
import 'package:xpense_traker/features/notifications/data/notification_providers.dart';
import 'package:xpense_traker/features/notifications/data/notification_route.dart';
import 'package:xpense_traker/features/notifications/data/notification_service.dart';
import 'package:xpense_traker/features/notifications/data/reminder_copy.dart';
import 'package:xpense_traker/features/notifications/data/reminder_plan.dart';
import 'package:xpense_traker/features/notifications/data/reminder_prefs.dart';
import 'package:xpense_traker/features/notifications/data/widget_bridge.dart';

class FakeScheduler implements ReminderScheduler {
  FakeScheduler({this.allowed = true, this.grant = true});
  bool allowed;
  bool grant;
  NotificationRoute? launch;
  List<PlannedNotification> plan = [];
  int cancelAllCalls = 0;
  int replaceCalls = 0;
  final ctrl = StreamController<NotificationRoute>.broadcast();

  @override
  Future<void> init() async {}
  @override
  Future<bool> notificationsAllowed() async => allowed;
  @override
  Future<bool> requestPermission() async {
    if (grant) allowed = true;
    return grant;
  }

  @override
  Future<void> replaceAll(List<PlannedNotification> p) async {
    replaceCalls++;
    plan = p;
  }

  @override
  Future<void> cancelAll() async {
    cancelAllCalls++;
    plan = [];
  }

  @override
  Stream<NotificationRoute> get routes => ctrl.stream;
  @override
  Future<NotificationRoute?> launchRoute() async => launch;
}

class FakeWidgetBridge implements WidgetBridge {
  BalanceWidgetText? last;
  NotificationRoute? launch;
  final ctrl = StreamController<NotificationRoute>.broadcast();
  @override
  Future<void> showBalance(BalanceWidgetText t) async => last = t;
  @override
  Stream<NotificationRoute> get routes => ctrl.stream;
  @override
  Future<NotificationRoute?> launchRoute() async => launch;
}

class _Currency extends CurrencyNotifier {
  @override
  CurrencyOption build() => currencyByCode('INR');
}

class _Hidden extends BalanceHiddenNotifier {
  _Hidden(this.v);
  final bool v;
  @override
  bool build() => v;
}

class _Prefs extends ReminderPrefsNotifier {
  _Prefs(this.v);
  final ReminderPrefs v;
  @override
  ReminderPrefs build() => v;
}

/// Thursday 10 Dec 2026, 15:00.
final _now = DateTime(2026, 12, 10, 15);

void main() {
  group('copy rotation', () {
    test('30 distinct lines, no amounts or digits', () {
      expect(kReminderLines.length, 30);
      expect(kReminderLines.toSet().length, 30);
      for (final l in kReminderLines) {
        expect(RegExp(r'[0-9]|Rs|₹|\$').hasMatch(l), isFalse, reason: l);
      }
    });

    test('never the same line on consecutive days, for years', () {
      var d = DateTime(2026, 1, 1);
      var prev = reminderLineIndex(d);
      for (var i = 0; i < 1500; i++) {
        d = DateTime(d.year, d.month, d.day + 1);
        final idx = reminderLineIndex(d);
        expect(idx, isNot(prev), reason: '$d');
        prev = idx;
      }
    });

    test('deterministic per date; every line used within 30 days', () {
      final a = DateTime(2026, 12, 10, 8);
      final b = DateTime(2026, 12, 10, 23);
      expect(reminderLineFor(a), reminderLineFor(b));
      final seen = <int>{
        for (var i = 0; i < 30; i++)
          reminderLineIndex(DateTime(2026, 12, 1 + i)),
      };
      expect(seen.length, 30);
    });
  });

  group('planDailyReminders', () {
    test('time already passed today: 14 days starting tomorrow', () {
      final plan = planDailyReminders(
        now: DateTime(2026, 12, 10, 21),
        minutesOfDay: 20 * 60,
        loggedToday: false,
      );
      expect(plan.length, 14);
      expect(plan.first.at, DateTime(2026, 12, 11, 20));
      expect(plan.last.at, DateTime(2026, 12, 24, 20));
      expect(plan.map((p) => p.id).toSet().length, 14);
    });

    test('time still ahead: today is included', () {
      final plan = planDailyReminders(
        now: DateTime(2026, 12, 10, 9),
        minutesOfDay: 20 * 60,
        loggedToday: false,
      );
      expect(plan.first.at, DateTime(2026, 12, 10, 20));
      expect(plan.length, 14);
    });

    test('a day already logged skips today only', () {
      final plan = planDailyReminders(
        now: DateTime(2026, 12, 10, 9),
        minutesOfDay: 20 * 60,
        loggedToday: true,
      );
      expect(plan.first.at, DateTime(2026, 12, 11, 20));
      expect(plan.length, 14);
    });

    test('consecutive scheduled lines differ and carry no amounts', () {
      final plan = planDailyReminders(
        now: _now,
        minutesOfDay: 20 * 60,
        loggedToday: false,
      );
      for (var i = 1; i < plan.length; i++) {
        expect(plan[i].body, isNot(plan[i - 1].body));
      }
      expect(plan.every((p) => p.channel == ReminderChannel.daily), isTrue);
    });

    test('reminder time of day is honoured', () {
      final plan = planDailyReminders(
        now: _now,
        minutesOfDay: 7 * 60 + 45,
        loggedToday: false,
      );
      expect(plan.first.at, DateTime(2026, 12, 11, 7, 45));
    });
  });

  group('loanAlertPlan', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<RecordRow> loan({
      required DateTime? due,
      RecordType type = RecordType.loanGiven,
      String? who = 'Ali',
      int amount = 500000,
      bool returned = false,
    }) async {
      final id = 'loan-$due-$who-$returned';
      await db.upsertRecord(
        RecordsCompanion.insert(
          id: Value(id),
          amountMinor: amount,
          type: type,
          occurredAt: DateTime(2026, 11, 1),
          counterparty: Value(who),
          expectedReturnAt: Value(due),
          returned: Value(returned),
        ),
      );
      return (db.select(db.records)..where((r) => r.id.equals(id))).getSingle();
    }

    test('3 days before, due day, then 7 daily overdue alerts', () async {
      final l = await loan(due: DateTime(2026, 12, 20));
      final a = loanAlertPlan(l, _now);
      expect(a.length, 9);
      expect(a.first.at, DateTime(2026, 12, 17, 9));
      expect(a.first.daysFromDue, -3);
      expect(a[1].at, DateTime(2026, 12, 20, 9));
      expect(a.last.at, DateTime(2026, 12, 27, 9));
      expect(a.last.daysFromDue, 7);
    });

    test('past alerts are dropped; overdue is capped at 7 days', () async {
      final l = await loan(due: DateTime(2026, 12, 8));
      // 8 Dec: -3 (5 Dec) and due (8 Dec) have passed, +1 (9th) too, so the
      // +2..+7 alerts (10th 9:00 is already past at 15:00) remain: 11th..15th.
      final a = loanAlertPlan(l, _now);
      expect(a.map((x) => x.daysFromDue), [3, 4, 5, 6, 7]);
      final long = await loan(due: DateTime(2026, 11, 1), who: 'Old');
      expect(loanAlertPlan(long, _now), isEmpty);
    });

    test('settled, undated and non-loan records plan nothing', () async {
      expect(
        loanAlertPlan(
          await loan(due: DateTime(2026, 12, 20), returned: true),
          _now,
        ),
        isEmpty,
      );
      expect(
        loanAlertPlan(await loan(due: null, who: 'Nodate'), _now),
        isEmpty,
      );
      final exp = await loan(
        due: DateTime(2026, 12, 20),
        type: RecordType.expense,
        who: 'Shop',
      );
      expect(loanAlertPlan(exp, _now), isEmpty);
    });

    test('ids are stable and distinct per slot', () {
      expect(loanNotificationId('x', 0), loanNotificationId('x', 0));
      expect(loanNotificationId('x', 0), isNot(loanNotificationId('x', 1)));
      expect(loanNotificationId('x', 3), greaterThanOrEqualTo(kLoanIdBase));
    });

    test('colliding loan hashes get distinct ids, deterministically', () async {
      // Find two ids that hash to the same bucket.
      final seen = <int, String>{};
      String? a, b;
      for (var i = 0; b == null; i++) {
        final id = 'c$i';
        final prev = seen[loanNotificationId(id, 0)];
        if (prev != null) {
          a = prev;
          b = id;
        } else {
          seen[loanNotificationId(id, 0)] = id;
        }
      }
      for (final id in [a!, b]) {
        await db.upsertRecord(
          RecordsCompanion.insert(
            id: Value(id),
            amountMinor: 1000,
            type: RecordType.loanGiven,
            occurredAt: DateTime(2026, 11, 1),
            counterparty: Value(id),
            expectedReturnAt: Value(DateTime(2026, 12, 20)),
          ),
        );
      }
      final ledger = await db.watchPeopleLedger().first;
      List<PlannedNotification> plan(List<LoanLedgerEntry> l) => planLoanAlerts(
        loans: l,
        now: _now,
        currency: currencyByCode('INR'),
        hideAmounts: false,
      );
      final out = plan(ledger.loans);
      expect(out.length, 18); // 9 alerts each, none dropped
      expect(out.map((n) => n.id).toSet().length, 18);
      final rev = plan(ledger.loans.reversed.toList());
      expect(rev.map((n) => n.id).toSet(), out.map((n) => n.id).toSet());
    });

    test('text: amount shown, then removed when amounts are hidden', () async {
      await loan(due: DateTime(2026, 12, 13));
      final ledger = await db.watchPeopleLedger().first;
      final inr = currencyByCode('INR');
      final shown = planLoanAlerts(
        loans: ledger.loans,
        now: _now,
        currency: inr,
        hideAmounts: false,
      );
      final hidden = planLoanAlerts(
        loans: ledger.loans,
        now: _now,
        currency: inr,
        hideAmounts: true,
      );
      expect(shown.length, hidden.length);
      expect(shown.first.body, contains('Ali'));
      expect(shown.first.body, contains('5,000'));
      for (final n in hidden) {
        expect(n.body, contains('Ali'));
        // Day counts ("1 day ago") are fine; money is not.
        expect(
          RegExp(r'\d{2,}|,\d|₹').hasMatch(n.body),
          isFalse,
          reason: n.body,
        );
      }
    });

    test('a loan fully repaid by instalments plans nothing', () async {
      final l = await loan(due: DateTime(2026, 12, 20), amount: 1000);
      await db.addLoanPayment(
        loanId: l.id,
        amountMinor: 1000,
        paidAt: DateTime(2026, 12, 1),
      );
      final ledger = await db.watchPeopleLedger().first;
      expect(
        planLoanAlerts(
          loans: ledger.loans,
          now: _now,
          currency: currencyByCode('INR'),
          hideAmounts: false,
        ),
        isEmpty,
      );
    });
  });

  group('hasRecordCreatedSince', () {
    test('ignores group mirrors made by a sync pull', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final start = DateTime.now().subtract(const Duration(days: 1));
      await db.upsertRecord(
        RecordsCompanion.insert(
          id: const Value('m1'),
          amountMinor: 500,
          type: RecordType.expense,
          occurredAt: DateTime.now(),
          groupExpenseId: const Value('ge1'),
        ),
      );
      expect(await db.hasRecordCreatedSince(start), isFalse);
      await db.upsertRecord(
        RecordsCompanion.insert(
          id: const Value('r1'),
          amountMinor: 500,
          type: RecordType.expense,
          occurredAt: DateTime.now(),
        ),
      );
      expect(await db.hasRecordCreatedSince(start), isTrue);
    });
  });

  group('coordinator', () {
    late AppDatabase db;
    late FakeScheduler sched;
    late FakeWidgetBridge widget;
    setUp(() {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      sched = FakeScheduler();
      widget = FakeWidgetBridge();
    });
    tearDown(() => db.close());

    ProviderContainer make({
      ReminderPrefs prefs = const ReminderPrefs(
        dailyEnabled: true,
        minutesOfDay: 20 * 60,
        loanAlerts: true,
        promptDismissed: true,
        widgetBalance: false,
      ),
      bool hidden = false,
    }) {
      final c = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          currencyProvider.overrideWith(_Currency.new),
          balanceHiddenProvider.overrideWith(() => _Hidden(hidden)),
          reminderPrefsProvider.overrideWith(() => _Prefs(prefs)),
          reminderSchedulerProvider.overrideWithValue(sched),
          widgetBridgeProvider.overrideWithValue(widget),
          clockProvider.overrideWithValue(() => _now),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    Future<void> addLoan(String id, DateTime due) => db.upsertRecord(
      RecordsCompanion.insert(
        id: Value(id),
        amountMinor: 250000,
        type: RecordType.loanTaken,
        occurredAt: DateTime(2026, 11, 1),
        counterparty: const Value('Sara'),
        expectedReturnAt: Value(due),
      ),
    );

    test('Loans switched off: no loan alerts; toggling reschedules', () async {
      SharedPreferences.setMockInitialValues({});
      await addLoan('l1', DateTime(2026, 12, 20));
      final c = make();
      c.read(reminderAutoSyncProvider);
      await c.read(reminderCoordinatorProvider).reschedule();
      expect(
        sched.plan.where((n) => n.channel == ReminderChannel.loans),
        isNotEmpty,
      );
      await c.read(featuresProvider.notifier).set(AppFeature.loans, false);
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      expect(
        sched.plan.where((n) => n.channel == ReminderChannel.loans),
        isEmpty,
      );
      expect(
        sched.plan.where((n) => n.channel == ReminderChannel.daily),
        isNotEmpty,
      );
    });

    test(
      'daily plus loan alerts are scheduled, settling cancels the loan',
      () async {
        await addLoan('l1', DateTime(2026, 12, 20));
        final c = make();
        await c.read(reminderCoordinatorProvider).reschedule();
        expect(
          sched.plan.where((n) => n.channel == ReminderChannel.daily).length,
          14,
        );
        expect(
          sched.plan.where((n) => n.channel == ReminderChannel.loans).length,
          9,
        );

        await db.markLoanReturned('l1', returned: true);
        await c.read(reminderCoordinatorProvider).reschedule();
        expect(
          sched.plan.where((n) => n.channel == ReminderChannel.loans),
          isEmpty,
        );
      },
    );

    test('deleting a loan cancels its alerts', () async {
      await addLoan('l1', DateTime(2026, 12, 20));
      final c = make();
      await c.read(reminderCoordinatorProvider).reschedule();
      expect(sched.plan.any((n) => n.channel == ReminderChannel.loans), isTrue);
      await db.deleteRecord('l1');
      await c.read(reminderCoordinatorProvider).reschedule();
      expect(
        sched.plan.any((n) => n.channel == ReminderChannel.loans),
        isFalse,
      );
    });

    test('a record created today skips only today', () async {
      final c = make();
      // The planner's "today" is the pinned clock, so stamp a record with it.
      await db.upsertRecord(
        RecordsCompanion.insert(
          amountMinor: 100,
          type: RecordType.expense,
          occurredAt: _now,
          createdAt: Value(DateTime(2026, 12, 10, 9)),
        ),
      );
      // 15:00 is before 20:00, so today would have been scheduled.
      await c.read(reminderCoordinatorProvider).reschedule();
      final days = sched.plan.map((n) => n.at.day).toList();
      expect(days.contains(10), isFalse);
      expect(days.first, 11);
      expect(sched.plan.length, 14);
    });

    test('no permission: nothing scheduled', () async {
      sched.allowed = false;
      final c = make();
      await c.read(reminderCoordinatorProvider).reschedule();
      expect(sched.plan, isEmpty);
      expect(sched.cancelAllCalls, 1);
    });

    test('everything off: schedule is cleared', () async {
      final c = make(prefs: ReminderPrefs.defaults.copyWith(loanAlerts: false));
      await c.read(reminderCoordinatorProvider).reschedule();
      expect(sched.plan, isEmpty);
      expect(sched.cancelAllCalls, 1);
    });

    test('Hide amounts leaves no amount in any notification', () async {
      await addLoan('l1', DateTime(2026, 12, 12));
      final c = make(hidden: true);
      await c.read(reminderCoordinatorProvider).reschedule();
      expect(sched.plan, isNotEmpty);
      for (final n in sched.plan) {
        expect(
          RegExp(r'\d{2,}|,\d|₹').hasMatch('${n.title} ${n.body}'),
          isFalse,
          reason: n.body,
        );
      }
    });

    test(
      'start(): launch taps from a notification or a widget are requested',
      () async {
        sched.launch = NotificationRoute.addIncome;
        final c = make();
        await c.read(reminderCoordinatorProvider).start();
        expect(
          c.read(pendingNotificationRouteProvider),
          NotificationRoute.addIncome,
        );

        c.read(pendingNotificationRouteProvider.notifier).state = null;
        sched.ctrl.add(NotificationRoute.addExpense);
        await Future<void>.delayed(Duration.zero);
        expect(
          c.read(pendingNotificationRouteProvider),
          NotificationRoute.addExpense,
        );

        widget.ctrl.add(NotificationRoute.addIncome);
        await Future<void>.delayed(Duration.zero);
        expect(
          c.read(pendingNotificationRouteProvider),
          NotificationRoute.addIncome,
        );
      },
    );

    test('balance widget: mask unless opted in and amounts visible', () async {
      await db.upsertRecord(
        RecordsCompanion.insert(
          amountMinor: 123400,
          type: RecordType.income,
          occurredAt: _now,
        ),
      );
      var c = make();
      await c.read(reminderCoordinatorProvider).pushWidget();
      expect(widget.last!.value, BalanceWidgetText.mask);

      c = make(prefs: ReminderPrefs.defaults.copyWith(widgetBalance: true));
      await c.read(reminderCoordinatorProvider).pushWidget();
      expect(widget.last!.value, contains('1,234'));

      c = make(
        prefs: ReminderPrefs.defaults.copyWith(widgetBalance: true),
        hidden: true,
      );
      await c.read(reminderCoordinatorProvider).pushWidget();
      expect(widget.last!.value, BalanceWidgetText.mask);
      expect(widget.last!.caption, 'Amounts hidden');
    });

    test('permission denied reports denied', () async {
      sched.grant = false;
      final c = make();
      expect(
        await c.read(reminderCoordinatorProvider).requestPermission(),
        PermissionOutcome.denied,
      );
    });
  });

  group('routes', () {
    test('notification actions and payloads', () {
      expect(
        routeFromNotification('add_expense', null),
        NotificationRoute.addExpense,
      );
      expect(
        routeFromNotification('add_income', 'daily'),
        NotificationRoute.addIncome,
      );
      expect(routeFromNotification(null, 'loans'), NotificationRoute.loans);
      expect(routeFromNotification(null, null), isNull);
    });

    test('widget deep links', () {
      expect(
        routeFromWidgetUri(Uri.parse('xpense://add/expense')),
        NotificationRoute.addExpense,
      );
      expect(
        routeFromWidgetUri(Uri.parse('xpense://add/income')),
        NotificationRoute.addIncome,
      );
      expect(routeFromWidgetUri(Uri.parse('xpense://home')), isNull);
      expect(routeFromWidgetUri(Uri.parse('https://add/expense')), isNull);
      expect(routeFromWidgetUri(null), isNull);
    });
  });

  group('settings wiring', () {
    test('defaults: daily off until granted, 20:00, loan alerts on', () {
      const d = ReminderPrefs.defaults;
      expect(d.dailyEnabled, isFalse);
      expect(d.minutesOfDay, 20 * 60);
      expect(d.loanAlerts, isTrue);
      expect(d.widgetBalance, isFalse);
      expect(d.promptDismissed, isFalse);
    });

    test('repo round-trips; notifier persists each change', () async {
      SharedPreferences.setMockInitialValues({});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(reminderPrefsProvider.notifier);
      await n.setDaily(true);
      await n.setMinutes(7 * 60 + 30);
      await n.setLoanAlerts(false);
      await n.setWidgetBalance(true);
      await n.dismissPrompt();
      final read = await ReminderPrefsRepo().read();
      expect(read, c.read(reminderPrefsProvider));
      expect(read.dailyEnabled, isTrue);
      expect(read.minutesOfDay, 450);
      expect(read.loanAlerts, isFalse);
      expect(read.widgetBalance, isTrue);
      expect(read.promptDismissed, isTrue);
    });

    test(
      'acceptPrompt turns on daily and loan alerts and retires the card',
      () async {
        SharedPreferences.setMockInitialValues({});
        final c = ProviderContainer();
        addTearDown(c.dispose);
        await c.read(reminderPrefsProvider.notifier).acceptPrompt();
        final p = c.read(reminderPrefsProvider);
        expect(p.dailyEnabled && p.loanAlerts && p.promptDismissed, isTrue);
        expect(p.minutesOfDay, kDefaultReminderMinutes);
      },
    );

    test('backup block round-trips and tolerates junk', () {
      const p = ReminderPrefs(
        dailyEnabled: true,
        minutesOfDay: 8 * 60,
        loanAlerts: false,
        promptDismissed: true,
        widgetBalance: false,
      );
      expect(ReminderPrefs.defaults.mergedWith(p.toJson()), p);
      final junk = ReminderPrefs.defaults.mergedWith({
        'daily': 'yes',
        'minutes': 99999,
        'loans': null,
      });
      expect(junk, ReminderPrefs.defaults);
    });

    test('a backup never restores the widget balance as on', () {
      final on = ReminderPrefs.defaults.mergedWith({'widgetBalance': true});
      expect(on.widgetBalance, isFalse);
      final off = ReminderPrefs.defaults
          .copyWith(widgetBalance: true)
          .mergedWith({'widgetBalance': false});
      expect(off.widgetBalance, isFalse);
    });

    test('restore applies a backup block through the notifier', () async {
      SharedPreferences.setMockInitialValues({});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await c.read(reminderPrefsProvider.notifier).restore({
        'daily': true,
        'minutes': 600,
        'loans': true,
        'widgetBalance': true,
      });
      final p = c.read(reminderPrefsProvider);
      expect(p.dailyEnabled, isTrue);
      expect(p.minutesOfDay, 600);
      expect((await ReminderPrefsRepo().read()).minutesOfDay, 600);
    });
  });
}
