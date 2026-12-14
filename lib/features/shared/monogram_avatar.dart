import 'package:flutter/material.dart';

import '../../core/icons.dart';
import '../../core/motion.dart';
import '../../core/theme.dart';

/// Up to two initials from a display name: "Zara Khan" → "ZK", "ali" → "A",
/// an email → its first letter, blank → "?".
String monogramInitials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'[\s@._-]+'))
      .where((s) => s.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (name.contains('@') || parts.length == 1) {
    return parts.first.characters.first.toUpperCase();
  }
  return (parts.first.characters.first + parts.last.characters.first)
      .toUpperCase();
}

/// A person, drawn as initials on the neutral avatar fill.
///
/// Every person looks the same on purpose; the initials identify them. A
/// colour per person would compete with the two colours that mean money.
/// A [selected] avatar gets a 1.5dp ink ring (with a canvas-coloured gap)
/// and a small check badge, so selection never relies on the ring alone.
class MonogramAvatar extends StatelessWidget {
  const MonogramAvatar({
    super.key,
    required this.name,
    this.size = defaultSize,
    this.selected = false,
    this.initials,
    this.semanticLabel,
  });

  static const double defaultSize = 32;

  final String name;
  final double size;
  final bool selected;

  /// Overrides [monogramInitials] (e.g. "Me").
  final String? initials;

  /// Defaults to [name]. Pass an empty string to exclude it from semantics
  /// when the row beside it already says the name.
  final String? semanticLabel;

  static const double _ring = 1.5;
  static const double _gap = 2;

  /// Inset of the initials inside the disc, as a fraction of its size.
  static const double _padFactor = 0.18;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = initials ?? monogramInitials(name);
    final badge = (size * 0.4).clamp(AppIconSize.xs, AppIconSize.md);
    final label = semanticLabel ?? name;

    final avatar = SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // The ring sits outside the fill (negative inset), so selecting an
          // avatar never shrinks its initials or shifts its neighbours.
          Positioned.fill(
            left: -(_ring + _gap),
            top: -(_ring + _gap),
            right: -(_ring + _gap),
            bottom: -(_ring + _gap),
            child: AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.enter,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? p.accentText : p.accentText.withValues(alpha: 0),
                  width: _ring,
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration:
                  BoxDecoration(color: p.avatarFill, shape: BoxShape.circle),
              child: Padding(
                padding: EdgeInsets.all(size * _padFactor),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    text,
                    maxLines: 1,
                    style: AppTextStyles.rowTitle.copyWith(
                      color: p.label,
                      fontSize: size * 0.4,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: -_gap,
            bottom: -_gap,
            child: AnimatedScale(
              scale: selected ? 1 : 0,
              duration: AppMotion.fast,
              curve: selected ? AppMotion.enter : AppMotion.exit,
              child: Container(
                width: badge,
                height: badge,
                decoration: BoxDecoration(
                  color: p.label,
                  shape: BoxShape.circle,
                  border: Border.all(color: p.card, width: _ring),
                ),
                child: Icon(AppIcons.check, size: badge * 0.7, color: p.card),
              ),
            ),
          ),
        ],
      ),
    );

    if (label.isEmpty) return ExcludeSemantics(child: avatar);
    return Semantics(
      label: label,
      selected: selected,
      excludeSemantics: true,
      child: avatar,
    );
  }
}
