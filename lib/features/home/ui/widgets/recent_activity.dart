import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/currency.dart';
import '../../../../core/formatters.dart';
import '../../../../core/haptics.dart';
import '../../../../core/hero.dart';
import '../../../../core/icons.dart';
import '../../../../core/theme.dart';
import '../../../../core/widgets/rolling_money.dart' show kHiddenAmountMask;
import '../../../../data/database.dart';
import '../../../../data/providers.dart';
import '../../../../data/screen_common.dart';
import '../../../../data/settings_repo.dart';
import '../../../records/ui/add_record_sheet.dart';
import '../../../records/ui/record_form_page.dart';
import '../../../shared/app_list_row.dart';
import '../../../shared/category_glyph.dart';
import '../../../shared/empty_state.dart';
import '../../../shared/grouped_section.dart';
import '../../../shared/loading.dart';
import '../../../shared/section_header.dart';
import '../home_nav.dart';
import 'up_next_section.dart' show SeeAllLink;

/// The latest records (`recentRecordsProvider`, 8), one grouped card per day.
class RecentActivitySection extends ConsumerWidget {
  const RecentActivitySection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentRecordsProvider);
    final now = ref.watch(clockProvider)();
    final p = context.palette;

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xs, 0, AppSpacing.xs, 0),
      child: SectionHeader(
        'Recent activity',
        trailing: recent.valueOrNull?.isNotEmpty == true
            ? SeeAllLink(onTap: () => openActivity(context, ref))
            : null,
      ),
    );

    final Widget body = recent.when(
      loading: () => const DelayedVisible(child: SkeletonRows(rows: 4)),
      error: (_, _) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
        child: Text("Couldn't load recent activity. Pull to retry.",
            style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary)),
      ),
      data: (items) {
        if (items.isEmpty) {
          return EmptyState(
            illustration: 'assets/illustrations/track.svg',
            boxed: true,
            compact: true,
            title: 'Nothing tracked yet',
            message: 'Log an expense or income to get started.',
            actionLabel: 'Add first record',
            onAction: () => openAddRecordSheet(context),
          );
        }
        final days = <DateTime, List<RecordRow>>{};
        for (final r in items) {
          (days[dayOf(r.occurredAt)] ??= []).add(r);
        }
        final today = dayOf(now);
        return HeroScope(
          name: 'home',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final e in days.entries)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: GroupedSection(
                    margin: EdgeInsets.zero,
                    header: _dayLabel(e.key, today),
                    children: [
                      for (final r in e.value)
                        HomeRecordRow(key: ValueKey(r.id), record: r),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xxl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, body],
      ),
    );
  }

  static String _dayLabel(DateTime day, DateTime today) {
    final diff = DateTime.utc(today.year, today.month, today.day)
        .difference(DateTime.utc(day.year, day.month, day.day))
        .inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return formatDayHeader(day);
  }
}

/// One record as a grouped row. The sign follows cash direction: income and
/// money borrowed came in ("+"), expenses and money lent went out ("−").
/// Only income is green; borrowed cash is in hand but is a debt, so ink.
class HomeRecordRow extends ConsumerWidget {
  const HomeRecordRow({super.key, required this.record});
  final RecordRow record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final r = record;
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final isLoan = r.type == RecordType.loanGiven || r.type == RecordType.loanTaken;
    final catId = r.categoryId;
    final catName = (isLoan || catId == null)
        ? null
        : ref.watch(categoryMapProvider.select((m) => m[catId]))?.name;

    final title = isLoan
        ? (r.counterparty?.trim().isNotEmpty == true
            ? r.counterparty!.trim()
            : (r.type == RecordType.loanTaken ? 'Loan taken' : 'Loan given'))
        : (r.description?.trim().isNotEmpty == true
            ? r.description!.trim()
            : (r.type == RecordType.expense ? 'Expense' : 'Income'));
    final detail = switch (r.type) {
      RecordType.loanGiven => 'You lent',
      RecordType.loanTaken => 'You borrowed',
      _ => [
          catName ?? (r.type == RecordType.income ? 'Income' : 'Uncategorised'),
          if (r.groupExpenseId != null) 'Group split',
        ].join(' · '),
    };
    final cashIn = r.type == RecordType.income || r.type == RecordType.loanTaken;
    final money = formatMoney(r.amountMinor, currency);
    final amount = hidden ? kHiddenAmountMask : '${cashIn ? '+' : '−'} $money';

    final heroTag = HeroTags.record(HeroScope.maybeOf(context), r.id);
    final IconData? icon = switch (r.type) {
      RecordType.loanGiven => AppIcons.loanGiven,
      RecordType.loanTaken => AppIcons.loanTaken,
      _ => catName == null
          ? (r.type == RecordType.expense ? AppIcons.expense : AppIcons.income)
          : null,
    };

    return AppListRow(
      leading: MaybeHero(
        tag: heroTag,
        child: CategoryGlyph(name: catName, icon: icon),
      ),
      title: title,
      detail: detail,
      amount: amount,
      amountColor: r.type == RecordType.income ? p.positive : p.label,
      semanticLabel:
          '$title, $detail, ${hidden ? 'amount hidden' : '${cashIn ? 'plus' : 'minus'} $money'}',
      onTap: () {
        AppHaptics.light();
        openRecordForm(context, type: r.type, existing: r);
      },
    );
  }
}
