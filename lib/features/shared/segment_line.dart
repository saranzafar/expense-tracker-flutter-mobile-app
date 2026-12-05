import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// A "Spent Rs 9,600 · you paid Rs 9,600 · your share Rs 1,886" line that
/// wraps between segments, never inside one.
///
/// One `Text` breaks at any space, so a narrow screen strands "1,886" away
/// from its "Rs", or "people" away from its "4". Here each segment is its own
/// paragraph in a [Wrap], so a segment moves to the next line whole. The
/// separator rides at the end of the segment before it, so a wrapped line
/// never starts with "·". A segment wider than the whole line (very large
/// text) still wraps inside itself rather than clipping.
class SegmentLine extends StatelessWidget {
  const SegmentLine({
    super.key,
    required this.segments,
    required this.style,
    this.separator = '·',
  });

  /// Plain strings or styled spans, one per unit.
  final List<InlineSpan> segments;
  final TextStyle style;
  final String separator;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: AppSpacing.xs,
      children: [
        for (var i = 0; i < segments.length; i++)
          Text.rich(
            TextSpan(
              style: style,
              children: [
                segments[i],
                if (i < segments.length - 1) TextSpan(text: ' $separator'),
              ],
            ),
          ),
      ],
    );
  }
}
