import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/currency.dart';
import '../../../../core/theme.dart';
import '../../../../core/widgets/rolling_money.dart' show kHiddenAmountMask;
import '../../../cat/ui/cat_perch.dart';
import '../../../../data/features.dart';
import '../../../../data/insights.dart';
import '../../../../data/settings_repo.dart';
import '../../../shared/grouped_section.dart';
import '../home_nav.dart';
import 'up_next_section.dart' show SeeAllLink;

final _monthName = DateFormat('MMMM');

/// "December so far": a small donut of this month's spending in shades of
/// ink (top three categories and the rest) beside its legend. Tap → Insights.
/// Absent until something has been spent this month.
class MonthDonutSection extends ConsumerWidget {
  const MonthDonutSection({super.key});

  static const double _size = 96;
  static const double _ring = 14;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(featureAvailabilityProvider.select((f) => f.insights))) {
      return const SizedBox.shrink();
    }
    final m = ref.watch(monthSoFarProvider).valueOrNull;
    if (m == null || m.totalMinor <= 0) return const SizedBox.shrink();
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final p = context.palette;

    // Colours are read here, before any fl_chart object exists: the chart
    // builders must never touch `context` (the known _dependents crash).
    final shades = [p.chartRamp[0], p.chartRamp[1], p.chartRamp[2]];
    final otherShade = p.hairline;
    final slices = <(String, int, Color)>[
      for (var i = 0; i < m.top.length; i++)
        (m.top[i].name ?? 'Uncategorised', m.top[i].totalMinor, shades[i]),
      if (m.otherMinor > 0) ('Other', m.otherMinor, otherShade),
    ];

    String amount(int minor) =>
        hidden ? kHiddenAmountMask : formatMoney(minor, currency);
    final title = '${_monthName.format(m.monthStart)} so far';

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xxl),
      child: GroupedSection(
        margin: EdgeInsets.zero,
        header: title,
        headerTrailing:
            SeeAllLink(label: 'Insights', onTap: () => openInsights(context)),
        children: [
          Semantics(
            container: true,
            button: true,
            label: '$title, spent ${amount(m.totalMinor)}. '
                '${slices.map((s) => '${s.$1} ${amount(s.$2)}').join(', ')}. Opens Insights',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => openInsights(context),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  children: [
                    SizedBox.square(
                      dimension: _size,
                      child: RepaintBoundary(
                        child: PieChart(
                          PieChartData(
                            startDegreeOffset: -90,
                            sectionsSpace: 2,
                            centerSpaceRadius: _size / 2 - _ring,
                            pieTouchData: PieTouchData(enabled: false),
                            sections: [
                              for (final s in slices)
                                PieChartSectionData(
                                  value: s.$2.toDouble(),
                                  color: s.$3,
                                  radius: _ring,
                                  showTitle: false,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xl),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CatPerch.keepOut(
                            child: Text(
                              amount(m.totalMinor),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  AppTextStyles.title.copyWith(color: p.label),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          for (final s in slices)
                            Padding(
                              padding:
                                  const EdgeInsets.only(top: AppSpacing.xxs),
                              child: Row(
                                children: [
                                  Container(
                                    width: AppSpacing.sm,
                                    height: AppSpacing.sm,
                                    decoration: BoxDecoration(
                                      color: s.$3,
                                      borderRadius:
                                          BorderRadius.circular(AppRadii.handle),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.tight),
                                  Expanded(
                                    child: Align(
                                      alignment:
                                          AlignmentDirectional.centerStart,
                                      child: CatPerch.keepOut(
                                        child: Text(
                                          s.$1,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTextStyles.rowDetail
                                              .copyWith(
                                                color: p.labelSecondary,
                                              ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  CatPerch.keepOut(
                                    child: Text(
                                      amount(s.$2),
                                      maxLines: 1,
                                      style: AppTextStyles.rowDetail
                                          .copyWith(color: p.label),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
