import 'package:flutter/material.dart';

import '../../core/motion.dart';
import '../../core/theme.dart';
import '../cat/ui/cat_perch.dart';
import 'grouped_section.dart';

/// A bento tile: a label, one value and a one-line note (Home's 2×2 grid, the
/// Loans "Owed to you" / "You owe" pair).
///
/// Colour only for meaning: [valueColor] is for money direction (positive /
/// negative), never decoration, and the note or label must carry the same
/// meaning in words. [badge] sits top-right (a "3 due" chip, a glyph).
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    this.value,
    this.valueWidget,
    this.valueColor,
    this.note,
    this.noteColor,
    this.badge,
    this.onTap,
    this.semanticLabel,
    this.bare = false,
  }) : assert(value != null || valueWidget != null,
            'a stat tile needs a value');

  final String label;

  /// Already-formatted value. Use [valueWidget] for a `RollingMoney`.
  final String? value;
  final Widget? valueWidget;
  final Color? valueColor;
  final String? note;
  final Color? noteColor;
  final Widget? badge;
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// No card of its own: the tile is one half of a card drawn by the parent
  /// (Home's merged Income / Spent tile).
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // At large text scales a one-line note truncates into nonsense ("owed to
    // you / you…" drops the label for the red number). Let it wrap; the bento
    // rows are IntrinsicHeight, so the paired tile grows to match.
    final noteLines =
        MediaQuery.textScalerOf(context).scale(1) > _wrapNoteAboveScale ? 2 : 1;

    final tile = Container(
      decoration: bare ? null : groupedCardDecoration(p),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.cozy, AppSpacing.md, AppSpacing.md, AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                // Labels and notes are keep-outs too: the cat sits beside
                // text, never on it.
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: CatPerch.keepOut(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.rowDetail
                          .copyWith(color: p.labelSecondary),
                    ),
                  ),
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: AppSpacing.xs),
                badge!,
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.tight),
          DefaultTextStyle.merge(
            style: AppTextStyles.title.copyWith(color: valueColor ?? p.label),
            maxLines: 1,
            child: valueWidget ??
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: CatPerch.keepOut(child: Text(value!)),
                ),
          ),
          if (note != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            CatPerch.keepOut(
              child: Text(
                note!,
                maxLines: noteLines,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption
                    .copyWith(color: noteColor ?? p.labelSecondary),
              ),
            ),
          ],
        ],
      ),
    );

    final labelled = Semantics(
      container: true,
      button: onTap != null,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: tile,
    );
    if (onTap == null) return MergeSemantics(child: labelled);
    return MergeSemantics(
      child: PressScale(
        scale: AppMotion.pressCard,
        onTap: onTap!,
        child: labelled,
      ),
    );
  }

  static const double _wrapNoteAboveScale = 1.15;
}
