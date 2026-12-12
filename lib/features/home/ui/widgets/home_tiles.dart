import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/currency.dart';
import '../../../../core/haptics.dart';
import '../../../../core/icons.dart';
import '../../../../core/theme.dart';
import '../../../../core/widgets/rolling_money.dart' show kHiddenAmountMask;
import '../../../../data/features.dart';
import '../../../../data/insights.dart';
import '../../../../data/providers.dart';
import '../../../../data/screen_common.dart';
import '../../../../data/settings_repo.dart';
import '../../../account/data/account_providers.dart';
import '../../../groups/data/group_providers.dart';
import '../../../shared/grouped_section.dart'
    show groupedCardDecoration, kHairlineWidth;
import '../../../cat/data/cat_emotions.dart' show CatPerchKind;
import '../../../cat/data/cat_world.dart' show CatPlacement;
import '../../../cat/ui/cat_perch.dart';
import '../../../shared/stat_tile.dart';
import '../../data/home_providers.dart';
import '../home_nav.dart';

/// Short money for a tile where two figures share one line: "93k", "1.2M",
/// "450". Integer maths on minor units; the currency symbol is left out
/// because the hero already names the currency.
String compactMoney(int minor) {
  final units = minor.abs() ~/ 100;
  String scaled(int div, String suffix) {
    final tenths = (units * 10 + div ~/ 2) ~/ div;
    if (tenths < 100) {
      final whole = tenths ~/ 10, frac = tenths % 10;
      return frac == 0 ? '$whole$suffix' : '$whole.$frac$suffix';
    }
    return '${(units + div ~/ 2) ~/ div}$suffix';
  }

  if (units >= 1000000) return scaled(1000000, 'M');
  if (units >= 1000) return scaled(1000, 'k');
  return '$units';
}

final _monthAbbr = DateFormat('MMM');

/// The bento under the hero: one merged Income / Spent card, then what is
/// switched on of Loans and Groups (or Split, or Projects) side by side.
class HomeTiles extends ConsumerWidget {
  const HomeTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(featureAvailabilityProvider);
    final hasGroups = ref.watch(
      groupsProvider.select((g) => g.valueOrNull?.isNotEmpty ?? false),
    );
    // The second row holds what is switched on: Loans, then Groups (or Split)
    // or, without Groups, Projects. Nothing on means no row.
    final second = <Widget>[
      if (f.loans) const _LoansTile(),
      ?_groupsSlot(f, hasGroups),
    ];
    // IntrinsicHeight is two children per row, so its extra layout pass is
    // negligible; it keeps paired tiles level when one note wraps at a large
    // text scale.
    return Column(
      children: [
        const _FlowCard(),
        if (second.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < second.length; i++) ...[
                  if (i > 0) const SizedBox(width: AppSpacing.md),
                  Expanded(child: second[i]),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Income and Spent for the month in one card: two halves split by a
/// hairline. Each half still opens its own destination.
class _FlowCard extends StatelessWidget {
  const _FlowCard();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      decoration: groupedCardDecoration(p),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Expanded(child: _IncomeTile()),
            VerticalDivider(
              width: kHairlineWidth,
              thickness: kHairlineWidth,
              color: p.hairline,
            ),
            const Expanded(child: _SpentTile()),
          ],
        ),
      ),
    );
  }
}

/// The right-hand tile of the second row, or null when nothing fits: Groups
/// when there are groups, "Split with friends" when Groups and Split are on,
/// otherwise Projects (also what a build without Groups shows).
Widget? _groupsSlot(FeatureAvailability f, bool hasGroups) {
  if (f.groups && hasGroups) return const GroupsTile();
  if (f.groups && f.split) return const _SplitTile();
  if (f.projects) return const _ProjectsTile();
  return null;
}

