import 'package:flutter/material.dart';

import '../icons.dart';
import '../theme.dart';

/// The app's one icon anchor.
///
/// Replaces the 44×44 recipe that was hand-rolled in five places with three
/// different sizes and two different radii (`record_tile.dart`,
/// `add_record_sheet.dart`, `loans_page.dart`, `home_page.dart`,
/// `categories_page.dart`).
///
/// It consumes palette tokens and defines no colour of its own, and it is the
/// subject of the list→detail Hero flight — which is why source and
/// destination must use the same [size].
class IconBadge extends StatelessWidget {
  const IconBadge(
    this.icon, {
    super.key,
    this.size = 44,
    this.iconSize = AppIconSize.md,
    this.tinted = false,
    this.foreground,
    this.radius,
  });

  final IconData icon;

  /// Container size. Keep source and destination equal across a Hero flight —
  /// the glyph does not scale with the box, so a growing badge overflows.
  final double size;

  final double iconSize;

  /// Money coming to the user (income, loan rows): the glyph turns positive.
  /// r3 dropped the lime wash; the tile stays the neutral fill either way so
  /// colour carries meaning and nothing else.
  final bool tinted;

  final Color? foreground;
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fg = foreground ?? (tinted ? p.positive : p.label);
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.fill,
          borderRadius:
              BorderRadius.circular(radius ?? (size <= 44 ? AppRadii.chip : AppRadii.inner)),
        ),
        child: Center(child: Icon(icon, size: iconSize, color: fg)),
      ),
    );
  }
}
