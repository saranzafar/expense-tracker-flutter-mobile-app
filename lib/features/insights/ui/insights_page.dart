import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/currency.dart';
import '../../../core/date_range.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/progress_rail.dart';
import '../../../core/widgets/rolling_money.dart' show kHiddenAmountMask;
import '../../../core/widgets/sliding_segment.dart';
import '../../../data/activity_filter.dart';
import '../../../data/insights.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import '../../../shell/home_shell.dart';
import '../../shared/category_glyph.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped_section.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/loading.dart';
import '../../shared/money.dart';
import '../../shared/stat_tile.dart';
import 'spend_bars.dart';

final _month = DateFormat('MMMM');
final _monthShort = DateFormat('MMM');
final _dayMonth = DateFormat('d MMM');
final _weekdayDay = DateFormat('EEE d MMM');

/// Where the money went: Week / Month / Year totals, a scrubbable bar chart,
/// spending by category, and two pattern tiles. Pushed from Home.
///
/// Expenses only (see `lib/data/insights.dart`): income, loans and
/// settlements never count; my share of group splits does.
class InsightsPage extends ConsumerStatefulWidget {
  const InsightsPage({super.key, this.initialPeriod = InsightsPeriod.month});

  final InsightsPeriod initialPeriod;

  @override
  ConsumerState<InsightsPage> createState() => _InsightsPageState();
}

class _InsightsPageState extends ConsumerState<InsightsPage> {
  late InsightsPeriod _period = widget.initialPeriod;

  /// Last good result. `insightsProvider` is autoDispose, so a new period
  /// starts in AsyncLoading; the page keeps this and dims instead of
  /// flashing a skeleton.
  Insights? _last;

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final q = InsightsQuery(_period, now);
    final async = ref.watch(insightsProvider(q));
    if (async.hasValue) _last = async.value;
    final data = async.valueOrNull ?? _last;
    final stale = !async.hasValue;

    final List<Widget> body;
    if (data == null) {
      body = [
        async.hasError
            ? _ErrorCard(onRetry: () => ref.invalidate(insightsProvider(q)))
            : const DelayedVisible(child: SkeletonRows(rows: 5)),
      ];
    } else {
      body = [
        _SpendCard(insights: data),
        if (data.totalMinor > 0) ...[
          const SizedBox(height: AppSpacing.xxl),
          _CategorySection(insights: data),
          const SizedBox(height: AppSpacing.xxl),
          _Patterns(insights: data),
        ],
      ];
    }

