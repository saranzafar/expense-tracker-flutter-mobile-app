import 'package:flutter/material.dart';

import '../../../../core/theme.dart';
import '../../../shared/app_list_row.dart';
import '../../../shared/category_glyph.dart';
import 'highlight.dart';

/// A result row for sections that have no existing tile (projects,
/// categories).
///
/// Same anatomy as [AppListRow] (32dp [CategoryGlyph], row title, detail,
/// trailing amount) so it sits in a grouped section beside record rows. It
/// exists separately only because matched text is bold, which needs spans
/// rather than [AppListRow]'s plain strings.
class SearchResultRow extends StatelessWidget {
  const SearchResultRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.glyphName,
    this.subtitle,
    this.trailing,
    this.trailingDetail,
    this.highlight,
  });

  final IconData icon;

  /// When set, the glyph is derived from this category name instead of [icon].
  final String? glyphName;
  final String title;
  final String? subtitle;
  final String? trailing;
  final String? trailingDetail;

  /// Query to emphasise inside [title] / [subtitle].
  final String? highlight;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final titleStyle = AppTextStyles.rowTitle.copyWith(color: p.label);
    final subStyle = AppTextStyles.rowDetail.copyWith(color: p.labelSecondary);

    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppListRow.minHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.snug),
            child: Row(
              children: [
                glyphName != null
                    ? CategoryGlyph(name: glyphName)
                    : CategoryGlyph(icon: icon),
                const SizedBox(width: AppSpacing.snug),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text.rich(
                        highlightSpan(title, highlight,
                            base: titleStyle,
                            match: highlightStyle(context, titleStyle)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: AppSpacing.xxs),
                        Text.rich(
                          highlightSpan(subtitle!, highlight,
                              base: subStyle,
                              match: highlightStyle(context, subStyle)),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: AppSpacing.md),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(trailing!,
                          maxLines: 1,
                          style: AppTextStyles.amount.copyWith(color: p.label)),
                      if (trailingDetail != null) ...[
                        const SizedBox(height: AppSpacing.xxs),
                        Text(trailingDetail!,
                            maxLines: 1,
                            style: AppTextStyles.caption
                                .copyWith(color: p.labelSecondary)),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
