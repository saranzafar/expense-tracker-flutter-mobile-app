import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/theme.dart';

/// WCAG 2.1 relative luminance.
double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) +
      0.7152 * channel(c.g) +
      0.0722 * channel(c.b);
}

/// WCAG contrast ratio between two OPAQUE colours.
double contrast(Color fg, Color bg) {
  final a = _luminance(fg), b = _luminance(bg);
  final hi = math.max(a, b), lo = math.min(a, b);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  final light = AppPalette.of(Brightness.light);
  final dark = AppPalette.of(Brightness.dark);
  final themes = {'light': light, 'dark': dark};

  // The r3 targets (build brief §1), asserted for both themes.
  for (final MapEntry(key: name, value: p) in themes.entries) {
    group('$name theme', () {
      test('label is AAA (≥ 7:1) on canvas, card and fill', () {
        for (final bg in [p.canvas, p.card, p.fill]) {
          expect(contrast(p.label, bg), greaterThanOrEqualTo(7.0));
        }
      });

      test('labelSecondary is AA (≥ 4.5:1) on canvas and card', () {
        for (final bg in [p.canvas, p.card]) {
          expect(contrast(p.labelSecondary, bg), greaterThanOrEqualTo(4.5));
        }
      });

      test('positive and negative are AA (≥ 4.5:1) on card and fill', () {
        for (final bg in [p.card, p.fill]) {
          expect(contrast(p.positive, bg), greaterThanOrEqualTo(4.5));
          expect(contrast(p.negative, bg), greaterThanOrEqualTo(4.5));
        }
      });

      test('the glyph on the brand "+" is AAA (≥ 7:1)', () {
        expect(contrast(p.onBrand, p.brand), greaterThanOrEqualTo(7.0));
      });

      test('a primary button (ink fill, card text) is AAA', () {
        expect(contrast(p.onLabel, p.label), greaterThanOrEqualTo(7.0));
      });

      test('a disabled primary button stays visible on every surface', () {
        // The disabled fill is within ~1.1:1 of raised, so the tertiary ring
        // and text are what show the button's shape on a drawer (and on
        // white cards in light). They must clear every surface it sits on.
        for (final bg in [p.canvas, p.card, p.raised, p.fill]) {
          expect(contrast(p.labelTertiary, bg), greaterThanOrEqualTo(1.8));
        }
      });

      test('a destructive fill carries readable text', () {
        expect(contrast(p.onNegative, p.negative), greaterThanOrEqualTo(4.5));
      });

      test('the selected segment label is AA on its bubble', () {
        expect(contrast(p.label, p.segmentBubble), greaterThanOrEqualTo(4.5));
      });

      test('the hairline is translucent and faint', () {
        // A 0.5px ring, not a border: opaque separators read as boxes.
        expect(p.hairline.a, lessThan(0.1));
      });

      test('the lime is the brand and nothing else', () {
        expect(p.brand, equals(AppBrand.green));
        for (final c in [
          p.label,
          p.labelSecondary,
          p.labelTertiary,
          p.positive,
          p.negative,
          p.fill,
          p.card,
        ]) {
          expect(c, isNot(equals(AppBrand.green)));
        }
      });
    });
  }

  group('dark theme is comfortable, not maximal', () {
    test('primary text stays well below pure white on near-black (19.7:1)', () {
      final ratio = contrast(dark.label, dark.canvas);
      expect(ratio, lessThan(18.0),
          reason: 'primary text should not be maximal-contrast glare');
      expect(dark.label, isNot(equals(const Color(0xFFFFFFFF))));
    });

    test('the selected segment bubble stands clear of its track', () {
      // A raised/card bubble on the fill track was darker than the track, so
      // the selection disappeared. The bubble must be lighter and separable.
      expect(_luminance(dark.segmentBubble), greaterThan(_luminance(dark.fill)));
      expect(contrast(dark.segmentBubble, dark.fill), greaterThanOrEqualTo(2.4));
    });

    test('the surface ramp is strictly increasing in lightness', () {
      final steps = [dark.canvas, dark.card, dark.raised];
      for (var i = 1; i < steps.length; i++) {
        expect(_luminance(steps[i]), greaterThan(_luminance(steps[i - 1])),
            reason: 'surface level $i must read as raised above level ${i - 1}');
      }
    });
  });

  group('fills stay visible inside a raised surface (drawers)', () {
    final r = dark.onRaised;
    test('the raised-surface fill separates from raised (≥ 1.25:1)', () {
      // #26262A on #222226 was ~1.1:1: keypad keys vanished into the drawer.
      expect(contrast(r.fill, r.raised), greaterThanOrEqualTo(1.25));
      expect(contrast(r.avatarFill, r.raised),
          greaterThan(contrast(r.fill, r.raised)));
    });
    test('text on the raised-surface fill keeps its targets', () {
      expect(contrast(r.label, r.fill), greaterThanOrEqualTo(7.0));
      expect(contrast(r.labelSecondary, r.fill), greaterThanOrEqualTo(4.5));
      expect(contrast(r.positive, r.fill), greaterThanOrEqualTo(4.5));
      expect(contrast(r.negative, r.fill), greaterThanOrEqualTo(4.5));
    });
    test('light mode is unchanged', () {
      expect(light.onRaised, same(light));
    });
  });

  group('light theme separates card from page by tone', () {
    test('cards are white on a grey canvas', () {
      expect(light.card, equals(const Color(0xFFFFFFFF)));
      expect(_luminance(light.card), greaterThan(_luminance(light.canvas)));
    });
  });

  test('the palette matches the r3 table exactly', () {
    expect(light.canvas, const Color(0xFFF2F2F4));
    expect(light.label, const Color(0xFF1C1C1E));
    expect(light.positive, const Color(0xFF1A7340));
    expect(light.negative, const Color(0xFFC23A2B));
    expect(dark.canvas, const Color(0xFF0B0B0D));
    expect(dark.card, const Color(0xFF1A1A1D));
    expect(dark.label, const Color(0xFFECECEF));
    expect(dark.positive, const Color(0xFF5FCB8A));
    expect(dark.negative, const Color(0xFFFF7B6B));
    expect(light.onBrand, const Color(0xFF1B2600));
  });
}
