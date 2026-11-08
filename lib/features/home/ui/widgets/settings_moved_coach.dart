import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/haptics.dart';
import '../../../../core/icons.dart';
import '../../../../core/motion.dart';
import '../../../../core/theme.dart';
import '../../../../data/onboarding_repo.dart';
import '../../../account/data/account_providers.dart';

/// One-time hint under the Home header: Settings left the nav bar for the
/// avatar. Only when Groups is on (that is what moved it), and only until the
/// person dismisses it once.
class SettingsMovedCoach extends ConsumerWidget {
  const SettingsMovedCoach({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final show = ref.watch(supabaseEnabledProvider) &&
        ref.watch(settingsMovedSeenProvider.select((s) => s.valueOrNull == false));
    final p = context.palette;

    return XSwitcher(
      child: !show
          ? const SizedBox.shrink(key: ValueKey('coach-none'))
          : Padding(
              key: const ValueKey('coach'),
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: Container(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, AppSpacing.xs, AppSpacing.xs, AppSpacing.xs),
                decoration: BoxDecoration(
                  color: p.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadii.inner),
                ),
                child: Row(
                  children: [
                    Icon(AppIcons.settings,
                        size: AppIconSize.md, color: p.onAccentSoft),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Text(
                        'Settings moved here ↑ Tap your avatar.',
                        style: AppTextStyles.small
                            .copyWith(color: p.onAccentSoft),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: p.onAccentSoft,
                        minimumSize: const Size(0, AppSpacing.tapTarget),
                      ),
                      onPressed: () async {
                        AppHaptics.light();
                        await ref
                            .read(onboardingRepoProvider)
                            .markSettingsMovedSeen();
                        ref.invalidate(settingsMovedSeenProvider);
                      },
                      child: const Text('Got it'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
