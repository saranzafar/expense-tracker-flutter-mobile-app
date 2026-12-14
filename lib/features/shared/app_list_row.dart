import 'package:flutter/material.dart';

import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../cat/ui/cat_perch.dart';

/// One row of a [GroupedSection]: a 32dp leading tile, a title, an optional
/// detail line, and a trailing amount with an optional small sub-line.
///
/// Typical leading widgets are `CategoryGlyph` and `MonogramAvatar`. The
/// paddings line up with [kGroupedDividerIndent] (12 + 32 + 10 = 54), so the
/// separator runs under the text.
///
/// Text grows with the system text scale; nothing here has a fixed height.
/// The row is at least 56dp tall, which keeps the whole row a ≥48dp target.
class AppListRow extends StatefulWidget {
  const AppListRow({
    super.key,
    this.leading,
    required this.title,
    this.detail,
    this.detailColor,
    this.amount,
    this.amountColor,
    this.amountDetail,
    this.trailing,
    this.showChevron = false,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.titleSpan,
    this.detailSpan,
    this.detailChild,
  });

  final Widget? leading;
  final String title;
  final String? detail;

  /// Defaults to labelSecondary. Pass negative for "overdue" sub-lines; the
  /// word itself must still say it (colour is never the only signal).
  final Color? detailColor;

  /// Already-formatted amount (format at the render edge with `formatMoney`).
  final String? amount;

  /// Defaults to ink. Colour only for meaning: positive for money coming to
  /// the user, negative for money owed. Expenses stay ink with a "−".
  final Color? amountColor;
  final String? amountDetail;

  /// Replaces the amount column (a switch, a check, a status chip).
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Overrides the merged label (title, detail, amount) read by TalkBack.
  final String? semanticLabel;

  /// Rich replacements for [title] / [detail] (search highlights, an inline
  /// glyph). Their base style is filled in from the row; [title] is still
  /// required as the plain-text fallback.
  final InlineSpan? titleSpan;
  final InlineSpan? detailSpan;

  /// Replaces the detail line with a widget that lays itself out, for a line
  /// that must decide what to cut (a project's "received of total · due"
  /// keeps the amounts whole and drops the date first). It inherits the
  /// detail style through [DefaultTextStyle].
  final Widget? detailChild;

  static const double minHeight = 56;

  @override
  State<AppListRow> createState() => _AppListRowState();
}

class _AppListRowState extends State<AppListRow> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final w = widget;
    final interactive = w.onTap != null || w.onLongPress != null;

    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Row text is keep-out for the cat, title and detail alike.
        CatPerch.keepOut(
          child: Text.rich(
            w.titleSpan ?? TextSpan(text: w.title),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.rowTitle.copyWith(color: p.label),
          ),
        ),
        if (w.detailChild != null) ...[
          const SizedBox(height: AppSpacing.xxs),
          CatPerch.keepOut(
            child: DefaultTextStyle(
              style: AppTextStyles.rowDetail.copyWith(
                color: w.detailColor ?? p.labelSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: w.detailChild!,
            ),
          ),
        ] else if (w.detail != null || w.detailSpan != null) ...[
          const SizedBox(height: AppSpacing.xxs),
          CatPerch.keepOut(
            child: Text.rich(
              w.detailSpan ?? TextSpan(text: w.detail),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.rowDetail.copyWith(
                color: w.detailColor ?? p.labelSecondary,
              ),
            ),
          ),
        ],
      ],
    );

    Widget? trailing = w.trailing;
    if (trailing == null && w.amount != null) {
      trailing = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Every amount keeps the cat off it; Home's recent rows come here.
          CatPerch.keepOut(
            child: Text(
              w.amount!,
              maxLines: 1,
              style: AppTextStyles.amount.copyWith(
                color: w.amountColor ?? p.label,
              ),
            ),
          ),
          if (w.amountDetail != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            CatPerch.keepOut(
              child: Text(
                w.amountDetail!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
              ),
            ),
          ],
        ],
      );
    }

    final row = AnimatedContainer(
      duration: AppMotion.fast,
      curve: AppMotion.enter,
      color: _pressed ? p.fill : p.fill.withValues(alpha: 0),
      constraints: const BoxConstraints(minHeight: AppListRow.minHeight),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.snug,
      ),
      child: Row(
        children: [
          if (w.leading != null) ...[
            w.leading!,
            const SizedBox(width: AppSpacing.snug),
          ],
          Expanded(child: texts),
          if (trailing != null) ...[
            const SizedBox(width: AppSpacing.md),
            // An amount never ellipsises, so it may take what it needs but
            // never more than ~half the row.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.45,
              ),
              child: trailing,
            ),
          ],
          if (w.showChevron) ...[
            const SizedBox(width: AppSpacing.xs),
            ExcludeSemantics(
              child: Icon(
                AppIcons.chevron,
                size: AppIconSize.md,
                color: p.labelTertiary,
              ),
            ),
          ],
        ],
      ),
    );

    final content = Semantics(
      button: interactive,
      label: w.semanticLabel,
      excludeSemantics: w.semanticLabel != null,
      child: row,
    );
    if (!interactive) return MergeSemantics(child: content);

    return MergeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: w.onTap,
        onLongPress: w.onLongPress,
        child: content,
      ),
    );
  }
}
