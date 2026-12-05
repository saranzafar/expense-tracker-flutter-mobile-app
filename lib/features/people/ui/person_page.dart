import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/currency.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../data/people.dart';
import '../../../data/settings_repo.dart';
import '../../groups/ui/group_detail_page.dart';
import '../../groups/ui/settle_up_sheet.dart';
import '../../loans/ui/loan_actions.dart';
import '../../loans/ui/loan_row.dart';
import '../../money/ui/money_common.dart';
import '../../shared/app_list_row.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped_section.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/loading.dart';
import '../../shared/money.dart';
import '../../shared/monogram_avatar.dart';

/// Everything between you and one person: open loans with them and your
/// position with them in every shared group, folded into one number.
///
/// [name] is matched case- and whitespace-insensitively and exactly (see
/// `personKey`): "  ali  KHAN" opens Ali Khan, "Ali" does not. Linked from
/// Home "Up next", Money rows, loan detail and group member rows.
///
/// The total counts loans plus groups in the app currency only; a group in
/// another currency is listed with its own amount and named in the footer,
/// never summed (no FX).
class PersonPage extends ConsumerWidget {
  const PersonPage({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(personSummaryProvider(name));
    final display = summary.valueOrNull?.displayName ?? name.trim();

    final List<Widget> slivers = summary.when(
      loading: () => const [
        SliverToBoxAdapter(
          child: DelayedVisible(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: SkeletonRows(rows: 4),
            ),
          ),
        ),
      ],
      error: (e, _) => [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: EmptyState(
              icon: AppIcons.errorOutline,
              title: "Couldn't load $display",
              message: 'Your data is safe on this phone. Try again.',
              actionLabel: 'Retry',
              onAction: () => ref.invalidate(peopleLedgerProvider),
              compact: true,
            ),
          ),
        ),
      ],
      data: (s) => s.isKnown
          ? _content(context, ref, s)
          : [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                  ),
                  child: EmptyState(
                    icon: AppIcons.personOff,
                    title: 'Nothing open with $display',
                    message:
                        'No open loans and no shared groups with this '
                        'name.',
                    compact: true,
                  ),
                ),
              ),
            ],
    );

    return LargeTitleScaffold(
      title: display,
      subtitle: summary.valueOrNull == null
          ? null
          : Text(_subtitle(summary.valueOrNull!)),
      bottomPadding: AppSpacing.xxxl,
      slivers: slivers,
    );
  }

  static String _subtitle(PersonSummary s) {
    final parts = <String>[
      if (s.loans.isNotEmpty)
        '${s.loans.length} open ${s.loans.length == 1 ? 'loan' : 'loans'}',
      if (s.groups.isNotEmpty)
        'in ${s.groups.length} ${s.groups.length == 1 ? 'group' : 'groups'}',
    ];
    return parts.isEmpty ? 'Nothing open' : parts.join(' · ');
  }

  List<Widget> _content(BuildContext context, WidgetRef ref, PersonSummary s) {
    final p = context.palette;
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final total = s.totalNetMinor;
    final who = s.displayName;
    final foreign = s.groups.where((g) => !g.inAppCurrency).length;
    final places = s.loans.length + s.groups.length;

    final heading = total > 0
        ? '$who owes you in total'
        : total < 0
        ? 'You owe $who in total'
        : 'You and $who are even';

    String signed(int v) => v == 0
        ? maskedMoney(0, currency, hidden)
        : '${v > 0 ? '+' : '−'} ${maskedMoney(v, currency, hidden)}';
    final loanNet = s.loansOwedToYouMinor - s.loansYouOweMinor;

    final hero = Container(
      decoration: groupedCardDecoration(p),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xl,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Column(
              children: [
                MonogramAvatar(name: who, size: 56, semanticLabel: ''),
                const SizedBox(height: AppSpacing.md),
                Text(
                  heading,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.rowDetail.copyWith(
                    color: p.labelSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.center,
                  child: AppRollingMoney(
                    minor: total.abs(),
                    color: total > 0
                        ? p.positive
                        : (total < 0 ? p.negative : p.label),
                    semanticsPrefix: heading,
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (s.groups.isNotEmpty)
                      StatusChip(label: 'Groups ${signed(s.groupNetMinor)}'),
                    if (s.loans.isNotEmpty)
                      StatusChip(label: 'Loans ${signed(loanNet)}'),
                  ],
                ),
              ],
            ),
          ),
          const GroupedDivider(indent: 0),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.snug,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    foreign == 0
                        ? 'One number for everything between you'
                        : '$foreign ${foreign == 1 ? 'group' : 'groups'} in '
                              'another currency not included',
                    maxLines: 2,
                    style: AppTextStyles.caption.copyWith(
                      color: p.labelSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  '$places ${places == 1 ? 'place' : 'places'}',
                  style: AppTextStyles.caption.copyWith(
                    color: p.labelSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    // Record payment: the most urgent open loan, else the settle drawer for
    // the group where money is outstanding.
    final loans = [...s.loans]
      ..sort((a, b) {
        final ad = a.dueAt, bd = b.dueAt;
        if (ad != null && bd != null) return ad.compareTo(bd);
        if (ad != null) return -1;
        if (bd != null) return 1;
        return b.occurredAt.compareTo(a.occurredAt);
      });
    final groupToSettle = s.groups.where((g) => g.netMinor != 0).firstOrNull;
    VoidCallback? recordPayment;
    if (loans.isNotEmpty) {
      final l = loans.first;
      recordPayment = () => addLoanRepayment(
        context,
        ref,
        l.entry.loan,
        outstandingMinor: l.outstandingMinor,
      );
    } else if (groupToSettle != null) {
      recordPayment = () =>
          showSettleUpDrawer(context, groupId: groupToSettle.groupId);
    }

    final buttons = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: MoneyButton(
              label: 'Record payment',
              onPressed: recordPayment,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: MoneyButton(
              primary: false,
              label: 'Send reminder',
              onPressed: total > 0 ? () => _remind(s, currency) : null,
            ),
          ),
        ],
      ),
    );

    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        sliver: SliverList.list(
          children: [
            hero,
            const SizedBox(height: AppSpacing.lg),
            buttons,
          ],
        ),
      ),
      if (loans.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xl),
            child: GroupedSection(
              header: 'Loans',
              children: [
                for (final l in loans)
                  LoanRow(
                    key: ValueKey(l.loanId),
                    loan: l.entry.loan,
                    repaidMinor: l.repaidMinor,
                    showPerson: false,
                  ),
              ],
            ),
          ),
        ),
      if (s.groups.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xl),
            child: GroupedSection(
              header: 'Groups',
              children: [
                for (final g in s.groups)
                  _GroupRow(key: ValueKey(g.groupId), net: g, person: who),
              ],
            ),
          ),
        ),
    ];
  }

  Future<void> _remind(PersonSummary s, CurrencyOption currency) {
    final parts = <String>[
      if (s.loansOwedToYouMinor > 0)
        'loans ${formatMoney(s.loansOwedToYouMinor, currency)}',
      for (final g in s.groups)
        if (g.netMinor > 0)
          '${g.groupName} '
              '${formatMoney(g.netMinor, currencyByCode(g.currencyCode))}',
    ];
    final text =
        'Hi ${s.displayName}, a friendly reminder about the '
        '${formatMoney(s.totalNetMinor, currency)} between us'
        '${parts.isEmpty ? '' : ' (${parts.join(', ')})'}. Thanks!';
    return SharePlus.instance.share(ShareParams(text: text));
  }
}

