import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kDaily = 'reminder_daily_enabled';
const _kMinutes = 'reminder_minutes';
const _kLoanAlerts = 'reminder_loan_alerts';
const _kPromptDismissed = 'reminder_prompt_dismissed';
const _kWidgetBalance = 'widget_balance_enabled';

/// Default reminder time, 20:00, as minutes after local midnight.
const kDefaultReminderMinutes = 20 * 60;

/// Persisted reminder settings. Nothing here is a permission: whether the OS
/// lets us notify is asked of the scheduler at schedule time.
class ReminderPrefs {
  const ReminderPrefs({
    required this.dailyEnabled,
    required this.minutesOfDay,
    required this.loanAlerts,
    required this.promptDismissed,
    required this.widgetBalance,
  });

  /// Off until the user turns it on (Home card or Settings) and grants the
  /// notification permission.
  final bool dailyEnabled;
  final int minutesOfDay;

  /// Wanted, but only effective once the OS permission is granted.
  final bool loanAlerts;

  /// The one-time Home card has been answered or dismissed.
  final bool promptDismissed;

  /// Show the balance on the balance widget. Off by default: a home screen is
  /// visible without unlocking.
  final bool widgetBalance;

  static const defaults = ReminderPrefs(
    dailyEnabled: false,
    minutesOfDay: kDefaultReminderMinutes,
    loanAlerts: true,
    promptDismissed: false,
    widgetBalance: false,
  );

  bool get anyScheduled => dailyEnabled || loanAlerts;

  ReminderPrefs copyWith({
    bool? dailyEnabled,
    int? minutesOfDay,
    bool? loanAlerts,
    bool? promptDismissed,
    bool? widgetBalance,
  }) => ReminderPrefs(
    dailyEnabled: dailyEnabled ?? this.dailyEnabled,
    minutesOfDay: minutesOfDay ?? this.minutesOfDay,
    loanAlerts: loanAlerts ?? this.loanAlerts,
    promptDismissed: promptDismissed ?? this.promptDismissed,
    widgetBalance: widgetBalance ?? this.widgetBalance,
  );

  /// For the Drive backup's settings block.
  Map<String, dynamic> toJson() => {
    'daily': dailyEnabled,
    'minutes': minutesOfDay,
    'loans': loanAlerts,
    'promptDismissed': promptDismissed,
    'widgetBalance': widgetBalance,
  };

  /// Tolerant of missing or mistyped keys (older or newer backups).
  ReminderPrefs mergedWith(Map<String, dynamic> json) {
    final m = json['minutes'];
    return copyWith(
      dailyEnabled: json['daily'] is bool ? json['daily'] as bool : null,
      minutesOfDay: m is int && m >= 0 && m < 24 * 60 ? m : null,
      loanAlerts: json['loans'] is bool ? json['loans'] as bool : null,
      promptDismissed: json['promptDismissed'] is bool
          ? json['promptDismissed'] as bool
          : null,
      // Never restored as on: the widget shows the balance on a lock screen,
      // so each device opts in itself (the default stays off). A backup that
      // says off still turns it off.
      widgetBalance: json['widgetBalance'] == false ? false : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReminderPrefs &&
      other.dailyEnabled == dailyEnabled &&
      other.minutesOfDay == minutesOfDay &&
      other.loanAlerts == loanAlerts &&
      other.promptDismissed == promptDismissed &&
      other.widgetBalance == widgetBalance;

  @override
  int get hashCode => Object.hash(
    dailyEnabled,
    minutesOfDay,
    loanAlerts,
    promptDismissed,
    widgetBalance,
  );
}

class ReminderPrefsRepo {
  Future<ReminderPrefs> read() async {
    final p = await SharedPreferences.getInstance();
    const d = ReminderPrefs.defaults;
    return ReminderPrefs(
      dailyEnabled: p.getBool(_kDaily) ?? d.dailyEnabled,
      minutesOfDay: p.getInt(_kMinutes) ?? d.minutesOfDay,
      loanAlerts: p.getBool(_kLoanAlerts) ?? d.loanAlerts,
      promptDismissed: p.getBool(_kPromptDismissed) ?? d.promptDismissed,
      widgetBalance: p.getBool(_kWidgetBalance) ?? d.widgetBalance,
    );
  }

  Future<void> write(ReminderPrefs v) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kDaily, v.dailyEnabled);
    await p.setInt(_kMinutes, v.minutesOfDay);
    await p.setBool(_kLoanAlerts, v.loanAlerts);
    await p.setBool(_kPromptDismissed, v.promptDismissed);
    await p.setBool(_kWidgetBalance, v.widgetBalance);
  }
}

final reminderPrefsRepoProvider = Provider<ReminderPrefsRepo>(
  (_) => ReminderPrefsRepo(),
);

class ReminderPrefsNotifier extends Notifier<ReminderPrefs> {
  @override
  ReminderPrefs build() => ReminderPrefs.defaults; // overridden in main()

  Future<void> _set(ReminderPrefs next) async {
    if (next == state) return;
    state = next;
    await ref.read(reminderPrefsRepoProvider).write(next);
  }

  Future<void> setDaily(bool on) => _set(state.copyWith(dailyEnabled: on));
  Future<void> setMinutes(int m) => _set(state.copyWith(minutesOfDay: m));
  Future<void> setLoanAlerts(bool on) => _set(state.copyWith(loanAlerts: on));
  Future<void> setWidgetBalance(bool on) =>
      _set(state.copyWith(widgetBalance: on));
  Future<void> dismissPrompt() => _set(state.copyWith(promptDismissed: true));

  /// The Home card's "Turn on": daily reminder and loan alerts together.
  Future<void> acceptPrompt() => _set(
    state.copyWith(dailyEnabled: true, loanAlerts: true, promptDismissed: true),
  );

  /// A restored backup's block (see [ReminderPrefs.toJson]).
  Future<void> restore(Map<String, dynamic> json) =>
      _set(state.mergedWith(json));
}

final reminderPrefsProvider =
    NotifierProvider<ReminderPrefsNotifier, ReminderPrefs>(
      ReminderPrefsNotifier.new,
    );
