import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/date_range.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import 'pill_chip.dart';
import '../../core/icons.dart';

class DateRangeBar extends ConsumerWidget {
  const DateRangeBar({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final DateRangeFilter value;
  final ValueChanged<DateRangeFilter> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final earliestAsync = ref.watch(earliestRecordYearProvider);
    final earliest = earliestAsync.maybeWhen(
      data: (y) => y,
      orElse: () => DateTime.now().year,
    );
    final thisYear = DateTime.now().year;
    final selectedYear = calendarYearOf(value);
    final yearForChip = selectedYear ?? thisYear;

    final years = <int>[
      for (int y = thisYear; y >= earliest; y--) y,
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.xs, AppSpacing.xl, AppSpacing.sm),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            PillChip(size: PillSize.compact, 
              label: '1D',
              selected: value == DateRangeFilter.day,
              onTap: () => onChanged(DateRangeFilter.day),
            ),
            const SizedBox(width: AppSpacing.sm),
            PillChip(size: PillSize.compact, 
              label: '1W',
              selected: value == DateRangeFilter.week,
              onTap: () => onChanged(DateRangeFilter.week),
            ),
            const SizedBox(width: AppSpacing.sm),
            PillChip(size: PillSize.compact, 
              label: '1M',
              selected: value == DateRangeFilter.month,
              onTap: () => onChanged(DateRangeFilter.month),
            ),
            const SizedBox(width: AppSpacing.sm),
            PillChip(size: PillSize.compact, 
              label: '1Y',
              selected: value == DateRangeFilter.year,
              onTap: () => onChanged(DateRangeFilter.year),
            ),
            const SizedBox(width: AppSpacing.sm),
            _YearChip(
              year: yearForChip,
              selected: selectedYear != null,
              years: years,
              onPick: (y) => onChanged(DateRangeFilter.calendarYear(y)),
            ),
          ],
        ),
      ),
    );
  }
}

class _YearChip extends StatelessWidget {
  const _YearChip({
    required this.year,
    required this.selected,
    required this.years,
    required this.onPick,
  });
  final int year;
  final bool selected;
  final List<int> years;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: 'Pick year',
      onSelected: onPick,
      itemBuilder: (_) => [
        for (final y in years)
          PopupMenuItem<int>(
            value: y,
            child: Row(
              children: [
                if (y == year && selected)
                  Icon(AppIcons.check, size: AppIconSize.sm, color: context.palette.label)
                else
                  const SizedBox(width: AppSpacing.lg),
                const SizedBox(width: AppSpacing.sm),
                Text('$y'),
              ],
            ),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.tapTarget),
        child: Align(
          widthFactor: 1,
          child: AnimatedContainer(
        duration: AppMotion.fast,
        curve: AppMotion.enter,
        padding: const EdgeInsets.fromLTRB(AppSpacing.cozy, AppSpacing.sm, AppSpacing.sm, AppSpacing.sm),
        // Same recipe as PillChip: neutral fill, ink when selected.
        decoration: BoxDecoration(
          color: selected ? context.palette.label : context.palette.fill,
          borderRadius: BorderRadius.circular(AppRadii.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedDefaultTextStyle(
              duration: AppMotion.fast,
              style: AppTextStyles.rowDetail.copyWith(
                  color: selected ? context.palette.card : context.palette.label,
                  fontWeight: FontWeight.w600),
              child: Text('$year'),
            ),
            Icon(AppIcons.dropdown,
                size: AppIconSize.md,
                color: selected ? context.palette.card : context.palette.label),
          ],
        ),
      ),
        ),
      ),
    );
  }
}
