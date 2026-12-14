import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/haptics.dart';
import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';
import '../cat/ui/cat_perch.dart';
import 'grouped_section.dart';

/// The app's one empty state.
///
/// Replaces seven hand-rolled variants with glyph sizes of 40, 48 and 56, two
/// illustration heights, and a call to action on only one of them. An empty
/// screen is the moment a user most needs telling what to do next, so every
/// instance can now carry an action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    this.icon,
    this.illustration,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.boxed = false,
    this.compact = false,
  }) : assert(icon != null || illustration != null,
            'an empty state needs something to look at');

  /// One of these two. [illustration] is an SVG asset path.
  final IconData? icon;
  final String? illustration;

  final String title;
  final String? message;

  final String? actionLabel;
  final VoidCallback? onAction;

  /// Optional second, quieter action (e.g. Join beside Create).
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  /// Card treatment, for an empty section sitting inside a populated page.
  final bool boxed;

  /// Inline (a section of a list) rather than a full page.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    final glyph = illustration != null
        ? SvgPicture.asset(
            illustration!,
            height: compact ? 96 : 128,
            theme: SvgTheme(currentColor: p.label),
          )
        // A glyph inside a neutral disc reads as a considered empty state; a
        // bare grey icon reads as a missing asset.
        : Container(
            width: compact ? 72 : 88,
            height: compact ? 72 : 88,
            decoration: BoxDecoration(color: p.fill, shape: BoxShape.circle),
            child: Icon(icon,
                size: compact ? AppIconSize.xl : AppIconSize.empty,
                color: p.labelSecondary),
          );

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        glyph,
        SizedBox(height: compact ? AppSpacing.lg : AppSpacing.xl),
        CatPerch.keepOut(
          child: Text(title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: (compact ? AppTextStyles.rowTitle : AppTextStyles.title)
                  .copyWith(color: p.label)),
        ),
        if (message != null) ...[
          const SizedBox(height: AppSpacing.tight),
          CatPerch.keepOut(
            child: Text(message!,
                textAlign: TextAlign.center,
                style:
                    AppTextStyles.rowDetail.copyWith(color: p.labelSecondary)),
          ),
        ],
        if (actionLabel != null && onAction != null) ...[
          SizedBox(height: compact ? AppSpacing.lg : AppSpacing.xl),
          CatPerch.keepOut(
            child: FilledButton(
            // Primary call to action: the theme's mint primary.
            style: FilledButton.styleFrom(
              backgroundColor: p.primary,
              foregroundColor: p.onPrimary,
              textStyle: AppTextStyles.button,
              minimumSize: const Size(0, AppSpacing.tapTarget),
              padding:
                  const EdgeInsets.symmetric(horizontal: AppSpacing.xxl),
            ),
            onPressed: () {
              AppHaptics.light();
              onAction!();
            },
            child: Text(actionLabel!),
          ),
          ),
        ],
        if (secondaryLabel != null && onSecondary != null) ...[
          const SizedBox(height: AppSpacing.sm),
          CatPerch.keepOut(
            child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: p.label,
              textStyle: AppTextStyles.button,
              minimumSize: const Size(0, AppSpacing.tapTarget),
            ),
            onPressed: () {
              AppHaptics.light();
              onSecondary!();
            },
            child: Text(secondaryLabel!),
          ),
          ),
        ],
      ],
    );

    final padded = Padding(
      padding: EdgeInsets.all(compact ? AppSpacing.xxl : AppSpacing.xxxl),
      child: content,
    );

    return FadeIn(
      child: boxed
          ? Container(
              decoration: groupedCardDecoration(p),
              child: padded,
            )
          : Center(child: padded),
    );
  }

  /// Full-height variant that still scrolls, so `RefreshIndicator` keeps
  /// working — replaces the hand-rolled `ListView` + fixed-fraction spacer
  /// pattern that several pages had grown independently.
  Widget scrollable(BuildContext context) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.62,
            child: this,
          ),
        ],
      );
}
