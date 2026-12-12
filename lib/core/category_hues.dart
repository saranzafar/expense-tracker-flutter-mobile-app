import 'package:flutter/painting.dart';

import 'theme.dart';

/// Which of the palette's eight category hues a category name gets.
///
/// Derived from the name, so there is no schema change and a restored backup
/// colours itself the same way. The mapping is FNV-1a over the normalised name
/// (trimmed, inner whitespace collapsed, lower-cased), mod the hue count. It
/// is deliberately NOT `String.hashCode`: that is not stable across runs or
/// platforms, and a category must keep its colour forever.
///
/// "Food" and "food " are the same category, so they share a hue. Two
/// different names can share a hue too (8 hues, unbounded names); the glyph
/// shape still tells them apart, and colour is never the only cue.
int categoryHueIndex(String name, {int count = 8}) {
  final n = name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  var h = 0x811c9dc5;
  for (final unit in n.codeUnits) {
    h ^= unit;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h % count;
}

/// The hue for [name] in [p]'s theme, or `null` for a blank name (callers fall
/// back to the neutral ink tile).
Color? categoryHue(AppPalette p, String? name) {
  if (name == null || name.trim().isEmpty) return null;
  final hues = p.categoryHues;
  return hues[categoryHueIndex(name, count: hues.length)];
}
