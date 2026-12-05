import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/balances.dart';
import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/money_text.dart' show MoneyText;
import '../../../core/widgets/rolling_money.dart' show kHiddenAmountMask;
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../money/ui/money_common.dart' show maskedMoney;
import '../../shared/app_dialogs.dart';
import '../../shared/grouped_section.dart';
import '../../shared/money.dart';
import '../data/group_providers.dart';
import 'group_widgets.dart';
import 'settle_up_sheet.dart';

/// Height of one diverging bar.
const double _kBarHeight = 6;

/// Sliver form of [BalancesView], for a `CustomScrollView`.
class BalancesTab extends StatelessWidget {
  const BalancesTab({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context) =>
      SliverToBoxAdapter(child: BalancesView(groupId: groupId));
}

/// Everyone's balance as diverging bars from the centre (owed to the right,
/// owing to the left), the simplify switch, the suggested transfers with
/// Settle up / Remind, and the payment history.
class BalancesView extends ConsumerWidget {
  const BalancesView({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(groupByIdProvider(groupId)).valueOrNull;
    final balances = ref.watch(groupBalancesProvider(groupId)).valueOrNull;
    final me = ref.watch(myMemberIdProvider(groupId)).valueOrNull;
    final memberList =
        ref.watch(groupMembersProvider(groupId)).valueOrNull ??
        const <GroupMemberRow>[];
    if (group == null || balances == null) {
      return const SizedBox(height: AppSpacing.tapTarget);
    }
    final members = {for (final m in memberList) m.id: m};
    final currency = currencyByCode(group.currency);
    // The previous account's cached group after a switch: read-only.
    final canWrite = ref.watch(canWriteGroupProvider(groupId));
    final isOwner = canWrite && members[me]?.role == 'owner';
    final transfers = [...balances.transfers]
      ..sort(compareTransfersLargestFirst);
    final shown = [
      for (final m in memberList)
        if (m.leftAt == null || (balances.net[m.id] ?? 0) != 0) m,
    ];
    final maxAbs = shown.fold<int>(
      0,
      (a, m) => (balances.net[m.id] ?? 0).abs() > a
          ? (balances.net[m.id] ?? 0).abs()
          : a,
    );
    // One amount column for every row, as wide as the widest figure at the
    // current text scale: the bars keep a shared zero line and no amount is
    // ever ellipsized.
    final amountWidth = _amountColumnWidth(
      context,
      [
        MoneyText.format(maxAbs, currency, tone: MoneyTone.negative),
        kHiddenAmountMask,
        'settled',
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        GroupedSection(
          header: 'Everyone',
          dividerIndent: AppSpacing.md,
          children: [
            for (final m in shown)
              _DivergingRow(
                name: nameOf(m.id, members, me: me),
                net: balances.net[m.id] ?? 0,
                maxAbs: maxAbs,
                currency: currency,
                amountWidth: amountWidth,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        GroupedSection(
          header: 'How to settle up',
          dividerIndent: AppSpacing.md,
          children: [
            if (transfers.isEmpty)
              Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  children: [
                    Icon(
                      AppIcons.checkCircleOutline,
                      size: AppIconSize.md,
                      color: context.palette.label,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Everyone’s settled up',
                        style: AppTextStyles.rowTitle.copyWith(
                          color: context.palette.label,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              for (final t in transfers)
                _TransferRow(
                  group: group,
                  transfer: t,
                  members: members,
                  me: me,
                  currency: currency,
                  canWrite: canWrite,
                ),
            _SimplifyRow(group: group, isOwner: isOwner),
          ],
        ),
        _SettlementHistory(
          groupId: groupId,
          members: members,
          me: me,
          currency: currency,
        ),
      ],
    );
  }
}

/// Name, a bar growing from the centre (right = is owed, left = owes), and
/// the signed amount. The bar is ink either way; the sign and the word carry
/// the meaning, the amount's colour repeats it.
/// The laid-out width of the widest of [texts] in the amount style.
double _amountColumnWidth(BuildContext context, List<String> texts) {
  final scaler = MediaQuery.textScalerOf(context);
  var w = 0.0;
  for (final t in texts) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: AppTextStyles.amount),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    if (tp.width > w) w = tp.width;
    tp.dispose();
  }
  return w.ceilToDouble() + 1;
}

class _DivergingRow extends ConsumerWidget {
  const _DivergingRow({
    required this.name,
    required this.net,
    required this.maxAbs,
    required this.currency,
    required this.amountWidth,
  });

  final double amountWidth;

  final String name;
  final int net;
  final int maxAbs;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final hidden = ref.watch(balanceHiddenProvider);
    final f = maxAbs == 0 ? 0.0 : net.abs() / maxAbs;
    Widget half({required bool right, required bool filled}) => Expanded(
      child: Align(
        alignment: right
            ? AlignmentDirectional.centerStart
            : AlignmentDirectional.centerEnd,
        child: FractionallySizedBox(
          widthFactor: filled ? f : 0,
          child: Container(
            height: _kBarHeight,
            decoration: BoxDecoration(
              color: p.label,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
          ),
        ),
      ),
    );
    final spoken = net == 0
        ? '$name, settled'
        : net > 0
        ? '$name is owed ${maskedMoney(net, currency, hidden)}'
        : '$name owes ${maskedMoney(net, currency, hidden)}';

    return Semantics(
      label: spoken,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.rowTitle.copyWith(color: p.label),
              ),
            ),
            Expanded(
              flex: 4,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Row(
                    children: [
                      half(right: false, filled: net < 0),
                      half(right: true, filled: net > 0),
                    ],
                  ),
                  // The zero line.
                  Container(
                    width: kHairlineWidth * 2,
                    height: AppSpacing.lg,
                    color: p.labelTertiary,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            SizedBox(
              width: amountWidth,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                // Belt and braces: shrink rather than cut if a font metric
                // differs from the measurement.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: net == 0
                    ? Text(
                        'settled',
                        style: AppTextStyles.rowDetail.copyWith(
                          color: p.labelSecondary,
                        ),
                      )
                    : AppMoneyText(
                        minor: net.abs(),
                        currency: currency,
                        tone: net > 0 ? MoneyTone.positive : MoneyTone.negative,
                      ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SimplifyRow extends ConsumerWidget {
  const _SimplifyRow({required this.group, required this.isOwner});
  final GroupRow group;
  final bool isOwner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    // A ListTile paints on the nearest Material; the grouped card is a
    // DecoratedBox, so give it a transparent one of its own.
    return Material(
      type: MaterialType.transparency,
      child: MergeSemantics(
        child: SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          value: group.simplifyDebts,
          onChanged: isOwner
              ? (v) {
                  AppHaptics.selection();
                  ref.read(databaseProvider).setSimplifyDebts(group.id, v);
                }
              : null,
          title: Text(
            'Simplify debts',
            style: AppTextStyles.rowTitle.copyWith(color: p.label),
          ),
          subtitle: Text(
            isOwner
                ? 'Fewer payments, but people may pay someone they didn’t split with.'
                : 'Fewer payments, but people may pay someone they didn’t split with. Only the group owner can change this.',
            style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
          ),
        ),
      ),
    );
  }
}

class _TransferRow extends ConsumerWidget {
  const _TransferRow({
    required this.group,
    required this.transfer,
    required this.members,
    required this.me,
    required this.currency,
    required this.canWrite,
  });

  final bool canWrite;
  final GroupRow group;
  final Transfer transfer;
  final Map<String, GroupMemberRow> members;
  final String? me;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final from = nameOf(transfer.from, members, me: me);
    final to = nameOf(transfer.to, members, me: me);
    final hidden = ref.watch(balanceHiddenProvider);
    final money = maskedMoney(transfer.amountMinor, currency, hidden);
    // A reminder goes to someone else: it carries the real figure.
    final sent = formatMoney(transfer.amountMinor, currency);
    final mine =
        canWrite && me != null && (transfer.from == me || transfer.to == me);
    final toMe = me != null && transfer.to == me;

    return Padding(
      padding: const EdgeInsetsDirectional.only(
        start: AppSpacing.md,
        end: AppSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: '$from ${from == 'You' ? 'pay' : 'pays'} $to $money',
              excludeSemantics: true,
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      from,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.rowTitle.copyWith(color: p.label),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                    ),
                    child: Icon(
                      AppIcons.arrowForward,
                      size: AppIconSize.sm,
                      color: p.labelSecondary,
                    ),
                  ),
                  Flexible(
                    child: Text(
                      to,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.rowTitle.copyWith(color: p.label),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    money,
                    style: AppTextStyles.amount.copyWith(color: p.label),
                  ),
                ],
              ),
            ),
          ),
          if (toMe)
            IconButton(
              tooltip: 'Remind $from',
              onPressed: () => remindPeople(
                context,
                ref,
                groupName: group.name,
                lines: ['$from: $sent'],
              ),
              icon: Icon(
                AppIcons.share,
                size: AppIconSize.dense,
                color: p.label,
              ),
            ),
          if (mine)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: p.label,
                minimumSize: const Size(0, AppSpacing.tapTarget),
              ),
              onPressed: () {
                AppHaptics.light();
                showSettleUpSheet(
                  context,
                  groupId: group.id,
                  fromId: transfer.from,
                  toId: transfer.to,
                  fromName: from,
                  toName: to,
                  amountMinor: transfer.amountMinor,
                  currency: currency,
                );
              },
              child: const Text('Settle up'),
            )
          else
            const SizedBox(height: AppSpacing.tapTarget),
        ],
      ),
    );
  }
}

