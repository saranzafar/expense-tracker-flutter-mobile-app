import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/features.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/grouped_section.dart';
import '../data/reminder_actions.dart';
import '../data/reminder_prefs.dart';

/// Settings → Reminders: the daily reminder (and its time), loan alerts, and
/// whether the balance widget may show the balance.
class RemindersSection extends ConsumerWidget {
  const RemindersSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(reminderPrefsProvider);
    final allowed = ref.watch(notificationsAllowedProvider).valueOrNull ?? true;
    final loansOn = ref.watch(
      featureAvailabilityProvider.select((f) => f.loans),
    );
    final actions = ReminderActions(ref);
    final p = context.palette;
    final time = TimeOfDay(
      hour: prefs.minutesOfDay ~/ 60,
      minute: prefs.minutesOfDay % 60,
    );

    final blocked =
        !allowed && (prefs.dailyEnabled || (loansOn && prefs.loanAlerts));

    Future<void> pickTime() async {
      final picked = await showTimePicker(context: context, initialTime: time);
      if (picked == null) return;
      await ref
          .read(reminderPrefsProvider.notifier)
          .setMinutes(picked.hour * 60 + picked.minute);
    }

    return GroupedSection(
      header: 'Reminders',
      footer: blocked
          ? kNotificationsBlockedMessage
          : 'Reminders stay on this phone. Nothing is sent anywhere.',
      children: [
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.notifications),
          title: 'Daily reminder',
          detail: prefs.dailyEnabled
              ? 'Every day at ${time.format(context)}'
              : 'Off',
          trailing: Switch(
            value: prefs.dailyEnabled,
            onChanged: (v) {
              AppHaptics.selection();
              actions.setDaily(v);
            },
          ),
          onTap: () {
            AppHaptics.selection();
            actions.setDaily(!prefs.dailyEnabled);
          },
        ),
        if (prefs.dailyEnabled)
          AppListRow(
            leading: const CategoryGlyph(icon: AppIcons.clock),
            title: 'Reminder time',
            detail: time.format(context),
            detailColor: p.labelSecondary,
            showChevron: true,
            onTap: pickTime,
          ),
        if (loansOn)
          AppListRow(
            leading: const CategoryGlyph(icon: AppIcons.loans),
            title: 'Loan alerts',
            detail: prefs.loanAlerts
                ? '3 days before, on the day, then daily while overdue'
                : 'Off',
            trailing: Switch(
              value: prefs.loanAlerts,
              onChanged: (v) {
                AppHaptics.selection();
                actions.setLoanAlerts(v);
              },
            ),
            onTap: () {
              AppHaptics.selection();
              actions.setLoanAlerts(!prefs.loanAlerts);
            },
          ),
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.wallet),
          title: 'Balance on widget',
          detail: prefs.widgetBalance
              ? 'Shown on the balance widget. Hidden while Hide amounts is on.'
              : 'Off. The balance widget shows dots.',
          trailing: Switch(
            value: prefs.widgetBalance,
            onChanged: (v) {
              AppHaptics.selection();
              ref.read(reminderPrefsProvider.notifier).setWidgetBalance(v);
            },
          ),
          onTap: () {
            AppHaptics.selection();
            ref
                .read(reminderPrefsProvider.notifier)
                .setWidgetBalance(!prefs.widgetBalance);
          },
        ),
      ],
    );
  }
}
