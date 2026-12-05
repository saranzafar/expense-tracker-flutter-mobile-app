import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/date_range.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../records/ui/add_record_sheet.dart';
import '../../shared/app_list_row.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped_section.dart';
import '../../shared/loading.dart';
import '../../shared/money.dart';
import '../../shared/stat_tile.dart';
import '../../money/ui/money_common.dart';
import 'loan_row.dart';

LoansQuery _query({required bool returned, String? query}) => LoansQuery(
  returned: returned,
  type: LoanTypeFilter.all,
  range: DateRangeFilter.all,
  query: query,
);

/// The Loans half of the Money tab: two StatTiles, then "Owed to you" and
/// "You owe" sections of open loans, then the settled ones behind a row.
///
/// The tiles sum **outstanding** (principal − repaid), read straight from
/// `dashboardStatsProvider` so they are the same numbers Home shows (audit
/// fix #2: the old board summed principal and disagreed with Home). They
/// ignore the search query on purpose: a search narrows the rows, not what
/// you are owed.
class LoansBoard extends ConsumerStatefulWidget {
  const LoansBoard({super.key, this.query});

  /// Normalised search text, or null.
  final String? query;

  @override
  ConsumerState<LoansBoard> createState() => _LoansBoardState();
}

class _LoansBoardState extends ConsumerState<LoansBoard> {
  bool _showSettled = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final q = widget.query;
    final allOpen = ref.watch(loansProvider(_query(returned: false)));
    final open = q == null
        ? allOpen
        : ref.watch(loansProvider(_query(returned: false, query: q)));
    final settled = ref.watch(loansProvider(_query(returned: true, query: q)));
    final repaid = ref.watch(loanRepaidTotalsProvider).valueOrNull ?? const {};
    final stats = ref.watch(dashboardStatsProvider).valueOrNull;
    final now = ref.watch(clockProvider)();