class _GroupRow extends ConsumerWidget {
  const _GroupRow({super.key, required this.net, required this.person});

  final PersonGroupNet net;
  final String person;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final hidden = ref.watch(balanceHiddenProvider);
    final groupCurrency = currencyByCode(net.currencyCode);
    final n = net.netMinor;
    final detail = n > 0
        ? '$person owes you'
        : n < 0
        ? 'You owe $person'
        : 'Settled up';
    return AppListRow(
      leading: MonogramAvatar(name: net.groupName, semanticLabel: ''),
      title: net.groupName,
      detail: net.inAppCurrency ? detail : '$detail · ${net.currencyCode}',
      trailing: n == 0
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  maskedMoney(0, groupCurrency, hidden),
                  style: AppTextStyles.amount.copyWith(color: p.label),
                ),
                Text(
                  'settled',
                  style: AppTextStyles.caption.copyWith(
                    color: p.labelSecondary,
                  ),
                ),
              ],
            )
          : AppMoneyText(
              minor: n.abs(),
              currency: groupCurrency,
              tone: n > 0 ? MoneyTone.positive : MoneyTone.negative,
            ),
      showChevron: true,
      onTap: () =>
          AppRoute.push<void>(context, GroupDetailPage(groupId: net.groupId)),
    );
  }
}
