/// The turn-on flows shared by the Home card and Settings, so the permission
/// is asked in exactly one way: when the user turns something on, never at
/// launch.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/icons.dart';
import '../../shared/island/island.dart';
import 'notification_providers.dart';
import 'reminder_prefs.dart';

const kNotificationsBlockedMessage =
    'Notifications are off for Xpense. Allow them in system settings.';

/// Whether the OS currently lets us notify. Re-read each time a screen that
/// shows it is built.
final notificationsAllowedProvider = FutureProvider.autoDispose<bool>(
  (ref) => ref.read(reminderSchedulerProvider).notificationsAllowed(),
);

class ReminderActions {
  ReminderActions(this._ref);
  final WidgetRef _ref;

  Future<bool> _permission() async {
    final ok =
        await _ref.read(reminderCoordinatorProvider).requestPermission() ==
        PermissionOutcome.granted;
    if (!ok) {
      _ref
          .read(islandProvider.notifier)
          .showInfo(AppIcons.info, kNotificationsBlockedMessage);
    }
    _ref.invalidate(notificationsAllowedProvider);
    return ok;
  }

  /// Home card "Turn on": daily reminder at 20:00 plus loan alerts. Either
  /// answer closes the card for good.
  Future<void> acceptPrompt() async {
    final notifier = _ref.read(reminderPrefsProvider.notifier);
    if (await _permission()) {
      await notifier.acceptPrompt();
    } else {
      await notifier.dismissPrompt();
    }
  }

  Future<void> setDaily(bool on) async {
    final notifier = _ref.read(reminderPrefsProvider.notifier);
    if (!on) return notifier.setDaily(false);
    if (await _permission()) await notifier.setDaily(true);
  }

  Future<void> setLoanAlerts(bool on) async {
    final notifier = _ref.read(reminderPrefsProvider.notifier);
    if (!on) return notifier.setLoanAlerts(false);
    if (await _permission()) await notifier.setLoanAlerts(true);
  }
}
