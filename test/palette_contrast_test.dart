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

/// CIELAB hue angle in degrees. Close to the HCT hue Material uses, and needs
/// no package: good enough to tell "orange" from "red".
double _labHue(Color c) {
  double lin(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  final r = lin(c.r), g = lin(c.g), b = lin(c.b);
  final x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047;
  final y = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  final z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883;
  double f(double t) => t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
  final a = 500 * (f(x) - f(y));
  final bb = 200 * (f(y) - f(z));
  return (math.atan2(bb, a) * 180 / math.pi + 360) % 360;
}

double _hueDistance(double a, double b) {
  final d = (a - b).abs() % 360;
  return d > 180 ? 360 - d : d;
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

      test('the brand is the mint and the lime is gone', () {
        expect(p.brand, p.isDark ? AppBrand.mintDark : AppBrand.mintLight);
        expect(p.brand, p.primary);
        expect(p.brand, isNot(equals(const Color(0xFFA4F133))));
      });

      // ── r4 accent pairs ────────────────────────────────────────────────
      test('onPrimary on primary is AAA (≥ 7:1): buttons, selected chips', () {
        expect(contrast(p.onPrimary, p.primary), greaterThanOrEqualTo(7.0));
      });

      test('accentText is AA (≥ 4.5:1) on canvas, card, fill and raised', () {
        for (final bg in [p.canvas, p.card, p.fill, p.raised, p.heroTint]) {
          expect(contrast(p.accentText, bg), greaterThanOrEqualTo(4.5));
        }
      });

      test('onPrimaryContainer is AA on primaryContainer', () {
        expect(contrast(p.onPrimaryContainer, p.primaryContainer),
            greaterThanOrEqualTo(4.5));
      });

      test('the tinted hero card keeps every figure on it readable', () {
        final h = p.heroTint;
        expect(contrast(p.label, h), greaterThanOrEqualTo(7.0));
        expect(contrast(p.labelSecondary, h), greaterThanOrEqualTo(4.5));
        expect(contrast(p.positive, h), greaterThanOrEqualTo(4.5));
        expect(contrast(p.negative, h), greaterThanOrEqualTo(4.5));
        // It must still read as a tint of the card, not a different surface.
        expect(contrast(h, p.card), lessThan(1.3));
      });

      test('every category glyph hue is AA (≥ 4.5:1) on its own tint and fill',
          () {
        expect(p.categoryHues, hasLength(8));
        for (final hue in p.categoryHues) {
          expect(contrast(hue, p.categoryTint(hue)), greaterThanOrEqualTo(4.5),
              reason: 'hue ${hue.toARGB32().toRadixString(16)} on its tint');
          expect(contrast(hue, p.fill), greaterThanOrEqualTo(4.5));
        }
      });

      test('the chart ramp is 5 distinct steps and its emphasis reads on a card',
          () {
        expect(p.chartRamp, hasLength(5));
        expect(p.chartRamp.toSet(), hasLength(5));
        // Index 0..2 are what bars and the donut draw: non-text marks need 3:1.
        for (var i = 0; i < 3; i++) {
          expect(contrast(p.chartRamp[i], p.card), greaterThanOrEqualTo(3.0));
        }
      });

      test('accent and category hues stay ≥ 25° from the "owe" red', () {
        final red = _labHue(p.negative);
        expect(_hueDistance(_labHue(p.primary), red), greaterThanOrEqualTo(25));
        expect(_hueDistance(_labHue(p.accentText), red), greaterThanOrEqualTo(25));
        for (final hue in p.categoryHues) {
          expect(_hueDistance(_labHue(hue), red), greaterThanOrEqualTo(25),
              reason: 'category hue ${hue.toARGB32().toRadixString(16)}');
        }
      });

      test('no category hue is a green that could pass for money', () {
        final green = _labHue(p.positive);
        for (final hue in p.categoryHues) {
          expect(_hueDistance(_labHue(hue), green), greaterThanOrEqualTo(25),
              reason: 'category hue ${hue.toARGB32().toRadixString(16)}');
        }
      });

      test('info and warning are readable as text on card and fill', () {
        for (final bg in [p.card, p.fill]) {
          expect(contrast(p.info, bg), greaterThanOrEqualTo(4.5));
          expect(contrast(p.warning, bg), greaterThanOrEqualTo(4.5));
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
    // r4 (palette #10 Graphite + mint): the neutrals and the two meanings are
    // unchanged; the accent is new.
    expect(light.primary, const Color(0xFF41DFAD));
    expect(dark.primary, const Color(0xFF49E4B3));
    expect(light.accentText, const Color(0xFF006C50));
    expect(dark.accentText, const Color(0xFF41DFAD));
    expect(light.primaryContainer, const Color(0xFF93FCD3));
    expect(dark.primaryContainer, const Color(0xFF004230));
    expect(light.brand, const Color(0xFF41DFAD));
    expect(dark.brand, const Color(0xFF49E4B3));
    expect(light.onBrand, const Color(0xFF002116));
  });
}
