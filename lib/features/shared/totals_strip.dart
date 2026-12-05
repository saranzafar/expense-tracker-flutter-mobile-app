import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'grouped_section.dart';
import '../../core/icons.dart';

/// One labeled figure inside a [SummaryBoard] — an icon, a caption and a value.
/// [color] tints the icon and the value only; it should carry meaning
/// (positive / negative / ink), and the label says the same thing in words.
class BoardStat {
  const BoardStat({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
}

/// The three-figure summary board used above the Records, Loans and Projects
/// lists: two stats on the left, a right-aligned emphasis stat (Net / Remaining).
///
/// Extracted from the original Records `_TotalsStrip` so every screen shares one
/// look and one place to change it.
class SummaryBoard extends StatelessWidget {
  const SummaryBoard({
    super.key,
    required this.left,
    required this.middle,
    required this.rightLabel,
    required this.rightValue,
    required this.rightColor,
    this.padding = const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.xs),
  });

  final BoardStat left;
  final BoardStat middle;
  final String rightLabel;
  final String rightValue;
  final Color rightColor;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: padding,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.md),
        decoration: groupedCardDecoration(p),
        // IntrinsicHeight is safe here: one fixed three-cell row, laid out
        // once, never inside a lazy list. It lets the separator match the
        // stats' height at any text scale instead of a fixed 32dp.
        child: IntrinsicHeight(
          child: Row(
            children: [
              Flexible(child: _StatItem(stat: left)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.cozy),
                child: SizedBox(
                  width: kHairlineWidth,
                  child: ColoredBox(color: p.hairline),
                ),
              ),
              Flexible(child: _StatItem(stat: middle)),
              const SizedBox(width: AppSpacing.md),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(rightLabel,
                      maxLines: 1,
                      style: AppTextStyles.caption.copyWith(color: p.labelSecondary)),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    rightValue,
                    maxLines: 1,
                    style: AppTextStyles.amount.copyWith(color: rightColor),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({required this.stat});
  final BoardStat stat;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(stat.icon, size: AppIconSize.xxs, color: stat.color),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(stat.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(color: p.labelSecondary)),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xxs),
        Text(stat.value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.amount.copyWith(color: stat.color)),
      ],
    );
  }
}