    return LargeTitleScaffold(
      title: 'Insights',
      backLabel: 'Home',
      bottomPadding: AppSpacing.xxxl,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          sliver: SliverList.list(
            children: [
              SlidingSegment<InsightsPeriod>(
                options: const [
                  SegmentOption(InsightsPeriod.week, 'Week'),
                  SegmentOption(InsightsPeriod.month, 'Month'),
                  SegmentOption(InsightsPeriod.year, 'Year'),
                ],
                selected: _period,
                onChanged: (v) => setState(() => _period = v),
              ),
              const SizedBox(height: AppSpacing.lg),
              AnimatedOpacity(
                opacity: stale ? 0.55 : 1,
                duration: AppMotion.fast,
                child: DirectionalSwitcher(
                  index: _period.index,
                  child: Column(
                    key: ValueKey(_period),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: body,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Spent in November" / "this week" / "in 2026".
String periodTitle(InsightsQuery q, DateTime now) => switch (q.period) {
      InsightsPeriod.week => q.start == InsightsPeriod.week.startOf(now)
          ? 'Spent this week'
          : 'Spent week of ${_dayMonth.format(q.start)}',
      InsightsPeriod.month => 'Spent in ${_month.format(q.start)}',
      InsightsPeriod.year => 'Spent in ${q.start.year}',
    };

/// What the change chip compares against: "last week", "Oct", "2025".
String previousLabel(InsightsQuery q) => switch (q.period) {
      InsightsPeriod.week => 'last week',
      InsightsPeriod.month => _monthShort.format(q.previousStart),
      InsightsPeriod.year => '${q.previousStart.year}',
    };

class _SpendCard extends ConsumerStatefulWidget {
  const _SpendCard({required this.insights});
  final Insights insights;

  @override
  ConsumerState<_SpendCard> createState() => _SpendCardState();
}

class _SpendCardState extends ConsumerState<_SpendCard> {
  int? _selected;

  @override
  void didUpdateWidget(covariant _SpendCard old) {
    super.didUpdateWidget(old);
    if (old.insights.query != widget.insights.query) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final i = widget.insights;
    final now = ref.watch(clockProvider)();
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    String money(int m) => hidden ? kHiddenAmountMask : formatMoney(m, currency);

    final change = i.changeVsPrevious;
    final sel = _selected;
    final bucket = sel == null || sel >= i.buckets.length ? null : i.buckets[sel];
    String describe(InsightsBucket b) =>
        '${i.query.period == InsightsPeriod.year ? _month.format(b.start) : _weekdayDay.format(b.start)}'
        ' · ${money(b.totalMinor)}';
    final readout = bucket == null ? _rangeLabel(i.query) : describe(bucket);

    return Container(
      decoration: groupedCardDecoration(p),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(periodTitle(i.query, now),
              textAlign: TextAlign.center,
              style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary)),
          const SizedBox(height: AppSpacing.xs),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: AppRollingMoney(
                minor: i.totalMinor,
                style: AppTextStyles.heroMoney,
                semanticsPrefix: periodTitle(i.query, now),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              if (change != null)
                _InkChip(
                  '${change >= 0 ? '▲' : '▼'} ${(change.abs() * 100).round()}% vs ${previousLabel(i.query)}',
                  semantics: '${change >= 0 ? 'Up' : 'Down'} ${(change.abs() * 100).round()} percent '
                      'compared with ${previousLabel(i.query)} at the same point',
                ),
              if (i.daysElapsed > 0)
                _InkChip('avg ${money(i.avgPerDayMinor)}/day'),
            ],
          ),
          if (i.totalMinor == 0) ...[
            const SizedBox(height: AppSpacing.lg),
            const EmptyState(
              icon: AppIcons.noResults,
              compact: true,
              title: 'Nothing spent',
              message: 'Expenses you record in this period show up here.',
            ),
          ] else ...[
            const SizedBox(height: AppSpacing.xl),
            Semantics(
              liveRegion: bucket != null,
              child: Text(readout,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                      color: bucket == null ? p.labelSecondary : p.label,
                      fontWeight: bucket == null ? null : FontWeight.w600)),
            ),
            const SizedBox(height: AppSpacing.sm),
            SpendBars(
              insights: i,
              selected: _selected,
              onSelect: (v) => setState(() => _selected = v),
              describe: (k) => describe(i.buckets[k]),
            ),
          ],
        ],
      ),
    );
  }

  static String _rangeLabel(InsightsQuery q) {
    final last = q.end.subtract(const Duration(days: 1));
    return switch (q.period) {
      InsightsPeriod.year => '${q.start.year} · drag to see a month',
      _ => '${_dayMonth.format(q.start)} – ${_dayMonth.format(last)} · drag to see a day',
    };
  }
}

class _InkChip extends StatelessWidget {
  const _InkChip(this.text, {this.semantics});
  final String text;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      label: semantics,
      excludeSemantics: semantics != null,
      child: Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
        decoration: BoxDecoration(
          color: p.fill,
          borderRadius: BorderRadius.circular(AppRadii.pill),
        ),
        child: Text(text,
            maxLines: 1,
            style: AppTextStyles.caption
                .copyWith(color: p.label, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// Ranked categories with an ink rail relative to the largest. Tap opens
/// Activity filtered to that category and this period.
class _CategorySection extends ConsumerWidget {
  const _CategorySection({required this.insights});
  final Insights insights;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final cats = insights.categories;
    final maxV = cats.isEmpty ? 1 : cats.first.totalMinor;
    return GroupedSection(
      margin: EdgeInsets.zero,
      header: 'By category',
      headerTrailing: Text('tap to filter',
          style: AppTextStyles.caption.copyWith(color: p.labelSecondary)),
      children: [
        for (final c in cats)
          _CategoryRow(
            key: ValueKey(c.categoryId ?? '_none'),
            spend: c,
            fraction: maxV == 0 ? 0 : c.totalMinor / maxV,
            share: insights.totalMinor <= 0
                ? 0
                : c.totalMinor / insights.totalMinor,
            onTap: c.categoryId == null
                ? null
                : () => _openCategory(context, ref, c.categoryId!),
          ),
      ],
    );
  }

  void _openCategory(BuildContext context, WidgetRef ref, String id) {
    AppHaptics.light();
    final q = insights.query;
    ref.read(activityFilterProvider.notifier).request(ActivityFilter.category(
          id,
          range: DateRangeFilter.custom(
              q.start, q.end.subtract(const Duration(microseconds: 1))),
        ));
    Navigator.of(context).popUntil((r) => r.isFirst);
    ref.read(shellNavProvider.notifier).goToTab(ShellTab.records);
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    super.key,
    required this.spend,
    required this.fraction,
    required this.share,
    required this.onTap,
  });

  final CategorySpend spend;
  /// Bar length, relative to the biggest category (visual only).
  final double fraction;

  /// Share of the period's total spend: what a screen reader announces. The
  /// bar's own percentage is relative to the top row, so it is excluded.
  final double share;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final name = spend.name ?? 'Uncategorised';
    final row = Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.snug),
      child: Row(
        children: [
          CategoryGlyph(name: spend.name),
          const SizedBox(width: AppSpacing.snug),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.rowTitle.copyWith(color: p.label)),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    AppMoneyText(minor: spend.totalMinor, showSign: false),
                  ],
                ),
                const SizedBox(height: AppSpacing.tight),
                Semantics(
                  value: '${(share * 100).round()}% of spending',
                  child: ExcludeSemantics(child: ProgressRail(value: fraction)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return MergeSemantics(
      child: Semantics(
        button: true,
        hint: 'Shows these expenses in Activity',
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(onTap: onTap, child: row),
        ),
      ),
    );
  }
}

/// Two pattern tiles: how much of the spending was my share of group splits,
/// and the biggest day.
class _Patterns extends ConsumerWidget {
  const _Patterns({required this.insights});
  final Insights insights;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final i = insights;
    final big = i.biggestDay;
    final pct = (i.groupShare * 100).round();
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: StatTile(
              label: 'Split in groups',
              value: '$pct%',
              note: i.groupMirrorMinor == 0
                  ? 'None of it was shared'
                  : 'your share of group bills',
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: StatTile(
              label: 'Biggest day',
              value: big == null
                  ? '—'
                  : hidden
                      ? kHiddenAmountMask
                      : formatMoney(big.totalMinor, currency),
              note: big == null ? 'No spending yet' : _weekdayDay.format(big.start),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => EmptyState(
        icon: AppIcons.errorOutline,
        boxed: true,
        compact: true,
        title: "Couldn't load insights",
        message: 'Something went wrong reading your records.',
        actionLabel: 'Retry',
        onAction: onRetry,
      );
}
