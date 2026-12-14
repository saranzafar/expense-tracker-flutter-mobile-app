import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../cat/ui/cat_perch.dart';
import '../../shared/category_glyph.dart';
import '../../shared/grouped_section.dart';
import '../data/reminder_actions.dart';
import '../data/reminder_prefs.dart';

/// Shown on Home until answered: a calm offer of one evening reminder. Either
/// button retires it for good. "Turn on" is the moment the notification
/// permission is requested.
class ReminderPromptCard extends ConsumerWidget {
  const ReminderPromptCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show = ref.watch(
      reminderPrefsProvider.select(
        (s) => !s.promptDismissed && !s.dailyEnabled,
      ),
    );
    if (!show) return const SizedBox.shrink();
    final p = context.palette;
    final time = TimeOfDay(
      hour: kDefaultReminderMinutes ~/ 60,
      minute: kDefaultReminderMinutes % 60,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      // The whole card holds text and buttons: the cat never sits on it.
      child: CatPerch.keepOut(
        child: Container(
          decoration: groupedCardDecoration(p),
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const CategoryGlyph(icon: AppIcons.notifications),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'A gentle daily reminder?',
                          style: AppTextStyles.rowTitle.copyWith(
                            color: p.label,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'One quiet nudge at ${time.format(context)} to note your day, '
                          'plus a heads-up before a loan is due. Change or stop it any time.',
                          style: AppTextStyles.rowDetail.copyWith(
                            color: p.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: p.labelSecondary,
                      textStyle: AppTextStyles.button,
                      minimumSize: const Size(0, AppSpacing.tapTarget),
                    ),
                    onPressed: () {
                      AppHaptics.selection();
                      ref.read(reminderPrefsProvider.notifier).dismissPrompt();
                    },
                    child: const Text('Not now'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: p.primary,
                      foregroundColor: p.onPrimary,
                      textStyle: AppTextStyles.button,
                      minimumSize: const Size(0, AppSpacing.tapTarget),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.xxl,
                      ),
                    ),
                    onPressed: () {
                      AppHaptics.light();
                      ReminderActions(ref).acceptPrompt();
                    },
                    child: const Text('Turn on'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
