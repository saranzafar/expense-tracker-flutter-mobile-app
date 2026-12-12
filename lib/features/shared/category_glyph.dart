import 'package:flutter/material.dart';

import '../../core/category_hues.dart';
import '../../core/category_icons.dart';
import '../../core/icons.dart';
import '../../core/theme.dart';

/// A category's glyph: the rounded icon [iconForCategory] derives from the
/// name, in the category's hue on a faint tint of that hue (r4).
///
/// The hue comes from the name (`core/category_hues.dart`), is never green
/// (green means money), and is never the only cue: the glyph shape differs
/// too. Pass [icon] without a [name] to show a non-category glyph (a loan, a
/// group) in the neutral ink-on-fill tile.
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
  /// overdue loan in negative). Forces the neutral tile.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // ~0.28 of the side: 9dp on the 32dp tile, matching the r3 prototype's
    // squircle-ish tiles without a token per size.
    final radius = size * 0.28;
    // A hue only for a real category (name given, no override): loans and
    // groups pass an icon and stay neutral.
    final hue = (icon == null && color == null) ? categoryHue(p, name) : null;
    final glyphSize = size <= defaultSize ? AppIconSize.dense : AppIconSize.md;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: hue == null ? p.fill : p.categoryTint(hue),
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Center(
            child: Icon(
              icon ?? iconForCategory(name),
              size: glyphSize,
              color: color ?? hue ?? p.label,
            ),
          ),
        ),
      ),
    );
  }
}
