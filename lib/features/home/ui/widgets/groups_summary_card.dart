import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/currency.dart';
import '../../../../core/haptics.dart';
import '../../../../core/icons.dart';
import '../../../../core/motion.dart';
import '../../../../core/theme.dart';
import '../../../../core/widgets/icon_badge.dart';
import '../../../../data/providers.dart';
import '../../../../data/settings_repo.dart';
import '../../../../shell/home_shell.dart';
import '../../../account/data/account_providers.dart';
import '../../../groups/data/group_providers.dart';

/// Your overall position across groups. Content, not chrome: standard card
/// surface, no glass.
///
/// Hidden when Supabase is off, when signed out, and when there are no groups.
/// Reads the two figures through `.select`, so it rebuilds alone when only
/// they change. Groups in other currencies get their own line and are never
/// added into the app-currency figures.
///
/// Owns its own bottom gap so a hidden card leaves no hole in the list.
class GroupsSummaryCard extends ConsumerWidget {
  const GroupsSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(supabaseEnabledProvider) &&
        ref.watch(isSignedInProvider) &&
        ref.watch(
            groupsProvider.select((g) => g.valueOrNull?.isNotEmpty ?? false));

    return XSwitcher(
      child: visible
          ? const Padding(
              key: ValueKey('groups-card'),
              padding: EdgeInsets.only(bottom: AppSpacing.lg),
              child: _Card(),
            )
          : const SizedBox.shrink(key: ValueKey('groups-card-none')),
    );
  }
}

class _Card extends ConsumerWidget {
  const _Card();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final currency = ref.watch(currencyProvider);
    final owed = ref.watch(dashboardStatsProvider
        .select((s) => s.valueOrNull?.groupOwedToYou ?? 0));
    final owe = ref.watch(
        dashboardStatsProvider.select((s) => s.valueOrNull?.groupYouOwe ?? 0));
    final foreign = ref.watch(foreignGroupPositionsProvider);

    Widget line(IconData icon, Color color, String text) => Padding(
          padding: const EdgeInsets.only(top: AppSpacing.xs),
          child: Row(
            children: [
              Icon(icon, size: AppIconSize.xs, color: color),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text(text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.small
                        .copyWith(color: color, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        );

    return PressScale(
      scale: AppMotion.pressCard,
      onTap: () {
        AppHaptics.light();
        ref.read(shellNavProvider.notifier).goToTab(ShellTab.groups);
      },
      child: Semantics(
        button: true,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: p.bgCard,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: p.separator),
          ),
          child: Row(
            children: [
              const IconBadge(AppIcons.groups),
              const SizedBox(width: AppSpacing.cozy),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Groups',
                        style: AppTextStyles.caption
                            .copyWith(color: p.labelSecondary)),
                    if (owed == 0 && owe == 0 && foreign.isEmpty)
                      line(AppIcons.checkCircleOutline, p.labelSecondary,
                          'Settled up'),
                    if (owed > 0)
                      line(AppIcons.owedToYou, p.accentContent,
                          "You're owed ${formatMoney(owed, currency)}"),
                    if (owe > 0)
                      line(AppIcons.youOwe, p.dangerContent,
                          'You owe ${formatMoney(owe, currency)}'),
                    for (final e in foreign.entries) ...[
                      if (e.value.owed > 0)
                        line(AppIcons.owedToYou, p.accentContent,
                            "You're owed ${formatMoney(e.value.owed, currencyByCode(e.key))}"),
                      if (e.value.owe > 0)
                        line(AppIcons.youOwe, p.dangerContent,
                            'You owe ${formatMoney(e.value.owe, currencyByCode(e.key))}'),
                    ],
                  ],
                ),
              ),
              Icon(AppIcons.chevron, color: p.placeholder),
            ],
          ),
        ),
      ),
    );
  }
}
