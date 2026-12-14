import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/hero.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../search/ui/widgets/highlight.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../cat/ui/cat_perch.dart';
import '../../shared/money.dart';
import '../data/activity_data.dart';
import '../ui/record_form_page.dart';

final _time = DateFormat.Hm();

/// Which way the money in [r] moved for the user's cash: income and borrowed
/// money came in, expenses and money lent went out. Drives the row's sign and
/// the Activity day total, so the two always agree (audit #15, #17). The
/// colour is a separate question: see [recordTone].
int cashDelta(RecordRow r) => switch (r.type) {
  RecordType.income || RecordType.loanTaken => r.amountMinor,
  RecordType.expense || RecordType.loanGiven => -r.amountMinor,
};

/// The sign follows [cashDelta]; green follows meaning. Only income is money
/// coming *to* the user. Borrowed cash is in hand but owed, so it is "+" in
/// ink, never green. Home's recent list and Activity both use this, so one
/// record looks the same everywhere.
MoneyTone recordTone(RecordRow r) => switch (r.type) {
  RecordType.income => MoneyTone.positive,
  RecordType.loanTaken => MoneyTone.inflow,
  RecordType.expense || RecordType.loanGiven => MoneyTone.neutral,
};

/// The tone of a day's net [total] over [items]: green only when the day is
/// up without counting borrowed money, so a day of nothing but borrowing is
/// "+" in ink rather than green.
MoneyTone dayTotalTone(int total, Iterable<RecordRow> items) {
  if (total <= 0) return MoneyTone.neutral;
  final earned = items
      .where((r) => r.type != RecordType.loanTaken)
      .fold<int>(0, (s, r) => s + cashDelta(r));
  return earned > 0 ? MoneyTone.positive : MoneyTone.inflow;
}

/// One record as an [AppListRow]: a [CategoryGlyph], the description (or the
/// counterparty for a loan), a detail line, and the amount signed by cash
/// direction. A group mirror carries a group badge in the detail line and the
/// whole bill under its share ("of 4,800").
///
/// Used by Activity, Home's recent list and global search.
class RecordTile extends ConsumerWidget {
  const RecordTile({
    super.key,
    required this.record,
    required this.currency,
    this.highlight,
    this.showTime = false,
  });
  final RecordRow record;
  final CurrencyOption currency;

  /// When set, occurrences of this query are emphasised in the title and
  /// detail line.
  final String? highlight;

  /// Leads the detail line with the time ("21:40") instead of the date: for
  /// lists that already group rows under a day header.
  final bool showTime;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final r = record;
    final isIncome = r.type == RecordType.income;
    final isLoanGiven = r.type == RecordType.loanGiven;
    final isLoanTaken = r.type == RecordType.loanTaken;
    final isLoan = isLoanGiven || isLoanTaken;

    final heroTag = HeroTags.record(HeroScope.maybeOf(context), r.id);
    final catId = r.categoryId;
    // O(1) lookups that rebuild this row only when *its* entry changes.
    final catName = (isLoan || catId == null)
        ? null
        : ref.watch(categoryMapProvider.select((m) => m[catId]))?.name;
    final gid = r.groupExpenseId;
    final mirror = gid == null
        ? null
        : ref.watch(recordMirrorsProvider.select((m) => m.valueOrNull?[gid]));
    final hidden = ref.watch(balanceHiddenProvider);

    final IconData? icon = isLoanTaken
        ? AppIcons.loanTaken
        : isLoanGiven
        ? AppIcons.loanGiven
        : catName == null
        ? (isIncome ? AppIcons.income : AppIcons.expense)
        : null;

    final title = isLoan
        ? (r.counterparty?.isNotEmpty == true
              ? r.counterparty!
              : (isLoanTaken ? 'Loan taken' : 'Loan given'))
        : r.description?.isNotEmpty == true
        ? r.description!
        : (isIncome ? 'Income' : 'Expense');

    // ── Detail line ────────────────────────────────────────────────────────
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final overdue =
        isLoan &&
        !r.returned &&
        r.expectedReturnAt != null &&
        r.expectedReturnAt!.isBefore(today);
    final when = showTime
        ? _time.format(r.occurredAt)
        : formatShortDate(r.occurredAt);
    final parts = <String>[
      when,
      if (isLoan) isLoanTaken ? 'Borrowed' : 'Lent',
      if (isLoan && r.returned) isLoanTaken ? 'Repaid' : 'Returned',
      if (overdue)
        'Overdue · due ${formatShortDate(r.expectedReturnAt!)}'
      else if (isLoan && !r.returned && r.expectedReturnAt != null)
        'Due ${formatShortDate(r.expectedReturnAt!)}',
      if (mirror == null && catName != null) catName,
    ];
    final detailText = parts.join(' · ');

    final titleBase = AppTextStyles.rowTitle.copyWith(color: p.label);
    final detailBase = AppTextStyles.rowDetail.copyWith(
      color: overdue ? p.negative : p.labelSecondary,
    );
    final detailSpan = TextSpan(
      children: [
        highlightSpan(
          detailText,
          highlight,
          base: detailBase,
          match: highlightStyle(context, detailBase),
        ),
        if (mirror != null) ...[
          const TextSpan(text: ' · '),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.xxs),
              child: Icon(
                AppIcons.groups,
                size: AppIconSize.xs,
                color: p.labelSecondary,
              ),
            ),
          ),
          highlightSpan(
            mirror.groupName,
            highlight,
            base: detailBase,
            match: highlightStyle(context, detailBase),
          ),
        ],
      ],
    );

    // ── Amount ─────────────────────────────────────────────────────────────
    final tone = recordTone(r);
    final ofWhole = mirror != null && mirror.totalMinor != r.amountMinor
        ? 'of ${formatMoney(mirror.totalMinor, currency)}'
        : null;

    return AppListRow(
      leading: MaybeHero(
        tag: heroTag,
        child: CategoryGlyph(name: catName, icon: icon),
      ),
      title: title,
      titleSpan: highlightSpan(
        title,
        highlight,
        base: titleBase,
        match: highlightStyle(context, titleBase),
      ),
      detail: mirror == null ? detailText : '$detailText · ${mirror.groupName}',
      detailSpan: detailSpan,
      detailColor: overdue ? p.negative : null,
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppMoneyText(minor: r.amountMinor, tone: tone, currency: currency),
          if (ofWhole != null && !hidden) ...[
            const SizedBox(height: AppSpacing.xxs),
            CatPerch.keepOut(
              child: Text(
                ofWhole,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
              ),
            ),
          ],
        ],
      ),
      onTap: () {
        AppHaptics.light();
        openRecordForm(context, type: r.type, existing: r);
      },
    );
  }
}
