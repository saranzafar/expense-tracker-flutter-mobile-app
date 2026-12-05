import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'section_header.dart';

/// Corner radius of an inset grouped section, a stat tile and the hero card.
const double kGroupedRadius = 18;

/// Where a row separator starts: the row's start padding plus its 32dp
/// leading tile plus the gap, so the hairline runs under the text and not
/// under the glyph (iOS inset-grouped convention).
const double kGroupedDividerIndent = 54;

/// The r3 separator and card-ring weight.
const double kHairlineWidth = 0.5;

/// The one card recipe: card colour, a 0.5px hairline ring and, in light mode
/// only, a 1px soft shadow. Dark mode gets its depth from the surface ramp;
/// a shadow there barely reads and only muddies the edge.
BoxDecoration groupedCardDecoration(AppPalette p,
        {double radius = kGroupedRadius}) =>
    BoxDecoration(
      color: p.card,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: p.hairline, width: kHairlineWidth),
      boxShadow: p.isDark
          ? null
          : [
              // 0 1px 2px label@4%: separates white cards from the grey
              // canvas without reading as elevation.
              BoxShadow(
                color: p.label.withValues(alpha: 0.04),
                blurRadius: 2,
                offset: const Offset(0, 1),
              ),
            ],
    );

/// An inset grouped list: optional header, a card holding [children]
/// separated by hairlines inset [dividerIndent], optional footer note.
///
/// Builds every child eagerly, which is right for settings-style sections and
/// short previews. For a list that can grow, use [SliverGroupedSection].
class GroupedSection extends StatelessWidget {
  const GroupedSection({
    super.key,
    this.header,
    this.headerTrailing,
    this.footer,
    required this.children,
    this.dividerIndent = kGroupedDividerIndent,
    this.margin = const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
  });

  final String? header;
  final Widget? headerTrailing;
  final String? footer;
  final List<Widget> children;
  final double dividerIndent;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xs, 0, AppSpacing.xs, AppSpacing.sm),
              child: SectionHeader(header!, trailing: headerTrailing),
            ),
          Container(
            decoration: groupedCardDecoration(p),
            // Clips row press highlights to the rounded corners. A static
            // clip on a non-animating shape; cheap.
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) GroupedDivider(indent: dividerIndent),
                  children[i],
                ],
              ],
            ),
          ),
          if (footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.xs, AppSpacing.sm, AppSpacing.xs, 0),
              child: Text(
                footer!,
                style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
              ),
            ),
        ],
      ),
    );
  }
}

/// The 0.5px separator between grouped rows.
class GroupedDivider extends StatelessWidget {
  const GroupedDivider({super.key, this.indent = kGroupedDividerIndent});

  final double indent;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsetsDirectional.only(start: indent),
        child: SizedBox(
          height: kHairlineWidth,
          child: ColoredBox(color: context.palette.hairline),
        ),
      );
}

/// The lazy form of [GroupedSection] for lists that can grow (Activity, loans):
/// one card decorating a `SliverList`, built row by row.
///
/// Put the header in its own sliver above it (a [SectionHeader] in a
/// `SliverToBoxAdapter`), so it can be made sticky by the caller if needed.
class SliverGroupedSection extends StatelessWidget {
  const SliverGroupedSection({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.dividerIndent = kGroupedDividerIndent,
    this.margin = const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double dividerIndent;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    if (itemCount == 0) return const SliverToBoxAdapter();
    final p = context.palette;
    return SliverPadding(
      padding: margin,
      sliver: DecoratedSliver(
        decoration: groupedCardDecoration(p),
        // DecoratedSliver does not clip, and rows that paint their own
        // opaque background (swipe actions) would square off the card and
        // cover its ring. So the end rows are clipped to the radius and the
        // ring is painted again on top.
        sliver: DecoratedSliver(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kGroupedRadius),
            border: Border.all(color: p.hairline, width: kHairlineWidth),
          ),
          sliver: SliverList.separated(
            itemCount: itemCount,
            itemBuilder: (context, i) {
              final row = itemBuilder(context, i);
              final first = i == 0, last = i == itemCount - 1;
              if (!first && !last) return row;
              const r = Radius.circular(kGroupedRadius);
              return ClipRRect(
                borderRadius: BorderRadius.vertical(
                  top: first ? r : Radius.zero,
                  bottom: last ? r : Radius.zero,
                ),
                child: row,
              );
            },
            separatorBuilder: (_, _) => GroupedDivider(indent: dividerIndent),
          ),
        ),
      ),
    );
  }
}
