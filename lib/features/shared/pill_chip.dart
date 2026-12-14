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

// Not const: the text styles are built from a font loader at runtime.
// `border` is unused since r3 (chips are fills, not outlines) but kept so the
// spec still documents each size in one row.
final _specs = {
  PillSize.regular: _PillSpec(AppSpacing.lg, AppSpacing.snug, 0,
      AppTextStyles.rowDetail, AppSpacing.tapTarget),
  PillSize.compact: _PillSpec(AppSpacing.md, AppSpacing.sm, 0,
      AppTextStyles.rowDetail, AppSpacing.tapTarget),
  PillSize.tiny: _PillSpec(
      AppSpacing.md, AppSpacing.tight, 0, AppTextStyles.caption, 0),
};

/// A selectable pill. r3: unselected = neutral fill with ink text, selected =
/// ink fill with card-coloured text, so it inverts with the theme. Never
/// green: green means money in this app.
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
    final p = context.palette;

    final pill = AnimatedContainer(
      duration: AppMotion.fast,
      curve: AppMotion.enter,
      padding: EdgeInsets.symmetric(horizontal: spec.h, vertical: spec.v),
      decoration: BoxDecoration(
        color: selected ? p.primary : p.fill,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: AnimatedDefaultTextStyle(
        duration: AppMotion.fast,
        // One weight for both states so selecting never re-flows the row.
        style: spec.text.copyWith(
          color: selected ? p.onPrimary : p.label,
          fontWeight: FontWeight.w600,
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
    final p = context.palette;
    // labelSecondary, not the placeholder grey: it is a real action and has
    // to clear 4.5:1.
    final color = p.labelSecondary;

    final pill = Container(
      padding: EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: spec.v),
      decoration: BoxDecoration(
        border: Border.all(color: p.hairline),
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.add, size: AppIconSize.xs, color: color),
          const SizedBox(width: AppSpacing.xs),
          Text(
            'Add',
            style: spec.text.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );

    return Semantics(
      button: true,
      label: 'Add category',
      excludeSemantics: true,
      onTap: onTap,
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
