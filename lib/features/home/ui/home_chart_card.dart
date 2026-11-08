import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/chart_data.dart';
import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';


class HomeChartCard extends ConsumerStatefulWidget {
  const HomeChartCard({super.key});

  @override
  ConsumerState<HomeChartCard> createState() => HomeChartCardState();
}

class HomeChartCardState extends ConsumerState<HomeChartCard> {
  ChartPeriod? _period = ChartPeriod.month; // null = custom
  DateTimeRange? _customRange;

  // Legend visibility — tap a chip to hide/show its line. Never both off.
  bool _showIncome = true;
  bool _showExpense = true;

  bool get _isCustom => _period == null;

  void _toggleSeries({required bool income}) {
    setState(() {
      if (income) {
        // Refuse to hide the last visible line.
        if (_showIncome && !_showExpense) return;
        _showIncome = !_showIncome;
      } else {
        if (_showExpense && !_showIncome) return;
        _showExpense = !_showExpense;
      }
    });
  }

  bool get _useMonthly {
    if (_period == ChartPeriod.year) return true;
    if (_customRange != null) return _customRange!.duration.inDays > 90;
    return false;
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: now,
      initialDateRange: _customRange ??
          DateTimeRange(
            start: now.subtract(const Duration(days: 29)),
            end: now,
          ),
    );
    if (picked != null && mounted) {
      setState(() {
        _period = null;
        _customRange = picked;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);

    // Resolve chart data from the correct provider
    final AsyncValue<List<ChartPoint>> chartAsync;
    if (_period != null) {
      chartAsync = ref.watch(chartDataProvider(_period!));
    } else if (_customRange != null) {
      chartAsync = ref.watch(customChartDataProvider(ChartDateRange(
        from: _customRange!.start,
        to: _customRange!.end,
      )));
    } else {
      chartAsync = const AsyncData([]);
    }

    // Compute totals from loaded chart points
    final points = chartAsync.valueOrNull ?? [];
    final totalIncome =
        points.fold<int>(0, (s, p) => s + p.income.toInt());
    final totalExpense =
        points.fold<int>(0, (s, p) => s + p.expense.toInt());
    final net = totalIncome - totalExpense;
    final hasTotals =
        chartAsync.hasValue && (totalIncome > 0 || totalExpense > 0);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.cardSurface,
        border: Border.all(color: context.hairline),
        borderRadius: BorderRadius.circular(AppRadii.card),
        boxShadow: context.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header: title row ────────────────────────────────────────
          Text('OVERVIEW',
              style: AppTextStyles.overline.copyWith(color: context.inkSubtle)),
          const SizedBox(height: 12),
          // ── Period chips (scrollable to handle long custom label) ────
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _PeriodChip(
                  label: '1W',
                  selected: _period == ChartPeriod.week,
                  onTap: () => setState(() {
                    _period = ChartPeriod.week;
                    _customRange = null;
                  }),
                ),
                const SizedBox(width: 6),
                _PeriodChip(
                  label: '1M',
                  selected: _period == ChartPeriod.month,
                  onTap: () => setState(() {
                    _period = ChartPeriod.month;
                    _customRange = null;
                  }),
                ),
                const SizedBox(width: 6),
                _PeriodChip(
                  label: '1Y',
                  selected: _period == ChartPeriod.year,
                  onTap: () => setState(() {
                    _period = ChartPeriod.year;
                    _customRange = null;
                  }),
                ),
                const SizedBox(width: 6),
                _PeriodChip(
                  label: _isCustom && _customRange != null
                      ? '${formatShortDate(_customRange!.start)} – ${formatShortDate(_customRange!.end)}'
                      : 'Custom',
                  selected: _isCustom,
                  onTap: _pickCustomRange,
                ),
              ],
            ),
          ),

          // ── Totals row ───────────────────────────────────────────────
          AnimatedSize(
            duration: AppMotion.med,
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: hasTotals
                ? Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Row(
                      children: [
                        _TotalStat(
                          label: 'Income',
                          minor: totalIncome,
                          currency: currency,
                          color: context.palette.accent,
                          icon: Icons.arrow_downward_rounded,
                        ),
                        Container(
                          width: 1,
                          height: 32,
                          color: context.hairline,
                          margin:
                              const EdgeInsets.symmetric(horizontal: 14),
                        ),
                        _TotalStat(
                          label: 'Expense',
                          minor: totalExpense,
                          currency: currency,
                          color: context.palette.dangerContent,
                          icon: Icons.arrow_upward_rounded,
                        ),
                        const Spacer(),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('Net',
                                style: AppTextStyles.caption
                                    .copyWith(color: context.inkSubtle, fontSize: 11)),
                            const SizedBox(height: 2),
                            Text(
                              '${net >= 0 ? '+' : '−'} ${formatMoney(net.abs(), currency)}',
                              style: AppTextStyles.caption.copyWith(
                                color: net >= 0
                                    ? context.palette.accent
                                    : context.palette.dangerContent,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),

          // ── Chart ────────────────────────────────────────────────────
          const SizedBox(height: 20),
          SizedBox(
            height: 160,
            child: chartAsync.when(
              skipLoadingOnReload: true,
              loading: () => Center(
                child: CircularProgressIndicator(
                    color: context.palette.accent, strokeWidth: 2),
              ),
              error: (e, _) => const SizedBox.shrink(),
              data: (pts) {
                final allZero =
                    pts.every((p) => p.income == 0 && p.expense == 0);
                if (allZero || pts.isEmpty) {
                  return Center(
                    child: Text('No data for this period',
                        style: AppTextStyles.caption
                            .copyWith(color: context.inkMuted)),
                  );
                }
                return _LineChart(
                  points: pts,
                  useMonthly: _useMonthly,
                  currency: currency,
                  showIncome: _showIncome,
                  showExpense: _showExpense,
                );
              },
            ),
          ),

          // ── Legend ───────────────────────────────────────────────────
          const SizedBox(height: 16),
          Row(
            children: [
              _Legend(
                color: context.palette.accent,
                label: 'Income',
                enabled: _showIncome,
                onTap: () => _toggleSeries(income: true),
              ),
              const SizedBox(width: 16),
              _Legend(
                color: context.palette.dangerContent,
                label: 'Expense',
                enabled: _showExpense,
                onTap: () => _toggleSeries(income: false),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TotalStat extends StatelessWidget {
  const _TotalStat({
    required this.label,
    required this.minor,
    required this.currency,
    required this.color,
    required this.icon,
  });
  final String label;
  final int minor;
  final CurrencyOption currency;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 10, color: color),
            const SizedBox(width: 3),
            Text(label,
                style: AppTextStyles.caption
                    .copyWith(color: context.inkSubtle, fontSize: 11)),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          formatMoney(minor, currency),
          style: AppTextStyles.caption.copyWith(
              color: color, fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ],
    );
  }
}

class _PeriodChip extends StatelessWidget {
  const _PeriodChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppMotion.fast,
        curve: AppMotion.enter,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? context.ink : Colors.transparent,
          borderRadius: BorderRadius.circular(100),
          border: Border.all(
              color: selected ? context.ink : context.hairline),
        ),
        child: AnimatedDefaultTextStyle(
          duration: AppMotion.fast,
          style: AppTextStyles.caption.copyWith(
            color: selected ? context.surface : context.ink,
            fontWeight: FontWeight.w600,
            fontSize: 12,
          ),
          child: Text(label),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.color,
    required this.label,
    this.enabled = true,
    this.onTap,
  });
  final Color color;
  final String label;
  final bool enabled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedOpacity(
        duration: AppMotion.med,
        opacity: enabled ? 1.0 : 0.4,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: enabled ? color : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(color: color, width: 1.5),
              ),
            ),
            const SizedBox(width: 6),
            Text(label,
                style: AppTextStyles.caption
                    .copyWith(color: context.inkMuted)),
          ],
        ),
      ),
    );
  }
}