    if (open.hasError || settled.hasError) {
      return Padding(
        key: const ValueKey('loans-error'),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: EmptyState(
          icon: AppIcons.errorOutline,
          title: "Couldn't load your loans",
          message: 'Your data is safe on this phone. Try again.',
          actionLabel: 'Retry',
          onAction: () => ref.invalidate(loansProvider),
          compact: true,
        ),
      );
    }
    if (!open.hasValue || !settled.hasValue || !allOpen.hasValue) {
      return const DelayedVisible(
        key: ValueKey('loans-loading'),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          child: SkeletonRows(rows: 4),
        ),
      );
    }

    int left(RecordRow r) => loanOutstanding(r, repaid[r.id] ?? 0);

    // Open rows: still owed. A loan with nothing left but no settled mark
    // (its principal was edited below what was repaid) reads as settled.
    final rows = open.value!;
    final owed = [
      for (final r in rows)
        if (r.type == RecordType.loanGiven && left(r) > 0) r,
    ]..sort((a, b) => _urgency(a, b, now));
    final owe = [
      for (final r in rows)
        if (r.type == RecordType.loanTaken && left(r) > 0) r,
    ]..sort((a, b) => _urgency(a, b, now));
    final done = [
      ...settled.value!,
      for (final r in rows)
        if (left(r) == 0) r,
    ];

    if (owed.isEmpty && owe.isEmpty && done.isEmpty) {
      return Padding(
        key: const ValueKey('loans-empty'),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xxl,
          AppSpacing.lg,
          0,
        ),
        child: q != null
            ? EmptyState(
                icon: AppIcons.noResults,
                title: 'No loans match "$q"',
                message: 'Try a different name or note.',
                compact: true,
              )
            : EmptyState(
                icon: AppIcons.loans,
                title: 'No loans yet',
                message:
                    'When you lend or borrow money, it shows up here '
                    'with what is still owed.',
                actionLabel: 'Add a loan',
                onAction: () => openAddRecordSheet(
                  context,
                  initialType: RecordType.loanGiven,
                ),
                compact: true,
              ),
      );
    }

    // Tile notes come from the unfiltered open list, like the values.
    final everyOpen = allOpen.value!.where((r) => left(r) > 0).toList();
    final owedPeople = _people(everyOpen, RecordType.loanGiven);
    final owePeople = _people(everyOpen, RecordType.loanTaken);
    final oweOverdue = everyOpen
        .where(
          (r) =>
              r.type == RecordType.loanTaken &&
              (loanDue(r, now)?.overdue ?? false),
        )
        .length;
    final owedOverdue = everyOpen
        .where(
          (r) =>
              r.type == RecordType.loanGiven &&
              (loanDue(r, now)?.overdue ?? false),
        )
        .length;
    final owedMinor = stats?.outstandingLoanMinor ?? 0;
    final oweMinor = stats?.outstandingBorrowedMinor ?? 0;

    return Column(
      key: const ValueKey('loans-board'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: StatTile(
                  label: 'Owed to you',
                  valueWidget: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: AppRollingMoney(
                      minor: owedMinor,
                      style: AppTextStyles.title,
                      color: owedMinor > 0 ? p.positive : p.label,
                      semanticsPrefix: 'Owed to you',
                    ),
                  ),
                  note: owedOverdue > 0
                      ? '$owedOverdue overdue'
                      : _peopleNote(owedPeople),
                  noteColor: owedOverdue > 0 ? p.negative : null,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: StatTile(
                  label: 'You owe',
                  valueWidget: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: AppRollingMoney(
                      minor: oweMinor,
                      style: AppTextStyles.title,
                      color: oweMinor > 0 ? p.negative : p.label,
                      semanticsPrefix: 'You owe',
                    ),
                  ),
                  note: oweOverdue > 0
                      ? '$oweOverdue overdue'
                      : _peopleNote(owePeople),
                  noteColor: oweOverdue > 0 ? p.negative : null,
                ),
              ),
            ],
          ),
        ),
        if (owed.isEmpty && owe.isEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          Text(
            q == null ? 'Nothing outstanding' : 'No open loans match "$q"',
            textAlign: TextAlign.center,
            style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
          ),
        ],
        if (owed.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          GroupedSection(
            header: 'Owed to you',
            children: [
              for (final r in owed)
                LoanRow(
                  key: ValueKey(r.id),
                  loan: r,
                  repaidMinor: repaid[r.id] ?? 0,
                ),
            ],
          ),
        ],
        if (owe.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          GroupedSection(
            header: 'You owe',
            children: [
              for (final r in owe)
                LoanRow(
                  key: ValueKey(r.id),
                  loan: r,
                  repaidMinor: repaid[r.id] ?? 0,
                ),
            ],
          ),
        ],
        if (done.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          AnimatedSize(
            duration: AppMotion.resolve(context, AppMotion.height),
            curve: AppMotion.heightCurve,
            alignment: Alignment.topCenter,
            child: GroupedSection(
              header: 'Settled',
              children: [
                if (_showSettled)
                  for (final r in done)
                    SettledLoanRow(key: ValueKey(r.id), loan: r),
                AppListRow(
                  title: _showSettled
                      ? 'Hide settled loans'
                      : 'Show ${done.length} settled '
                            '${done.length == 1 ? 'loan' : 'loans'}',
                  showChevron: !_showSettled,
                  onTap: () => setState(() => _showSettled = !_showSettled),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Overdue first, then the nearest due date, then undated newest first.
  static int _urgency(RecordRow a, RecordRow b, DateTime now) {
    final ao = loanDue(a, now)?.overdue ?? false;
    final bo = loanDue(b, now)?.overdue ?? false;
    if (ao != bo) return ao ? -1 : 1;
    final ad = a.expectedReturnAt, bd = b.expectedReturnAt;
    if (ad != null && bd != null) return ad.compareTo(bd);
    if (ad != null) return -1;
    if (bd != null) return 1;
    return b.occurredAt.compareTo(a.occurredAt);
  }

  static int _people(List<RecordRow> rows, RecordType type) => {
    for (final r in rows)
      if (r.type == type) personKey(loanPersonName(r)),
  }.length;

  static String _peopleNote(int n) => switch (n) {
    0 => 'Nothing open',
    1 => '1 person',
    _ => '$n people',
  };
}
