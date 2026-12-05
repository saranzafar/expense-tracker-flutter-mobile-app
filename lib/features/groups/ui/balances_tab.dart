import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/balances.dart';
import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/empty_state.dart';
import '../../shared/section_header.dart';
import '../data/group_providers.dart';
import 'group_widgets.dart';
import 'settle_up_sheet.dart';

/// Sliver. Your line, the simplify switch, the settle-up plan, everyone's
/// balance and the settlement history.
class BalancesTab extends ConsumerWidget {
  const BalancesTab({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(groupByIdProvider(groupId)).valueOrNull;
    final balances = ref.watch(groupBalancesProvider(groupId)).valueOrNull;
    final me = ref.watch(myMemberIdProvider(groupId)).valueOrNull;
    final memberList = ref.watch(groupMembersProvider(groupId)).valueOrNull ??
        const <GroupMemberRow>[];
    if (group == null || balances == null) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }
    final members = {for (final m in memberList) m.id: m};
    final currency = currencyByCode(group.currency);
    final isOwner = members[me]?.role == 'owner';
    final myNet = balances.net[me] ?? 0;

    return SliverList(
      delegate: SliverChildListDelegate([
        _YourLine(net: myNet, currency: currency),
        const SizedBox(height: AppSpacing.lg),
        _SimplifyRow(group: group, isOwner: isOwner),
        const SectionHeader('How to settle up'),
        const SizedBox(height: AppSpacing.sm),
        if (balances.transfers.isEmpty)
          const EmptyState(
            icon: AppIcons.checkCircleOutline,
            boxed: true,
            compact: true,
            title: 'Everyone’s settled up',
          )
        else
          for (final t in balances.transfers)
            _TransferRow(
              groupId: groupId,
              transfer: t,
              members: members,
              me: me,
              currency: currency,
            ),
        const SizedBox(height: AppSpacing.xl),
        const SectionHeader('Everyone'),
        const SizedBox(height: AppSpacing.sm),
        for (final m in memberList)
          if (m.leftAt == null || (balances.net[m.id] ?? 0) != 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Row(
                children: [
                  Expanded(
                    child: Text(nameOf(m.id, members, me: me),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body
                            .copyWith(color: context.ink)),
                  ),
                  PositionLine(
                    net: balances.net[m.id] ?? 0,
                    currency: currency,
                    short: true,
                  ),
                ],
              ),
            ),
        _SettlementHistory(
            groupId: groupId, members: members, me: me, currency: currency),
      ]),
    );
  }
}

class _YourLine extends StatelessWidget {
  const _YourLine({required this.net, required this.currency});
  final int net;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: p.hairline),
      ),
      child: PositionLine(
          net: net, currency: currency, style: AppTextStyles.rowTitle),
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
    return MergeSemantics(
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: group.simplifyDebts,
        onChanged: isOwner
            ? (v) {
                AppHaptics.selection();
                ref.read(databaseProvider).setSimplifyDebts(group.id, v);
              }
            : null,
        title: Text('Simplify debts',
            style: AppTextStyles.body
                .copyWith(color: p.label, fontWeight: FontWeight.w600)),
        subtitle: Text(
          isOwner
              ? 'Fewer payments, but people may pay someone they didn’t split with.'
              : 'Fewer payments, but people may pay someone they didn’t split with. Only the group owner can change this.',
          style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
        ),
      ),
    );
  }
}

class _TransferRow extends ConsumerWidget {
  const _TransferRow({
    required this.groupId,
    required this.transfer,
    required this.members,
    required this.me,
    required this.currency,
  });

  final String groupId;
  final Transfer transfer;
  final Map<String, GroupMemberRow> members;
  final String? me;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final from = nameOf(transfer.from, members, me: me);
    final to = nameOf(transfer.to, members, me: me);
    final money = formatMoney(transfer.amountMinor, currency);
    final mine = me != null && (transfer.from == me || transfer.to == me);

    return Semantics(
      label: '$from ${from == 'You' ? 'pay' : 'pays'} $to $money',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Row(
          children: [
            Expanded(
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(from,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body.copyWith(
                              color: p.label, fontWeight: FontWeight.w600)),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                      child: Icon(AppIcons.arrowForward, size: AppIconSize.sm),
                    ),
                    Flexible(
                      child: Text(to,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.body.copyWith(
                              color: p.label, fontWeight: FontWeight.w600)),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Text(money,
                        style: AppTextStyles.body.copyWith(
                            color: p.label, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
            if (mine)
              TextButton(
                style: TextButton.styleFrom(
                    minimumSize: const Size(0, AppSpacing.tapTarget)),
                onPressed: () {
                  AppHaptics.light();
                  showSettleUpSheet(
                    context,
                    groupId: groupId,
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
    final list = ref.watch(groupSettlementsProvider(groupId)).valueOrNull ??
        const <SettlementRow>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.xl),
        const SectionHeader('Payments recorded'),
        const SizedBox(height: AppSpacing.sm),
        for (final s in list)
          Row(
            children: [
              const Icon(AppIcons.swap, size: AppIconSize.md),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${nameOf(s.fromMemberId, members, me: me)} paid ${nameOf(s.toMemberId, members, me: me)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.body.copyWith(color: p.label),
                    ),
                    Text(formatShortDate(s.occurredAt),
                        style: AppTextStyles.caption
                            .copyWith(color: p.labelSecondary)),
                  ],
                ),
              ),
              Text(formatMoney(s.amountMinor, currency),
                  style: AppTextStyles.body.copyWith(
                      color: p.label, fontWeight: FontWeight.w700)),
              IconButton(
                tooltip: 'Delete payment',
                constraints: const BoxConstraints(
                    minWidth: AppSpacing.tapTarget,
                    minHeight: AppSpacing.tapTarget),
                icon: Icon(AppIcons.delete, color: p.labelSecondary),
                onPressed: () async {
                  final ok = await confirmDestructive(context,
                      title: 'Delete this payment?',
                      message: 'Balances go back to what they were.');
                  if (ok) {
                    await ref.read(databaseProvider).deleteSettlement(s.id);
                  }
                },
              ),
            ],
          ),
      ],
    );
  }
}