class _LineChart extends StatelessWidget {
  const _LineChart({
    required this.points,
    required this.useMonthly,
    required this.currency,
    this.showIncome = true,
    this.showExpense = true,
  });
  final List<ChartPoint> points;
  final bool useMonthly;
  final CurrencyOption currency;
  final bool showIncome;
  final bool showExpense;

  @override
  Widget build(BuildContext context) {
    final inkMuted = context.inkMuted;
    final inkColor = context.ink;

    final incomeSpots = <FlSpot>[];
    final expenseSpots = <FlSpot>[];
    for (var i = 0; i < points.length; i++) {
      incomeSpots.add(FlSpot(i.toDouble(), points[i].income / 100));
      expenseSpots.add(FlSpot(i.toDouble(), points[i].expense / 100));
    }

    // Rescale the Y-axis to only the visible series, so the remaining line
    // expands to fill the card when one is toggled off.
    final maxVal = points.fold<double>(0.0, (m, p) {
      double v = 0;
      if (showIncome && p.income > v) v = p.income;
      if (showExpense && p.expense > v) v = p.expense;
      return v > m ? v : m;
    }) /
        100;
    final maxY = maxVal == 0 ? 100.0 : (maxVal * 1.25).ceilToDouble();

    // Series list, in draw order, tracking which is income for the tooltip.
    final bars = <LineChartBarData>[];
    final barIsIncome = <bool>[];

    String bottomLabel(int idx) {
      if (idx < 0 || idx >= points.length) return '';
      final d = points[idx].date;
      if (useMonthly) {
        const months = [
          'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
          'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
        ];
        return months[d.month - 1];
      } else if (points.length <= 7) {
        const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
        return days[d.weekday - 1];
      } else {
        if (idx % 5 != 0) return '';
        return '${d.day}';
      }
    }

    if (showIncome) {
      bars.add(LineChartBarData(
        spots: incomeSpots,
        isCurved: true,
        preventCurveOverShooting: true,
        color: context.palette.accent,
        barWidth: 2,
        dotData: const FlDotData(show: false),
        belowBarData: BarAreaData(
          show: true,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              context.palette.accent.withValues(alpha: 0.15),
              context.palette.accent.withValues(alpha: 0.0),
            ],
          ),
        ),
      ));
      barIsIncome.add(true);
    }
    if (showExpense) {
      bars.add(LineChartBarData(
        spots: expenseSpots,
        isCurved: true,
        preventCurveOverShooting: true,
        color: context.palette.dangerContent,
        barWidth: 2,
        dotData: const FlDotData(show: false),
        belowBarData: BarAreaData(
          show: true,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              context.palette.dangerContent.withValues(alpha: 0.06),
              context.palette.dangerContent.withValues(alpha: 0.0),
            ],
          ),
        ),
      ));
      barIsIncome.add(false);
    }

    return LineChart(
      LineChartData(
        minY: 0,
        maxY: maxY,
        clipData: const FlClipData.all(),
        lineBarsData: bars,
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: 1,
              reservedSize: 24,
              getTitlesWidget: (value, meta) {
                final label = bottomLabel(value.toInt());
                if (label.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    label,
                    style: AppTextStyles.caption
                        .copyWith(color: inkMuted, fontSize: 10),
                  ),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => inkColor,
            getTooltipItems: (spots) => spots.map((s) {
              final isIncome = s.barIndex >= 0 && s.barIndex < barIsIncome.length
                  ? barIsIncome[s.barIndex]
                  : true;
              final amount = (s.y * 100).round();
              return LineTooltipItem(
                '${isIncome ? '↑' : '↓'} ${formatMoney(amount, currency)}',
                AppTextStyles.caption.copyWith(
                  color: isIncome ? context.palette.accent : context.palette.dangerContent,
                  fontWeight: FontWeight.w700,
                ),
              );
            }).toList(),
          ),
          handleBuiltInTouches: true,
        ),
      ),
    );
  }
}
