import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/progress_rail.dart';
import '../../../core/widgets/swipe_action_row.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import '../../money/ui/money_common.dart';
import '../../people/ui/person_page.dart';
import '../../records/ui/record_form_page.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/money.dart';
import '../../shared/monogram_avatar.dart';
import '../../shared/receipt/receipt_actions.dart';
import 'loan_actions.dart';

/// A loan and everything repaid against it.
///
/// Hero card with the outstanding amount (the one hero number), the
/// principal, and a rail of what has been repaid; then the instalments as a
/// grouped list. Works in both directions: for money you lent, instalments
/// come back (+, positive); for money you borrowed, they are what you paid
/// off (−, ink). Only the wording and sign change, never the arithmetic.
class LoanDetailPage extends ConsumerWidget {
  const LoanDetailPage({super.key, required this.initialLoan});

  /// Rendered immediately so the page never flashes a spinner; the live watch
  /// takes over on its first emission.
  final RecordRow initialLoan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final loan =
        ref.watch(loanByIdProvider(initialLoan.id)).valueOrNull ?? initialLoan;
    final payments =
        ref.watch(loanPaymentsProvider(loan.id)).valueOrNull ?? const [];
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final now = ref.watch(clockProvider)();

    final lent = loan.type == RecordType.loanGiven;
    final repaid = payments.fold<int>(0, (sum, x) => sum + x.amountMinor);
    final outstanding = loanOutstanding(loan, repaid);
    final extra = repaid - loan.amountMinor;
    // Marked returned with no instalments logged: returned in one go.
    final shownRepaid =
        loan.returned && repaid == 0 ? loan.amountMinor : repaid;
    final due = loanDue(loan, now);
    final name = loanPersonName(loan);
    final hasPerson = loanHasPerson(loan);

    final heading = loan.returned
        ? (lent ? 'Returned in full' : 'Repaid in full')
        : (lent
              ? (hasPerson ? '$name owes you' : 'Still owed to you')
              : (hasPerson ? 'You owe $name' : 'You still owe'));

