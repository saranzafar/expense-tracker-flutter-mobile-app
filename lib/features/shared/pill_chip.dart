import 'package:flutter/material.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import '../../core/icons.dart';

/// How dense a [PillChip] is. The app had seven hand-copied chips in three
/// sizes; the sizes survive, the copies don't.
enum PillSize {
  /// Filter sheets: roomy, bold when selected.
  regular,

  /// Form category pickers and the date-range bar.
  compact,

  /// Inline chart period switcher. Dense by design, so it does not get the
  /// 48dp minimum height the others do (that would grow the card header).
  tiny,
}

class _PillSpec {
  const _PillSpec(this.h, this.v, this.border, this.text, this.minHeight);
  final double h;
  final double v;
  final double border;
  final TextStyle text;
  final double minHeight;
}

// Not const: [AppTextStyles] are built from GoogleFonts at runtime.
final _specs = {
  PillSize.regular: _PillSpec(AppSpacing.roomy, AppSpacing.snug, 1.5,
      AppTextStyles.small, AppSpacing.tapTarget),
  PillSize.compact: _PillSpec(AppSpacing.cozy, AppSpacing.sm, 1,
      AppTextStyles.caption, AppSpacing.tapTarget),
  PillSize.tiny: _PillSpec(
      AppSpacing.md, AppSpacing.tight, 1, AppTextStyles.caption, 0),
};

/// A selectable pill. Selected = ink fill with surface text, so it inverts
/// with the theme.
class PillChip extends StatelessWidget {
  const PillChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.size = PillSize.regular,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final PillSize size;

  @override
  Widget build(BuildContext context) {
    final spec = _specs[size]!;
    final regular = size == PillSize.regular;

    final pill = AnimatedContainer(
      duration: AppMotion.fast,
      curve: AppMotion.enter,
      padding: EdgeInsets.symmetric(horizontal: spec.h, vertical: spec.v),
      decoration: BoxDecoration(
        color: selected ? context.ink : Colors.transparent,
        border: Border.all(
          color: selected ? context.ink : context.hairline,
          width: spec.border,
        ),
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: AnimatedDefaultTextStyle(
        duration: AppMotion.fast,
        style: spec.text.copyWith(
          color: selected ? context.surface : context.ink,
          fontWeight: regular
              ? (selected ? FontWeight.w700 : FontWeight.w500)
              : FontWeight.w600,
        ),
        child: Text(label),
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: spec.minHeight > 0
            ? ConstrainedBox(
                constraints: BoxConstraints(minHeight: spec.minHeight),
                child: Center(widthFactor: 1, child: pill),
              )
            : pill,
      ),
    );
  }
}

/// The dashed-feeling "+ Add" companion to a row of [PillChip]s.
class AddPillChip extends StatelessWidget {
  const AddPillChip({
    super.key,
    required this.onTap,
    this.size = PillSize.regular,
  });

  final VoidCallback onTap;
  final PillSize size;

  @override
  Widget build(BuildContext context) {
    final spec = _specs[size]!;
    final regular = size == PillSize.regular;
    final color = regular ? context.inkSubtle : context.inkMuted;

    final pill = Container(
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.cozy, vertical: spec.v),
      decoration: BoxDecoration(
        border: Border.all(color: context.hairline, width: spec.border),
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.add, size: AppIconSize.xs, color: color),
          const SizedBox(width: AppSpacing.xs),
          Text(
            'Add',
            style: spec.text.copyWith(color: color),
          ),
        ],
      ),
    );

    return Semantics(
      button: true,
      label: 'Add category',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: spec.minHeight),
          child: Center(widthFactor: 1, child: pill),
        ),
      ),
    );
  }
}
