/// Pure planners for local notifications. No plugin, no providers: the
/// scheduler turns these lists into alarms, and tests pin `now`.
library;

import '../../../core/currency.dart';
import '../../../data/database.dart';
import '../../../data/people.dart';
import '../../../data/screen_common.dart';
import 'notification_route.dart';
import 'reminder_copy.dart';

enum ReminderChannel { daily, loans }

/// Notification ids. Daily reminders use [kDailyIdBase] + 0..[kDailyWindow];
/// loan alerts live at [kLoanIdBase] and above, so the scheduler can clear
/// either range without touching the other.
const kDailyIdBase = 1000;
const kDailyWindow = 14;
const kLoanIdBase = 2000000;

/// Loan alerts fire at 09:00 local.
const kLoanAlertHour = 9;

/// Days before the due date of the first alert, and the overdue cap.
const kLoanLeadDays = 3;
const kLoanOverdueCap = 7;

class PlannedNotification {
  const PlannedNotification({
    required this.id,
    required this.at,
    required this.channel,
    required this.title,
    required this.body,
    this.payload,
  });

  final int id;

  /// Local wall-clock time to fire.
  final DateTime at;
  final ReminderChannel channel;
  final String title;
  final String body;
  final String? payload;

  @override
  bool operator ==(Object other) =>
      other is PlannedNotification &&
      other.id == id &&
      other.at == at &&
      other.channel == channel &&
      other.title == title &&
      other.body == body &&
      other.payload == payload;

  @override
  int get hashCode => Object.hash(id, at, channel, title, body, payload);

  @override
  String toString() => 'PlannedNotification(#$id $at $channel "$body")';
}

// ── Daily reminder ──────────────────────────────────────────────────────────

/// The next [kDailyWindow] reminders at [minutesOfDay], starting today if that
/// time is still ahead of [now].
///
/// [loggedToday] means a record has already been created today. Today's
/// reminder is then skipped; the next days are unaffected. Opening the app and
/// logging reschedules, which is what makes "skip a day I already logged"
/// work without a background task.
List<PlannedNotification> planDailyReminders({
  required DateTime now,
  required int minutesOfDay,
  required bool loggedToday,
}) {
  final out = <PlannedNotification>[];
  final h = minutesOfDay ~/ 60;
  final m = minutesOfDay % 60;
  final today = dayOf(now);
  for (var i = 0; out.length < kDailyWindow && i <= kDailyWindow; i++) {
    final at = DateTime(today.year, today.month, today.day + i, h, m);
    if (!at.isAfter(now)) continue;
    if (i == 0 && loggedToday) continue;
    out.add(
      PlannedNotification(
        id: kDailyIdBase + out.length,
        at: at,
        channel: ReminderChannel.daily,
        title: kReminderTitle,
        body: reminderLineFor(at),
      ),
    );
  }
  return out;
}

// ── Loan alerts ─────────────────────────────────────────────────────────────

/// Which alert in a loan's sequence. [slot] is stable and feeds the id:
/// 0 = three days before, 1 = the due day, 2..8 = one to seven days overdue.
class LoanAlert {
  const LoanAlert({
    required this.slot,
    required this.at,
    required this.daysFromDue,
  });
  final int slot;
  final DateTime at;

  /// Negative before the due day, 0 on it, positive when overdue.
  final int daysFromDue;

  @override
  bool operator ==(Object other) =>
      other is LoanAlert &&
      other.slot == slot &&
      other.at == at &&
      other.daysFromDue == daysFromDue;

  @override
  int get hashCode => Object.hash(slot, at, daysFromDue);

  @override
  String toString() => 'LoanAlert(slot $slot, $at, ${daysFromDue}d)';
}

/// The alerts still to come for one loan: 3 days before, on the due day, then
/// daily while overdue for at most [kLoanOverdueCap] days. Alerts already in
/// the past are dropped.
///
/// Empty for a settled loan, a loan without a due date, and anything that is
/// not a loan. Whether instalments have fully repaid it is the caller's call
/// (it filters on `LoanLedgerEntry.isOpen`).
List<LoanAlert> loanAlertPlan(RecordRow loan, DateTime now) {
  final due = loan.expectedReturnAt;
  final isLoan =
      loan.type == RecordType.loanGiven || loan.type == RecordType.loanTaken;
  if (!isLoan || loan.returned || due == null) return const [];
  DateTime at(int deltaDays) =>
      DateTime(due.year, due.month, due.day + deltaDays, kLoanAlertHour);
  final all = <LoanAlert>[
    LoanAlert(slot: 0, at: at(-kLoanLeadDays), daysFromDue: -kLoanLeadDays),
    LoanAlert(slot: 1, at: at(0), daysFromDue: 0),
    for (var d = 1; d <= kLoanOverdueCap; d++)
      LoanAlert(slot: 1 + d, at: at(d), daysFromDue: d),
  ];
  return [
    for (final a in all)
      if (a.at.isAfter(now)) a,
  ];
}