class _IncomeTile extends ConsumerWidget {
  const _IncomeTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final income = ref.watch(
      dashboardStatsProvider.select(
        (s) => s.valueOrNull?.monthIncomeMinor ?? 0,
      ),
    );
    final count = ref.watch(monthIncomeCountProvider).valueOrNull ?? 0;
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final month = _monthAbbr.format(now);
    final p = context.palette;
    // Income is "+" and an arrow, so green is never the only cue.
    return CatPerch(
      kind: CatPerchKind.tile,
      placement: CatPlacement.topEdge,
      child: StatTile(
        bare: true,
        label: 'Income · $month',
        badge: Icon(
          AppIcons.income,
          size: AppIconSize.dense,
          color: p.positive,
        ),
        value: hidden ? kHiddenAmountMask : '+${formatMoney(income, currency)}',
        valueColor: income > 0 ? p.positive : null,
        note: count == 0
            ? 'Nothing received yet'
            : '$count payment${count == 1 ? '' : 's'} received',
        onTap: () {
          AppHaptics.light();
          openActivity(context, ref, filter: monthIncomeFilter(now));
        },
        semanticLabel:
            'Income this month, ${hidden ? 'hidden' : formatMoney(income, currency)}. Opens income in Activity',
      ),
    );
  }
}

class _SpentTile extends ConsumerWidget {
  const _SpentTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final spent = ref.watch(
      dashboardStatsProvider.select(
        (s) => s.valueOrNull?.monthExpenseMinor ?? 0,
      ),
    );
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final insightsOn = ref.watch(
      featureAvailabilityProvider.select((f) => f.insights),
    );
    final q = InsightsQuery(InsightsPeriod.month, now);
    final change = insightsOn
        ? ref.watch(
            insightsProvider(q).select((i) => i.valueOrNull?.changeVsPrevious),
          )
        : null;
    final prevMonth = _monthAbbr.format(q.previousStart);
    final note = !insightsOn
        ? 'spent this month'
        : change == null
        ? 'See where it went'
        : '${change >= 0 ? '+' : '−'}${(change.abs() * 100).round()}% vs $prevMonth pace';
    return CatPerch(
      kind: CatPerchKind.tile,
      placement: CatPlacement.topEdge,
      child: StatTile(
        bare: true,
        label: 'Spent · ${_monthAbbr.format(now)}',
        value: hidden
            ? kHiddenAmountMask
            : '${spent > 0 ? '−' : ''}${formatMoney(spent, currency)}',
        note: note,
        onTap: insightsOn ? () => openInsights(context) : null,
        semanticLabel:
            'Spent this month, ${hidden ? 'hidden' : formatMoney(spent, currency)}. $note.${insightsOn ? ' Opens Insights' : ''}',
      ),
    );
  }
}

class _LoansTile extends ConsumerWidget {
  const _LoansTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final owed = ref.watch(
      dashboardStatsProvider.select(
        (s) => s.valueOrNull?.outstandingLoanMinor ?? 0,
      ),
    );
    final owe = ref.watch(
      dashboardStatsProvider.select(
        (s) => s.valueOrNull?.outstandingBorrowedMinor ?? 0,
      ),
    );
    final hidden = ref.watch(balanceHiddenProvider);
    final summary = ref.watch(homeLoansSummaryProvider).valueOrNull;
    final due = summary?.due ?? 0;
    final overdue = (summary?.overdue ?? 0) > 0;

    final value = hidden
        ? Text(
            kHiddenAmountMask,
            style: AppTextStyles.title.copyWith(color: p.label),
          )
        : FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '+${compactMoney(owed)}',
                    style: TextStyle(color: owed > 0 ? p.positive : p.label),
                  ),
                  TextSpan(
                    text: ' / −${compactMoney(owe)}',
                    style: TextStyle(
                      color: owe > 0 ? p.negative : p.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );

    return StatTile(
      label: 'Loans',
      valueWidget: value,
      note: 'owed to you / you owe',
      badge: due == 0
          ? null
          : _CountChip(text: '$due due', color: overdue ? p.negative : p.label),
      onTap: () {
        AppHaptics.light();
        openMoney(ref);
      },
      semanticLabel: hidden
          ? 'Loans, amounts hidden. Opens Money'
          : 'Loans. Owed to you ${compactMoney(owed)}, you owe ${compactMoney(owe)}'
                '${due == 0 ? '' : ', $due due${overdue ? ', some overdue' : ''}'}. Opens Money',
    );
  }
}

