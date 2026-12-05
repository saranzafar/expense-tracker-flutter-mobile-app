import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme.dart';
import '../../data/backup_prefs.dart';
import '../../data/google_auth.dart';
import '../../../../core/icons.dart';
import '../../../../core/routes.dart';
import '../../../settings/ui/settings_page.dart';

class ProfileChip extends ConsumerWidget {
  const ProfileChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(googleAuthProvider);
    final prefs = ref.watch(backupPrefsProvider);

    final isFresh =
        prefs.lastBackupAt != null &&
        DateTime.now().difference(prefs.lastBackupAt!) <
            const Duration(hours: 24);
    final showDot = prefs.enabled && account != null && isFresh;

    return Semantics(
      button: true,
      label: 'Settings and account',
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          // r3: Settings has left the dock in every build and lives behind
          // this avatar (brief §5).
          onTap: () => AppRoute.push<void>(context, const SettingsPage()),
          child: SizedBox.square(
            dimension: AppSpacing.tapTarget,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  height: 36,
                  width: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.palette.avatarFill,
                    border: Border.all(
                        color: context.palette.hairline, width: 0.5),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _AvatarInner(account: account),
                ),
                if (showDot)
                  Positioned(
                    right: AppSpacing.xxs,
                    bottom: AppSpacing.xxs,
                    child: Container(
                      height: 10,
                      width: 10,
                      decoration: BoxDecoration(
                        color: context.palette.label,
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: context.palette.canvas, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AvatarInner extends StatelessWidget {
  const _AvatarInner({required this.account});
  final dynamic account;

  @override
  Widget build(BuildContext context) {
    final photo = account?.photoUrl as String?;
    if (account == null) {
      return Center(
        child: Icon(
          AppIcons.personOff,
          size: AppIconSize.dense,
          color: context.ink,
        ),
      );
    }
    if (photo == null || photo.isEmpty) {
      final initials = _initialsOf(
        account?.displayName as String? ?? account?.email as String? ?? '?',
      );
      return Container(
        color: context.palette.avatarFill,
        alignment: Alignment.center,
        child: Text(
          initials,
          style: AppTextStyles.metric.copyWith(
            color: context.palette.label,
          ),
        ),
      );
    }
    return Image.network(
      photo,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Container(
        color: context.palette.fill,
        alignment: Alignment.center,
        child: Icon(
          AppIcons.person,
          size: AppIconSize.dense,
          color: context.ink,
        ),
      ),
    );
  }

  String _initialsOf(String s) {
    final parts = s.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}
