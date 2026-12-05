import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/features/shared/segment_line.dart';

/// Regression: at 1.0x on a 411dp phone the group hero subline broke between
/// "Rs" and "1,886", and the split outcome left "people" alone on line 2.
/// A [SegmentLine] wraps between segments, never inside one.
void main() {
  const style = TextStyle(fontSize: 12.5, height: 1.0);

  Future<List<RenderParagraph>> pump(
    WidgetTester t,
    double width,
    List<String> parts,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: SegmentLine(
                segments: [for (final p in parts) TextSpan(text: p)],
                style: style,
              ),
            ),
          ),
        ),
      ),
    );
    return t
        .renderObjectList<RenderParagraph>(
          find.descendant(
            of: find.byType(SegmentLine),
            matching: find.byType(RichText),
          ),
        )
        .toList();
  }

  testWidgets('group hero subline wraps whole segments', (t) async {
    // The test font is 12.5dp a glyph: "you paid Rs 9,600 ·" cannot follow
    // "Spent Rs 9,600 ·" on a 300dp line, so the line must wrap.
    final paras = await pump(t, 300, [
      'Spent Rs 9,600',
      'you paid Rs 9,600',
      'your share Rs 1,886',
    ]);
    expect(paras, hasLength(3));
    for (final p in paras) {
      expect(
        p.size.height,
        lessThan(12.5 * 1.5),
        reason: 'a segment broke inside itself: ${p.text.toPlainText()}',
      );
    }
    expect(paras.first.text.toPlainText(), 'Spent Rs 9,600 ·');
    expect(paras.last.text.toPlainText(), 'your share Rs 1,886');
    // Wrapped: the last segment starts on a lower line at the left edge.
    final first = t.getTopLeft(
      find
          .descendant(of: find.byType(Wrap), matching: find.byType(RichText))
          .first,
    );
    final last = t.getTopLeft(
      find
          .descendant(of: find.byType(Wrap), matching: find.byType(RichText))
          .last,
    );
    expect(last.dy, greaterThan(first.dy));
  });

  testWidgets('"4 people" moves to the next line as one unit', (t) async {
    final paras = await pump(t, 330, [
      'You paid Rs 4,800',
      'you lent Rs 3,600',
      '4 people',
    ]);
    final rich = find.descendant(
      of: find.byType(Wrap),
      matching: find.byType(RichText),
    );
    for (final p in paras) {
      expect(p.size.height, lessThan(12.5 * 1.5));
    }
    expect(paras.last.text.toPlainText(), '4 people');
    // "4 people" sits at the start of its line, not split across two.
    expect(t.getTopLeft(rich.last).dx, 0);
  });
}