/// Groups when there are groups to show; "Split with friends" when Groups is
/// available but there is nothing cached; Projects when the build has no
/// Groups at all (no Supabase).
class GroupsOrSplitTile extends ConsumerWidget {
  const GroupsOrSplitTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasGroups = ref.watch(
      groupsProvider.select((g) => g.valueOrNull?.isNotEmpty ?? false),
    );
    return _groupsSlot(ref.watch(featureAvailabilityProvider), hasGroups) ??
        const SizedBox.shrink();
  }
}

/// Net position across groups in the app currency. Shown whenever groups are
/// cached, signed in or not: cached groups stay readable after sign-out.
class GroupsTile extends ConsumerWidget {
  const GroupsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final owed = ref.watch(
      dashboardStatsProvider.select((s) => s.valueOrNull?.groupOwedToYou ?? 0),
    );
    final owe = ref.watch(
      dashboardStatsProvider.select((s) => s.valueOrNull?.groupYouOwe ?? 0),
    );
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final summary = ref.watch(homeGroupsSummaryProvider).valueOrNull;
    final net = owed - owe;

    final note = net == 0
        ? 'Settled up'
        : net > 0
        ? switch (summary?.peopleOweYou ?? 0) {
            0 => "You're owed",
            1 => '1 person owes you',
            final n => '$n people owe you',
          }
        : 'You owe';
    final text = hidden
        ? kHiddenAmountMask
        : net == 0
        ? formatMoney(0, currency)
        : '${net > 0 ? '+' : '−'} ${formatMoney(net.abs(), currency)}';
    return StatTile(
      label: 'Groups',
      value: text,
      valueColor: net > 0 ? p.positive : (net < 0 ? p.negative : p.label),
      note: note,
      badge: summary == null || summary.groupCount == 0
          ? null
          : Text(
              '${summary.groupCount}',
              style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
            ),
      onTap: () {
        AppHaptics.light();
        openGroups(ref);
      },
      semanticLabel:
          'Groups. $note${hidden || net == 0 ? '' : ', ${formatMoney(net.abs(), currency)}'}. Opens Groups',
    );
  }
}

class _SplitTile extends ConsumerWidget {
  const _SplitTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(isSignedInProvider);
    return StatTile(
      label: 'Groups',
      value: 'Split with friends',
      note: signedIn ? 'Create or join a group' : 'Sign in to share bills',
      onTap: () {
        AppHaptics.light();
        openGroups(ref);
      },
    );
  }
}

class _ProjectsTile extends ConsumerWidget {
  const _ProjectsTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projects = ref.watch(projectsProvider).valueOrNull ?? const [];
    final received =
        ref.watch(receivedByProjectProvider).valueOrNull ?? const {};
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    var left = 0, unpaid = 0;
    for (final pr in projects) {
      final l = pr.totalAmountMinor - (received[pr.id] ?? 0);
      if (l > 0) {
        left += l;
        unpaid++;
      }
    }
    final p = context.palette;
    return StatTile(
      label: 'Projects',
      value: hidden ? kHiddenAmountMask : formatMoney(left, currency),
      valueColor: left > 0 ? p.positive : null,
      note: unpaid == 0
          ? 'Nothing left to collect'
          : '$unpaid still to pay you',
      onTap: () {
        AppHaptics.light();
        openProjects(ref);
      },
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.tight,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: AppTextStyles.caption.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
