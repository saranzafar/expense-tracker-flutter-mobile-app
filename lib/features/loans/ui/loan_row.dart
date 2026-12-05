import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formatters.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/progress_rail.dart';
import '../../../core/widgets/swipe_action_row.dart';
import '../../../data/database.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import '../../money/ui/money_common.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/grouped_section.dart';
import '../../shared/monogram_avatar.dart';
import '../../shared/money.dart';
import '../../people/ui/person_page.dart';
import 'loan_actions.dart';
import 'loan_detail_page.dart';

/// One open loan in a grouped section (audit fix #12: a ~64dp row instead of
/// a 200dp card).
///
/// Monogram, name, note and due date (negative once overdue — the word
/// "overdue" says it too), the **outstanding** amount with the principal on
/// the sub-line (fix #2), and an ink rail of what has been repaid.
///
/// Swipe right marks it returned / repaid with island undo; swipe left opens
/// the repayment drawer. Both are also screen-reader custom actions.
class LoanRow extends ConsumerWidget {
  const LoanRow({
    super.key,
    required this.loan,
    required this.repaidMinor,
    this.showPerson = true,
    this.swipeable = true,
  });

  final RecordRow loan;
  final int repaidMinor;

  /// False on the Person page, where the name is already the page title: the
  /// row leads with a direction glyph and the note instead.
  final bool showPerson;
  final bool swipeable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final now = ref.watch(clockProvider)();

    final lent = loan.type == RecordType.loanGiven;
    final outstanding = loanOutstanding(loan, repaidMinor);
    final due = loanDue(loan, now);
    final name = loanPersonName(loan);
    final note = loan.description?.trim();
    final hasNote = note != null && note.isNotEmpty;

    final lentOn =
        '${lent ? 'Lent' : 'Borrowed'} ${formatShortDate(loan.occurredAt)}';
    final String title;
    final String? lead;
    if (showPerson) {
      title = name;
      lead = hasNote ? note : (due == null ? lentOn : null);
    } else {
      title = hasNote ? note : (lent ? 'Lent' : 'Borrowed');
      lead = lentOn;
    }
    final detail = [?lead, ?due?.text];

    final progress = loan.amountMinor <= 0
        ? 0.0
        : repaidMinor / loan.amountMinor;
    final direction = lent ? 'owes you' : 'you owe';
    final spokenName = showPerson ? name : title;
    final semantic =
        '$spokenName, '
        '${showPerson ? direction : (lent ? 'owed to you' : 'you owe')} '
        '${hidden ? 'amount hidden' : maskedMoney(outstanding, currency, false)}'
        ' of ${maskedMoney(loan.amountMinor, currency, hidden)}'
        '${due == null ? '' : ', ${due.text}'}';

    final row = ColoredBox(
      // Opaque so the swipe action underneath only shows where the row has
      // moved away from it.
      color: p.card,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppListRow(
            leading: showPerson
                ? MonogramAvatar(name: name, semanticLabel: '')
                : CategoryGlyph(
                    icon: lent ? AppIcons.owedToYou : AppIcons.youOwe,
                  ),
            title: title,
            detail: detail.join(' · '),
            detailChild: LoanDetailLine(
              lead: lead,
              due: due?.text,
              dueColor: due?.overdue == true ? p.negative : null,
            ),
            trailing: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                AppMoneyText(
                  minor: outstanding,
                  tone: lent ? MoneyTone.positive : MoneyTone.negative,
                  showSign: false,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  'of ${maskedMoney(loan.amountMinor, currency, hidden)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    color: p.labelSecondary,
                  ),
                ),
              ],
            ),
            semanticLabel: semantic,
            onTap: () =>
                AppRoute.push<void>(context, LoanDetailPage(initialLoan: loan)),
            // The brief lists Money rows as a way into the Person page. Tap
            // stays on the loan; long-press opens the person.
            onLongPress: showPerson && loanHasPerson(loan)
                ? () => AppRoute.push<void>(context, PersonPage(name: name))
                : null,
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: kGroupedDividerIndent,
              end: AppSpacing.md,
              bottom: AppSpacing.snug,
            ),
            child: ExcludeSemantics(child: ProgressRail(value: progress)),
          ),
        ],
      ),
    );

    if (!swipeable || loan.returned) return row;
    return SwipeActionRow(
      startAction: SwipeAction(
        icon: AppIcons.check,
        label: lent ? 'Returned' : 'Repaid',
        onCommit: () => markLoanSettledWithUndo(ref, loan),
      ),
      endAction: SwipeAction(
        icon: AppIcons.add,
        label: 'Repayment',
        collapsesRow: false,
        onCommit: () =>
            addLoanRepayment(context, ref, loan, outstandingMinor: outstanding),
      ),
      child: row,
    );
  }
}

/// A loan row's detail line: the note (or lent date), then " · due …".
///
/// The note gives way first: the due / overdue fragment is laid out at its
/// own width so it is never the part that gets cut, and only it turns
/// negative once overdue. When even the due fragment alone does not fit, it
/// is shown by itself with an ellipsis.
class LoanDetailLine extends StatelessWidget {
  const LoanDetailLine({super.key, this.lead, this.due, this.dueColor});

  final String? lead;
  final String? due;
  final Color? dueColor;

  @override
  Widget build(BuildContext context) {
    final dueStyle = dueColor == null ? null : TextStyle(color: dueColor);
    final lead = this.lead, due = this.due;
    if (due == null) return Text(lead ?? '', maxLines: 1);
    if (lead == null) return Text(due, maxLines: 1, style: dueStyle);

    final style = DefaultTextStyle.of(context).style;
    final scaler = MediaQuery.textScalerOf(context);
    final dir = Directionality.of(context);
    final tail = ' · $due';
    return LayoutBuilder(
      builder: (context, box) {
        final tp = TextPainter(
          text: TextSpan(text: tail, style: style),
          textDirection: dir,
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final tailWidth = tp.width;
        tp.dispose();
        if (tailWidth >= box.maxWidth) {
          return Text(due, maxLines: 1, style: dueStyle);
        }
        return Row(
          children: [
            Flexible(child: Text(lead, maxLines: 1)),
            Text(
              tail,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              style: dueStyle,
            ),
          ],
        );
      },
    );
  }
}

/// A settled loan: principal in ink and when it was settled. No swipe; the
/// detail page can re-open it.
class SettledLoanRow extends ConsumerWidget {
  const SettledLoanRow({super.key, required this.loan});

  final RecordRow loan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final lent = loan.type == RecordType.loanGiven;
    final name = loanPersonName(loan);
    final at = loan.returnedAt;
    return AppListRow(
      leading: MonogramAvatar(name: name, semanticLabel: ''),
      title: name,
      detail:
          '${lent ? 'Returned' : 'Repaid'}'
          '${at == null ? '' : ' ${formatShortDate(at)}'}',
      amount: maskedMoney(loan.amountMinor, currency, hidden),
      amountDetail: lent ? 'lent' : 'borrowed',
      onTap: () =>
          AppRoute.push<void>(context, LoanDetailPage(initialLoan: loan)),
    );
  }
}