/// A stable 32-bit FNV-1a of [s]. `String.hashCode` is not stable across runs.
int _fnv(String s) {
  var h = 0x811c9dc5;
  for (final u in s.codeUnits) {
    h = ((h ^ u) * 0x01000193) & 0xffffffff;
  }
  return h;
}

const _kLoanBuckets = 100000;

/// The id of [slot] for [loanId]. [probe] shifts the loan to the next bucket
/// when its hashed one is taken by another loan (see [planLoanAlerts]).
int loanNotificationId(String loanId, int slot, {int probe = 0}) =>
    kLoanIdBase + ((_fnv(loanId) + probe) % _kLoanBuckets) * 16 + slot;

String _daysPhrase(int n) => n == 1 ? '1 day' : '$n days';

/// The notifications for every open loan with a due date. [hideAmounts]
/// (the "Hide amounts" setting) removes the amount from the text entirely.
List<PlannedNotification> planLoanAlerts({
  required List<LoanLedgerEntry> loans,
  required DateTime now,
  required CurrencyOption currency,
  required bool hideAmounts,
}) {
  final out = <PlannedNotification>[];
  // Two loans can hash to one bucket. Each loan claims the first free bucket
  // at or after its own, walking loans in id order so the result depends only
  // on the set of loans.
  final probes = <String, int>{};
  final taken = <int>{};
  final ordered = [...loans]..sort((a, b) => a.loan.id.compareTo(b.loan.id));
  for (final e in ordered) {
    if (!e.isOpen || probes.containsKey(e.loan.id)) continue;
    if (loanAlertPlan(e.loan, now).isEmpty) continue;
    var probe = 0;
    while (probe < _kLoanBuckets &&
        !taken.add(loanNotificationId(e.loan.id, 0, probe: probe))) {
      probe++;
    }
    probes[e.loan.id] = probe;
  }
  for (final e in loans) {
    final probe = probes[e.loan.id];
    if (probe == null) continue;
    for (final a in loanAlertPlan(e.loan, now)) {
      final id = loanNotificationId(e.loan.id, a.slot, probe: probe);
      out.add(
        PlannedNotification(
          id: id,
          at: a.at,
          channel: ReminderChannel.loans,
          title: _loanTitle(a.daysFromDue),
          body: loanAlertBody(
            entry: e,
            daysFromDue: a.daysFromDue,
            currency: currency,
            hideAmounts: hideAmounts,
          ),
          payload: kPayloadLoans,
        ),
      );
    }
  }
  out.sort((x, y) => x.at.compareTo(y.at));
  return out;
}

String _loanTitle(int daysFromDue) => daysFromDue < 0
    ? 'A loan is coming due'
    : daysFromDue == 0
    ? 'A loan is due today'
    : 'A loan is past its date';

/// One line, plain words. The amount (outstanding, not principal) appears only
/// when amounts are not hidden.
String loanAlertBody({
  required LoanLedgerEntry entry,
  required int daysFromDue,
  required CurrencyOption currency,
  required bool hideAmounts,
}) {
  final lent = entry.direction == MoneyDirection.toYou;
  final name = entry.loan.counterparty?.trim();
  final who = (name == null || name.isEmpty) ? null : name;
  final amount = hideAmounts
      ? ''
      : ' (${formatMoney(entry.outstandingMinor, currency)} left)';
  final when = daysFromDue < 0
      ? 'in ${_daysPhrase(-daysFromDue)}'
      : daysFromDue == 0
      ? 'today'
      : '${_daysPhrase(daysFromDue)} ago';
  if (lent) {
    final subject = who ?? 'Someone you lent to';
    return daysFromDue > 0
        ? '$subject was due to repay you $when$amount.'
        : '$subject is due to repay you $when$amount.';
  }
  final target = who ?? 'a loan you took';
  return daysFromDue > 0
      ? 'Your repayment to $target was due $when$amount.'
      : 'Your repayment to $target is due $when$amount.';
}
