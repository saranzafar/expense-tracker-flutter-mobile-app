import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/haptics.dart';
import '../../../core/theme.dart';
import '../../../data/insights.dart';

final _weekday = DateFormat('EEEEE');
final _monthInitial = DateFormat('MMMMM');

/// The daily (week, month) or monthly (year) spending bars with scrub.
///
/// Shades of ink only: every bar is labelTertiary except the three biggest
/// and the one under the finger, which are ink. Dragging across the chart
/// moves the selection with one selection tick per bar crossed; the caller
/// shows the value. Hit-testing is done here, by column, rather than through
/// fl_chart's touch layer, so a finger anywhere in a column (above a short
/// bar too) selects it.
class SpendBars extends StatelessWidget {
  const SpendBars({
    super.key,
    required this.insights,
    required this.selected,
    required this.onSelect,
    this.describe,
  });

  final Insights insights;
  final int? selected;
  final ValueChanged<int?> onSelect;

  /// What a screen reader hears for bar [index] ("Tue 3 · Rs 1,200"). The
  /// chart is one adjustable node: swipe up / down steps through the bars,
  /// since TalkBack users cannot perform the drag.
  final String Function(int index)? describe;

  static const double chartHeight = 120;

  /// Indexes of the (up to) three largest non-zero buckets.
  static Set<int> topThree(List<InsightsBucket> b) {
    final idx = [for (var i = 0; i < b.length; i++) if (b[i].totalMinor > 0) i]
      ..sort((x, y) => b[y].totalMinor.compareTo(b[x].totalMinor));
    return idx.take(3).toSet();
  }

  /// Which bars get an axis label: every one for week and year, 1 / 15 /
  /// last day for a month.
  static bool _labelled(InsightsPeriod period, int i, int n) =>
      period != InsightsPeriod.month || i == 0 || i == 14 || i == n - 1;

  static String _axisLabel(InsightsPeriod period, InsightsBucket b) =>
      switch (period) {
        InsightsPeriod.week => _weekday.format(b.start),
        InsightsPeriod.month => '${b.start.day}',
        InsightsPeriod.year => _monthInitial.format(b.start),
      };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Colours and styles are resolved here, before the chart data is built:
    // fl_chart builders must never read `context` (the _dependents crash).
    // The accent marks the emphasised bars; the rest stay neutral grey.
    final ink = p.chartRamp[1];
    final faint = p.labelTertiary;
    final empty = p.hairline;
    final axisStyle = AppTextStyles.caption.copyWith(color: p.labelSecondary);

    final buckets = insights.buckets;
    final n = buckets.length;
    final top = topThree(buckets);
    final maxV = buckets.fold<int>(0, (m, b) => b.totalMinor > m ? b.totalMinor : m);
    // Chart geometry only (not money arithmetic): a double axis scale.
    final maxY = maxV == 0 ? 1.0 : maxV.toDouble();

    return LayoutBuilder(builder: (context, c) {
      final width = c.maxWidth;
      final slot = width / n;
      final barWidth = (slot * 0.62).clamp(2.0, 18.0);
      // A day with nothing still gets a 2% stub, so the axis reads as days.
      final stub = maxY * 0.02;

      int? indexAt(double dx) {
        if (dx < 0 || dx > width) return null;
        return (dx / slot).floor().clamp(0, n - 1);
      }

      String spoken(int i) =>
          describe?.call(i) ?? _axisLabel(insights.query.period, buckets[i]);

      /// The bar one step from the selection (the first / last bar when
      /// nothing is selected yet); null at either end.
      int? step(int by) {
        if (n == 0) return null;
        final s = selected;
        if (s == null) return by > 0 ? 0 : n - 1;
        final next = s + by;
        return next < 0 || next >= n ? null : next;
      }

      void select(double dx) {
        final i = indexAt(dx);
        if (i != null && i != selected) {
          AppHaptics.selection();
          onSelect(i);
        }
      }

      final chart = BarChart(
        BarChartData(
          maxY: maxY,
          minY: 0,
          alignment: BarChartAlignment.spaceAround,
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: const FlTitlesData(show: false),
          barTouchData: BarTouchData(enabled: false),
          barGroups: [
            for (var i = 0; i < n; i++)
              BarChartGroupData(x: i, barRods: [
                BarChartRodData(
                  toY: buckets[i].totalMinor == 0
                      ? stub
                      : buckets[i].totalMinor.toDouble(),
                  width: barWidth,
                  color: buckets[i].totalMinor == 0
                      ? empty
                      : (i == selected || top.contains(i)) ? ink : faint,
                  borderRadius: BorderRadius.circular(AppRadii.handle),
                ),
              ]),
          ],
        ),
        duration: Duration.zero,
      );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            label: insights.query.period == InsightsPeriod.year
                ? 'Spending by month'
                : 'Spending by day',
            value: selected == null ? 'None selected' : spoken(selected!),
            increasedValue: step(1) == null ? null : spoken(step(1)!),
            decreasedValue: step(-1) == null ? null : spoken(step(-1)!),
            onIncrease: step(1) == null ? null : () => onSelect(step(1)),
            onDecrease: step(-1) == null ? null : () => onSelect(step(-1)),
            child: ExcludeSemantics(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => select(d.localPosition.dx),
                onHorizontalDragStart: (d) => select(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => select(d.localPosition.dx),
                child: SizedBox(
                  height: chartHeight,
                  child: RepaintBoundary(child: chart),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          ExcludeSemantics(
            child: SizedBox(
              height: AppSpacing.lg * MediaQuery.textScalerOf(context).scale(1),
              child: Stack(
                children: [
                  for (var i = 0; i < n; i++)
                    if (_labelled(insights.query.period, i, n))
                      Align(
                        alignment: Alignment(-1 + 2 * (i + 0.5) / n, 0),
                        child: Text(_axisLabel(insights.query.period, buckets[i]),
                            maxLines: 1, style: axisStyle),
                      ),
                ],
              ),
            ),
          ),
        ],
      );
    });
  }
}
