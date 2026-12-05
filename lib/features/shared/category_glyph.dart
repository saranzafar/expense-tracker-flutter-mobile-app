import 'package:flutter/material.dart';

import '../../core/category_icons.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';

/// A category's glyph: the rounded icon [iconForCategory] derives from the
/// name, in ink, on a neutral fill tile.
///
/// No colour per category, on purpose (brief §1, flutter-ui "Visual
/// restraint"): colour in this app means money direction, and a rainbow of
/// category tiles would spend that meaning on decoration. Pass [icon] to show
/// a non-category glyph (a loan, a group) in the same tile.
class CategoryGlyph extends StatelessWidget {
  const CategoryGlyph({
    super.key,
    this.name,
    this.icon,
    this.size = defaultSize,
    this.color,
  });

  /// The leading-tile size of an [AppListRow].
  static const double defaultSize = 32;

  final String? name;
  final IconData? icon;
  final double size;

  /// Glyph colour override, for the rare tile that carries meaning (an
  /// overdue loan in negative). Defaults to ink.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // ~0.28 of the side: 9dp on the 32dp tile, matching the r3 prototype's
    // squircle-ish tiles without a token per size.
    final radius = size * 0.28;
    final glyphSize = size <= defaultSize ? AppIconSize.dense : AppIconSize.md;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: p.fill,
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Center(
            child: Icon(
              icon ?? iconForCategory(name),
              size: glyphSize,
              color: color ?? p.label,
            ),
          ),
        ),
      ),
    );
  }
}
