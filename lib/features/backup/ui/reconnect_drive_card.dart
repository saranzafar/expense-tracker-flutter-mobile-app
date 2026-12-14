import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../cat/ui/cat_perch.dart';
import '../../shared/category_glyph.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../data/backup_prefs.dart';
import '../data/google_auth.dart';

/// Home card for a backup set up before 2.1: backup is on, but the Google
/// account was never remembered, so auto-backup cannot run. Shown only while
/// that is true, and it leaves only by reconnecting or turning backup off.
///
/// Nothing here runs at launch: Google is asked only from the "Reconnect" tap.
class ReconnectDriveCard extends ConsumerStatefulWidget {
  const ReconnectDriveCard({super.key});

  @override
  ConsumerState<ReconnectDriveCard> createState() => _ReconnectDriveCardState();
}

class _ReconnectDriveCardState extends ConsumerState<ReconnectDriveCard> {
  bool _busy = false;

  Future<void> _reconnect() async {
    if (_busy) return;
    AppHaptics.light();
    setState(() => _busy = true);
    final island = ref.read(islandProvider.notifier);
    try {
      final link = await ref.read(googleAuthProvider.notifier).connect();
      if (link != null) {
        island.showSaved('Google Drive connected', subtitle: link.email);
      }
    } on GoogleSignInFailure catch (e) {
      island.showError(AppIcons.errorOutline, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final show = ref.watch(
      backupPrefsProvider.select((p) => p.enabled && p.googleEmail == null),
    );
    if (!show) return const SizedBox.shrink();
    final p = context.palette;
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
                  const CategoryGlyph(icon: AppIcons.cloudSync),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Reconnect Google Drive',
                          style: AppTextStyles.rowTitle.copyWith(
                            color: p.label,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Automatic backup is paused until you reconnect once. '
                          'Your data on this phone is safe.',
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
                    onPressed: _busy
                        ? null
                        : () {
                            AppHaptics.selection();
                            ref.read(backupPrefsProvider.notifier).clearDrive();
                          },
                    child: const Text('Turn off backup'),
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
                    onPressed: _busy ? null : _reconnect,
                    child: const Text('Reconnect'),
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
