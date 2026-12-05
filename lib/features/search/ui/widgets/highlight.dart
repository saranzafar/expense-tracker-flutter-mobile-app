import 'package:flutter/material.dart';

import '../../../../core/theme.dart';

/// Splits [text] into spans, styling every case-insensitive occurrence of
/// [query] with [match]. Pure Dart, no package.
///
/// `Text.rich` with these spans supports `maxLines`/`overflow` exactly like
/// `Text`, and screen readers read the concatenated result normally.
TextSpan highlightSpan(
  String text,
  String? query, {
  required TextStyle base,
  required TextStyle match,
}) {
  final needle = query?.trim().toLowerCase();
  if (needle == null || needle.isEmpty) {
    return TextSpan(text: text, style: base);
  }

  final lower = text.toLowerCase();
  // In a few locales toLowerCase changes length (ß, İ), which would desync
  // indices into the original string. Bail out to plain text rather than
  // slicing at the wrong offsets.
  if (lower.length != text.length) return TextSpan(text: text, style: base);

  // Bold on an already-semibold title (rowTitle is w600) barely shows, so
  // once something matches the rest of the text steps down to w500 and the
  // match stands out by contrast. No match, no change.
  if (!lower.contains(needle)) return TextSpan(text: text, style: base);
  final baseWeight = base.fontWeight ?? FontWeight.w400;
  final rest = baseWeight.value > FontWeight.w500.value
      ? base.copyWith(fontWeight: FontWeight.w500)
      : base;

  final spans = <TextSpan>[];
  var i = 0;
  while (true) {
    final j = lower.indexOf(needle, i);
    if (j < 0) {
      if (i < text.length) spans.add(TextSpan(text: text.substring(i)));
      break;
    }
    if (j > i) spans.add(TextSpan(text: text.substring(i, j)));
    spans.add(
        TextSpan(text: text.substring(j, j + needle.length), style: match));
    i = j + needle.length;
  }
  return TextSpan(children: spans, style: rest);
}

/// Emphasis for a matched run: bold ink, nothing else. [highlightSpan] lowers
/// the surrounding text to w500 so the step is visible on a w600 title.
///
/// r3 dropped the background wash (it read as the lime highlight the brief
/// retired, and colour in this app means money). Weight alone carries the
/// match and works the same in both themes.
TextStyle highlightStyle(BuildContext context, TextStyle base) => base.copyWith(
      color: context.palette.label,
      fontWeight: FontWeight.w700,
    );