class _SettlementHistory extends ConsumerWidget {
  const _SettlementHistory({
    required this.groupId,
    required this.members,
    required this.me,
    required this.currency,
  });

  final String groupId;
  final Map<String, GroupMemberRow> members;
  final String? me;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list =
        ref.watch(groupSettlementsProvider(groupId)).valueOrNull ??
        const <SettlementRow>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl),
      child: GroupedSection(
        header: 'Payments recorded',
        dividerIndent: AppSpacing.md,
        children: [
          for (final s in list)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: AppSpacing.md,
                top: AppSpacing.xs,
                bottom: AppSpacing.xs,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${nameOf(s.fromMemberId, members, me: me)} paid ${nameOf(s.toMemberId, members, me: me)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.rowTitle.copyWith(
                            color: p.label,
                          ),
                        ),
                        Text(
                          formatShortDate(s.occurredAt),
                          style: AppTextStyles.rowDetail.copyWith(
                            color: p.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AppMoneyText(
                    minor: s.amountMinor,
                    currency: currency,
                    showSign: false,
                  ),
                  IconButton(
                    tooltip: 'Delete payment',
                    icon: Icon(
                      AppIcons.delete,
                      size: AppIconSize.dense,
                      color: p.labelSecondary,
                    ),
                    onPressed: () async {
                      final ok = await confirmDestructive(
                        context,
                        title: 'Delete this payment?',
                        message: 'Balances go back to what they were.',
                      );
                      if (ok) {
                        await ref.read(databaseProvider).deleteSettlement(s.id);
                      }
                    },
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