    final hero = Container(
      decoration: groupedCardDecoration(p),
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MonogramAvatar(name: name, size: 40, semanticLabel: ''),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      heading,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.rowDetail.copyWith(
                        color: p.labelSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: AppRollingMoney(
                        minor: outstanding,
                        color: outstanding == 0
                            ? p.label
                            : (lent ? p.positive : p.negative),
                        semanticsPrefix: heading,
                      ),
                    ),
                  ],
                ),
              ),
              if (loan.returned)
                const StatusChip(
                  label: 'Settled',
                  icon: AppIcons.check,
                  inverted: true,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          ProgressRail(
            value: loan.amountMinor <= 0 ? 0 : shownRepaid / loan.amountMinor,
            semanticsLabel: lent ? 'Returned so far' : 'Repaid so far',
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              _Figure(
                label: lent ? 'Lent' : 'Borrowed',
                value: maskedMoney(loan.amountMinor, currency, hidden),
              ),
              _Figure(
                label: lent ? 'Returned' : 'Repaid',
                value: maskedMoney(shownRepaid, currency, hidden),
              ),
              _Figure(
                label: extra > 0 ? 'Extra' : 'Left',
                value: maskedMoney(
                  extra > 0 ? extra : outstanding,
                  currency,
                  hidden,
                ),
                end: true,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          const GroupedDivider(indent: 0),
          const SizedBox(height: AppSpacing.sm),
          Text(
            [
              '${lent ? 'Lent' : 'Borrowed'} ${formatDate(loan.occurredAt)}',
              ?due?.text,
            ].join(' · '),
            maxLines: 2,
            style: AppTextStyles.caption.copyWith(
              color: due?.overdue == true ? p.negative : p.labelSecondary,
            ),
          ),
          if (loan.description?.trim().isNotEmpty == true) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              loan.description!.trim(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.rowDetail.copyWith(color: p.label),
            ),
          ],
        ],
      ),
    );

    final actions = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!loan.returned) ...[
            Expanded(
              child: MoneyButton(
                label: 'Add repayment',
                onPressed: () => addLoanRepayment(
                  context,
                  ref,
                  loan,
                  outstandingMinor: outstanding,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
          ],
          Expanded(
            child: MoneyButton(
              primary: loan.returned,
              label: loan.returned
                  ? 'Re-open'
                  : (lent ? 'Mark returned' : 'Mark repaid'),
              onPressed: () => _toggleSettled(context, ref, loan, outstanding),
            ),
          ),
        ],
      ),
    );

    return LargeTitleScaffold(
      title: hasPerson ? name : (lent ? 'Loan given' : 'Loan taken'),
      bottomPadding: AppSpacing.xxxl,
      actions: [
        CircleIconButton(
          icon: AppIcons.share,
          tooltip: 'Share statement',
          onPressed: () =>
              shareLoanStatement(context, ref, loan: loan, payments: payments),
        ),
        CircleIconButton(
          icon: AppIcons.edit,
          tooltip: 'Edit loan',
          onPressed: () =>
              openRecordForm(context, type: loan.type, existing: loan),
        ),
      ],
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          sliver: SliverList.list(
            children: [
              hero,
              const SizedBox(height: AppSpacing.lg),
              actions,
            ],
          ),
        ),
        if (hasPerson)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xl),
              child: GroupedSection(
                children: [
                  AppListRow(
                    leading: MonogramAvatar(name: name, semanticLabel: ''),
                    title: 'Everything with $name',
                    detail: 'Loans and groups together',
                    showChevron: true,
                    onTap: () =>
                        AppRoute.push<void>(context, PersonPage(name: name)),
                  ),
                ],
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
        if (payments.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: EmptyState(
                icon: AppIcons.loans,
                title: lent
                    ? 'Nothing returned yet'
                    : "You haven't repaid any of this yet",
                message: lent
                    ? 'Add each amount as it comes back.'
                    : 'Add each amount as you pay it off.',
                compact: true,
                boxed: true,
              ),
            ),
          )
        else ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                0,
                AppSpacing.xl,
                AppSpacing.sm,
              ),
              child: Text(
                lent ? 'Repayments received' : 'Repayments made',
                style: AppTextStyles.sectionHeader.copyWith(
                  color: p.labelSecondary,
                ),
              ),
            ),
          ),
          SliverGroupedSection(
            itemCount: payments.length,
            itemBuilder: (context, i) {
              // Newest first: the latest instalment is what you check.
              final pay = payments[payments.length - 1 - i];
              return _RepaymentRow(
                key: ValueKey(pay.id),
                payment: pay,
                lent: lent,
                onShare: () => shareLoanStatement(
                  context,
                  ref,
                  loan: loan,
                  payments: payments,
                  focusPaymentId: pay.id,
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Future<void> _toggleSettled(
    BuildContext context,
    WidgetRef ref,
    RecordRow loan,
    int outstanding,
  ) async {
    final db = ref.read(databaseProvider);
    final island = ref.read(islandProvider.notifier);
    final wasSettled = loan.returned;
    // Settling with money still owed is a real decision (you forgave the
    // rest), so it is confirmed rather than a silent toggle.
    if (!wasSettled && outstanding > 0) {
      final ok = await confirmDestructive(
        context,
        title: 'Mark as settled?',
        message:
            'This closes the loan even though part of it '
            "hasn't been repaid.",
        confirmLabel: 'Mark settled',
      );
      if (!ok) return;
    }
    await db.markLoanReturned(loan.id, returned: !wasSettled);
    AppHaptics.success();
    island.showUndo(
      wasSettled ? 'Loan re-opened' : 'Loan settled',
      () => db.restoreLoanReturned(
        loan.id,
        returned: wasSettled,
        returnedAt: loan.returnedAt,
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, this.end = false});

  final String label;
  final String value;
  final bool end;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Same rule as the project hero: an amount scales down rather than
    // ellipsising, with a gap so "Rs 30,000 Rs 12,000" never runs together.
    return Expanded(
      child: Padding(
        padding: EdgeInsetsDirectional.only(end: end ? 0 : AppSpacing.sm),
        child: Column(
          crossAxisAlignment: end
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
            ),
            const SizedBox(height: AppSpacing.xxs),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: end
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              child: Text(
                value,
                maxLines: 1,
                softWrap: false,
                style: AppTextStyles.amount.copyWith(color: p.label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RepaymentRow extends ConsumerWidget {
  const _RepaymentRow({
    super.key,
    required this.payment,
    required this.lent,
    required this.onShare,
  });

  final LoanPayment payment;
  final bool lent;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final note = payment.note?.trim();
    return SwipeActionRow(
      startAction: SwipeAction(
        icon: AppIcons.share,
        label: 'Share',
        collapsesRow: false,
        onCommit: onShare,
      ),
      endAction: SwipeAction(
        icon: AppIcons.delete,
        label: 'Delete',
        destructive: true,
        onCommit: () => deleteLoanRepaymentWithUndo(ref, payment),
      ),
      child: ColoredBox(
        color: p.card,
        child: AppListRow(
          leading: CategoryGlyph(
            icon: lent ? AppIcons.owedToYou : AppIcons.youOwe,
          ),
          title: note == null || note.isEmpty
              ? (lent ? 'Money back' : 'Paid back')
              : note,
          detail: formatDate(payment.paidAt),
          onLongPress: onShare,
          trailing: AppMoneyText(
            minor: payment.amountMinor,
            // Cash direction (audit fix #15): money coming back is +, money
            // you paid out is −, in ink like any spending.
            tone: lent ? MoneyTone.positive : MoneyTone.neutral,
          ),
        ),
      ),
    );
  }
}
