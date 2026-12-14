import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Corner-radius scale — hero cards roundest, chips tightest. One scale so
/// roundness reads as intentional across the app.
class AppRadii {
  static const double hero = 28;
  static const double card = 20;
  static const double inner = 14;
  static const double chip = 12;
  static const double pill = 100;

  /// Settings / backup tiles and grouped panels — between [inner] and [card].
  static const double tile = 16;

  /// Large rounded panels (the about-page hero). Sits between [card] and [hero].
  static const double panel = 24;

  /// Drag handles and thin bars (2dp radius = fully round at 4dp tall).
  static const double handle = 2;
}

/// 8pt spacing scale. Use these instead of ad-hoc gaps so vertical rhythm is
/// consistent everywhere.
class AppSpacing {
  /// Hairline gap between a label and its value.
  static const double xxs = 2;
  static const double xs = 4;

  /// Off the 4pt grid on purpose: icon-to-label gaps and dense chip padding
  /// that read too tight at [xs] and too loose at [sm].
  static const double tight = 6;
  static const double sm = 8;
  static const double snug = 10;
  static const double md = 12;
  static const double cozy = 14;
  static const double lg = 16;
  static const double roomy = 18;
  static const double xl = 20;
  static const double xxl = 24;
  static const double jumbo = 28;
  static const double xxxl = 32;

  /// Minimum interactive size (Material / WCAG 2.5.5). Grow the hit area to
  /// this, not the visual.
  static const double tapTarget = 48;

  /// Bottom padding for scroll views, so the last row clears the floating
  /// nav bar.
  static const double navClearance = 120;
}

/// Tabular figures — makes digits equal-width so animated money doesn't jitter
/// and columns of numbers align. Applied to every text style below.
const List<FontFeature> _kTabular = [FontFeature.tabularFigures()];

/// The bundled typeface (assets/fonts/inter, OFL). Bundled rather than fetched:
/// this is an offline-first app, and a runtime font fetch meant the first
/// offline launch rendered in the fallback face and then reflowed.
const String kAppFontFamily = 'Inter';

// ═══════════════════════════════════════════════════════════════════════════
//  BRAND — mint (r4, palette #10 "Graphite + mint").
// ═══════════════════════════════════════════════════════════════════════════

class AppBrand {
  /// The mint, per theme. It is the dock "+", the onboarding mark and the
  /// primary fill. As TEXT on white it is ~1.6:1, so text uses
  /// `AppPalette.accentText`, never this.
  static const mintLight = Color(0xFF41DFAD);
  static const mintDark = Color(0xFF49E4B3);

  /// The glyph on the mint. ≥ 7:1 on both [mintLight] and [mintDark].
  static const onMint = Color(0xFF002116);
}

// ═══════════════════════════════════════════════════════════════════════════
//  THE DIAL — r4: graphite neutrals, one mint accent, two money meanings.
//
//  Every colour in the app is one of these values. To re-tune a theme, edit
//  here and nowhere else.
// ═══════════════════════════════════════════════════════════════════════════

class DarkTuning {
  /// Near-black, not black. Content never sits on the canvas: it sits on
  /// [card], one clear step up, and that step is what reads as depth in dark
  /// mode (shadows barely register on near-black).
  static const Color canvas = Color(0xFF0B0B0D);
  static const Color card = Color(0xFF1A1A1D);

  /// Sheets and drawers: one more step up, so a sheet reads as above a card.
  static const Color raised = Color(0xFF222226);
  static const Color fill = Color(0xFF26262A);
  static const Color avatarFill = Color(0xFF2E2E33);

  /// The selected bubble of a segmented control, on a [fill] track. Every
  /// surface step above is too close to [fill] to read as "selected" (the
  /// old [raised] bubble was darker than its track). This is the iOS dark
  /// segment tone: ~2.5:1 against the track, the most a neutral can lift
  /// while [label] on it stays AA (~5.1:1). The selected label also switches
  /// from [labelSecondary] to [label], so selection never rests on the bubble
  /// alone.
  static const Color segmentBubble = Color(0xFF636366);

  /// [fill] and [avatarFill] inside a [raised] surface (drawers). #26262A on
  /// #222226 is ~1.1:1, so keypad keys and segment tracks vanished into the
  /// sheet. This step holds ~1.28:1 on raised while keeping [labelSecondary]
  /// (unselected segments) at AA on it: those two pull in opposite
  /// directions, and this is the lightest fill that satisfies both.
  static const Color fillOnRaised = Color(0xFF343438);
  static const Color avatarFillOnRaised = Color(0xFF3C3C41);

  /// The "white". NOT pure #FFFFFF — that on near-black is ~19.7:1 and is
  /// physically uncomfortable to read for long. #ECECEF holds ~16.7:1 on the
  /// canvas and ~14.7:1 on cards: AAA with no glare.
  static const Color label = Color(0xFFECECEF);
  static const Color labelSecondary = Color(0xFF9C9CA3);
  static const Color labelTertiary = Color(0xFF5C5C63);

  /// 7% white: visible as a 0.5px ring on [card], invisible on the canvas.
  static const Color hairline = Color(0x12FFFFFF);

  /// Lifted versions of the two meanings. The light-mode values sink into a
  /// dark card (~2.5:1); these hold ≥4.5:1 on card and fill.
  static const Color positive = Color(0xFF5FCB8A);
  static const Color negative = Color(0xFFFF7B6B);

  /// The accent (r4): primary fills, selection, toggles. Dark text sits on it.
  static const Color primary = Color(0xFF49E4B3);
  static const Color onPrimary = Color(0xFF002116);

  /// The accent as text or a thin mark on a card (4.5:1+).
  static const Color accentText = Color(0xFF41DFAD);
  static const Color primaryContainer = Color(0xFF004230);
  static const Color onPrimaryContainer = Color(0xFFC3F3DD);

  /// Calm "meaning" tones for the island and notices: soft violet = info,
  /// soft amber = warning. Errors use [negative]; success uses [primary].
  static const Color info = Color(0xFFBBA9F7);
  static const Color warning = Color(0xFFF0C070);

  /// Five steps of the accent hue, lightest first (the lightest reads as the
  /// emphasis against a dark card).
  static const List<Color> chartRamp = [
    Color(0xFF59EDBB),
    Color(0xFF24C799),
    Color(0xFF00A47C),
    Color(0xFF008261),
    Color(0xFF00664C),
  ];

  /// Eight category hues, none green (green means money). Order is stable:
  /// `core/category_hues.dart` maps a category name to an index.
  static const List<Color> categoryHues = [
    Color(0xFFFFAF74), // orange
    Color(0xFFFFA3E6), // pink
    Color(0xFF6ACBFF), // blue
    Color(0xFFA3C1FF), // indigo
    Color(0xFF35D5DA), // teal
    Color(0xFFCBB5FF), // violet
    Color(0xFFD9C141), // olive
    Color(0xFFF5B63D), // gold
  ];

  static const double scrimAlpha = 0.62;

  /// No shadows in dark: depth comes from the surface ramp.
  static const Color shadow = Color(0x00000000);
}

class LightTuning {
  /// Grouped background: white cards on a faint grey page, so card and page
  /// separate by tone. When page and card were both white, a 1px border was
  /// the only thing between them.
  static const Color canvas = Color(0xFFF2F2F4);
  static const Color card = Color(0xFFFFFFFF);
  static const Color raised = Color(0xFFFFFFFF);
  static const Color fill = Color(0xFFEDEDF0);
  static const Color avatarFill = Color(0xFFE3E3E8);

  /// Ink, not pure black: pure black on white is harsher than it needs to be
  /// and #1C1C1E still clears 15:1 on the canvas.
  static const Color label = Color(0xFF1C1C1E);
  static const Color labelSecondary = Color(0xFF6C6C72);
  static const Color labelTertiary = Color(0xFFAEAEB2);

  /// rgba(28,28,30,.08).
  static const Color hairline = Color(0x141C1C1E);

  static const Color positive = Color(0xFF1A7340);
  static const Color negative = Color(0xFFC23A2B);

  static const Color primary = Color(0xFF41DFAD);
  static const Color onPrimary = Color(0xFF002116);
  static const Color accentText = Color(0xFF006C50);
  static const Color primaryContainer = Color(0xFF93FCD3);
  static const Color onPrimaryContainer = Color(0xFF002A1D);
  static const Color info = Color(0xFF6040C0);
  static const Color warning = Color(0xFF875900);

  /// Darkest first.
  static const List<Color> chartRamp = [
    Color(0xFF004C38),
    Color(0xFF007154),
    Color(0xFF009973),
    Color(0xFF16C294),
    Color(0xFF56EAB9),
  ];

  static const List<Color> categoryHues = [
    Color(0xFF9B4F00), // orange
    Color(0xFF9F3C8C), // pink
    Color(0xFF006B91), // blue
    Color(0xFF0260C7), // indigo
    Color(0xFF006F72), // teal
    Color(0xFF704DC1), // violet
    Color(0xFF726300), // olive
    Color(0xFF845C00), // gold
  ];

  static const double scrimAlpha = 0.38;

  /// The one card shadow: 0 1px 2px rgba(28,28,30,.04). Light only.
  static const Color shadow = Color(0x0A1C1C1E);
}

// ═══════════════════════════════════════════════════════════════════════════
//  PALETTE
// ═══════════════════════════════════════════════════════════════════════════

/// Every colour in the app, read from [DarkTuning] / [LightTuning].
///
/// The rule it encodes (r4): graphite neutrals, one mint accent, two money
/// meanings. [positive] is money coming to the user; [negative] is money they
/// owe, lateness, or destruction. Ordinary expenses are [label] with a minus
/// sign. Selection, toggles, primary buttons and progress use the accent
/// ([primary] / [accentText]); category tiles use [categoryHues]. Income always
/// carries a "+" and an arrow, so green never works alone.
///
/// A [ThemeExtension] rather than a plain class so the whole palette gets
/// `lerp()` — without it the custom colours snap at the midpoint of a
/// light/dark switch while Material's own colours cross-fade.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.brightness,
    required this.canvas,
    required this.card,
    required this.raised,
    required this.fill,
    required this.avatarFill,
    required this.label,
    required this.labelSecondary,
    required this.labelTertiary,
    required this.hairline,
    required this.positive,
    required this.negative,
    required this.onNegative,
    required this.primary,
    required this.onPrimary,
    required this.accentText,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.info,
    required this.warning,
    required this.chartRamp,
    required this.categoryHues,
    required this.brand,
    required this.onBrand,
    required this.barFill,
    required this.barBorder,
    required this.scrim,
    required this.shadow,
  });

  final Brightness brightness;

  /// Elevation: page → grouped sections and tiles → sheets and drawers.
  final Color canvas, card, raised;

  /// Neutral fill for chips, icon tiles, segmented tracks, keypad keys and
  /// secondary buttons. [avatarFill] is one step stronger for monogram avatars
  /// (every person looks the same; the initials identify them).
  final Color fill, avatarFill;

  /// Text hierarchy. [label] is also the primary button fill, the selected
  /// state and the chart emphasis.
  final Color label, labelSecondary, labelTertiary;

  /// 0.5px separators and the card ring.
  final Color hairline;

  /// Money coming TO the user: income, you're owed, you lent, returned.
  final Color positive;

  /// You owe, overdue, destructive. Also a fill for destructive buttons, with
  /// [onNegative] on it.
  final Color negative, onNegative;

  /// The accent: primary buttons, selected chips, toggles, progress. Text on
  /// it is [onPrimary]. Never use [primary] itself for text on a card; use
  /// [accentText].
  final Color primary, onPrimary;

  /// The accent as text, an icon or a thin mark on card, canvas and fill.
  final Color accentText;

  /// A quiet accent surface (done states, hero tint) and the text on it.
  final Color primaryContainer, onPrimaryContainer;

  /// Calm meaning tones beside [positive] / [negative]: soft violet for
  /// information, soft amber for warnings and offline.
  final Color info, warning;

  /// Five accent-hue steps for charts. Light runs dark to light, dark runs
  /// light to dark, so index 0 is always the emphasis.
  final List<Color> chartRamp;

  /// Eight category hues (see core/category_hues.dart for the mapping).
  final List<Color> categoryHues;

  /// The mint and the glyph on it: the dock "+" and the onboarding mark.
  final Color brand, onBrand;

  /// Glass chrome tint and edge (see core/glass.dart).
  final Color barFill, barBorder, scrim;

  final Color shadow;

  bool get isDark => brightness == Brightness.dark;

  /// The palette for content inside a [raised] surface. In dark, [fill] is
  /// stepped up so it still separates from raised; light is unchanged
  /// (raised is white there, same as card).
  AppPalette get onRaised => isDark
      ? copyWith(
          fill: DarkTuning.fillOnRaised,
          avatarFill: DarkTuning.avatarFillOnRaised,
        )
      : this;

  /// Text and icons on a [label]-filled (primary) button. The card colour, so
  /// the button reads as a cut-out of the card it sits on.
  Color get onLabel => card;

  /// The selected bubble of a segmented control (see
  /// [DarkTuning.segmentBubble]). Light keeps a white card on the grey track.
  Color get segmentBubble => isDark ? DarkTuning.segmentBubble : card;

  /// The hero card: the card colour with a breath of the accent, so the one
  /// number that matters sits on a faintly mint surface. Opaque (blended
  /// here), so text contrast is a fixed number, asserted in
  /// palette_contrast_test.
  Color get heroTint => Color.alphaBlend(
      primary.withValues(alpha: isDark ? 0.10 : 0.14), card);

  /// A category tile's fill: [hue] at a low alpha over the card. Opaque.
  Color categoryTint(Color hue) =>
      Color.alphaBlend(hue.withValues(alpha: isDark ? 0.18 : 0.12), card);

  /// Cards get one restrained shadow in light, none in dark.
  List<BoxShadow> get softShadow => isDark
      ? const []
      : [BoxShadow(color: shadow, blurRadius: 2, offset: const Offset(0, 1))];

  /// Status/navigation bar styling for this palette.
  SystemUiOverlayStyle get overlayStyle => SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      );

  factory AppPalette.of(Brightness b) {
    if (b == Brightness.dark) {
      return AppPalette(
        brightness: b,
        canvas: DarkTuning.canvas,
        card: DarkTuning.card,
        raised: DarkTuning.raised,
        fill: DarkTuning.fill,
        avatarFill: DarkTuning.avatarFill,
        label: DarkTuning.label,
        labelSecondary: DarkTuning.labelSecondary,
        labelTertiary: DarkTuning.labelTertiary,
        hairline: DarkTuning.hairline,
        positive: DarkTuning.positive,
        negative: DarkTuning.negative,
        // The dark negative is light: white on it is ~2.5:1, the canvas ~7.8:1.
        onNegative: DarkTuning.canvas,
        primary: DarkTuning.primary,
        onPrimary: DarkTuning.onPrimary,
        accentText: DarkTuning.accentText,
        primaryContainer: DarkTuning.primaryContainer,
        onPrimaryContainer: DarkTuning.onPrimaryContainer,
        info: DarkTuning.info,
        warning: DarkTuning.warning,
        chartRamp: DarkTuning.chartRamp,
        categoryHues: DarkTuning.categoryHues,
        brand: AppBrand.mintDark,
        onBrand: AppBrand.onMint,
        barFill: DarkTuning.raised.withValues(alpha: 0.72),
        barBorder: Colors.white.withValues(alpha: 0.10),
        scrim: Colors.black.withValues(alpha: DarkTuning.scrimAlpha),
        shadow: DarkTuning.shadow,
      );
    }
    return AppPalette(
      brightness: b,
      canvas: LightTuning.canvas,
      card: LightTuning.card,
      raised: LightTuning.raised,
      fill: LightTuning.fill,
      avatarFill: LightTuning.avatarFill,
      label: LightTuning.label,
      labelSecondary: LightTuning.labelSecondary,
      labelTertiary: LightTuning.labelTertiary,
      hairline: LightTuning.hairline,
      positive: LightTuning.positive,
      negative: LightTuning.negative,
      onNegative: Colors.white,
      primary: LightTuning.primary,
      onPrimary: LightTuning.onPrimary,
      accentText: LightTuning.accentText,
      primaryContainer: LightTuning.primaryContainer,
      onPrimaryContainer: LightTuning.onPrimaryContainer,
      info: LightTuning.info,
      warning: LightTuning.warning,
      chartRamp: LightTuning.chartRamp,
      categoryHues: LightTuning.categoryHues,
      brand: AppBrand.mintLight,
      onBrand: AppBrand.onMint,
      barFill: Colors.white.withValues(alpha: 0.88),
      barBorder: LightTuning.hairline,
      scrim: Colors.black.withValues(alpha: LightTuning.scrimAlpha),
      shadow: LightTuning.shadow,
    );
  }

  @override
  AppPalette copyWith({
    Brightness? brightness,
    Color? canvas,
    Color? card,
    Color? raised,
    Color? fill,
    Color? avatarFill,
    Color? label,
    Color? labelSecondary,
    Color? labelTertiary,
    Color? hairline,
    Color? positive,
    Color? negative,
    Color? onNegative,
    Color? primary,
    Color? onPrimary,
    Color? accentText,
    Color? primaryContainer,
    Color? onPrimaryContainer,
    Color? info,
    Color? warning,
    List<Color>? chartRamp,
    List<Color>? categoryHues,
    Color? brand,
    Color? onBrand,
    Color? barFill,
    Color? barBorder,
    Color? scrim,
    Color? shadow,
  }) =>
      AppPalette(
        brightness: brightness ?? this.brightness,
        canvas: canvas ?? this.canvas,
        card: card ?? this.card,
        raised: raised ?? this.raised,
        fill: fill ?? this.fill,
        avatarFill: avatarFill ?? this.avatarFill,
        label: label ?? this.label,
        labelSecondary: labelSecondary ?? this.labelSecondary,
        labelTertiary: labelTertiary ?? this.labelTertiary,
        hairline: hairline ?? this.hairline,
        positive: positive ?? this.positive,
        negative: negative ?? this.negative,
        onNegative: onNegative ?? this.onNegative,
        primary: primary ?? this.primary,
        onPrimary: onPrimary ?? this.onPrimary,
        accentText: accentText ?? this.accentText,
        primaryContainer: primaryContainer ?? this.primaryContainer,
        onPrimaryContainer: onPrimaryContainer ?? this.onPrimaryContainer,
        info: info ?? this.info,
        warning: warning ?? this.warning,
        chartRamp: chartRamp ?? this.chartRamp,
        categoryHues: categoryHues ?? this.categoryHues,
        brand: brand ?? this.brand,
        onBrand: onBrand ?? this.onBrand,
        barFill: barFill ?? this.barFill,
        barBorder: barBorder ?? this.barBorder,
        scrim: scrim ?? this.scrim,
        shadow: shadow ?? this.shadow,
      );

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      canvas: c(canvas, other.canvas),
      card: c(card, other.card),
      raised: c(raised, other.raised),
      fill: c(fill, other.fill),
      avatarFill: c(avatarFill, other.avatarFill),
      label: c(label, other.label),
      labelSecondary: c(labelSecondary, other.labelSecondary),
      labelTertiary: c(labelTertiary, other.labelTertiary),
      hairline: c(hairline, other.hairline),
      positive: c(positive, other.positive),
      negative: c(negative, other.negative),
      onNegative: c(onNegative, other.onNegative),
      primary: c(primary, other.primary),
      onPrimary: c(onPrimary, other.onPrimary),
      accentText: c(accentText, other.accentText),
      primaryContainer: c(primaryContainer, other.primaryContainer),
      onPrimaryContainer: c(onPrimaryContainer, other.onPrimaryContainer),
      info: c(info, other.info),
      warning: c(warning, other.warning),
      chartRamp: [
        for (var i = 0; i < chartRamp.length; i++)
          c(chartRamp[i], other.chartRamp[i])
      ],
      categoryHues: [
        for (var i = 0; i < categoryHues.length; i++)
          c(categoryHues[i], other.categoryHues[i])
      ],
      brand: c(brand, other.brand),
      onBrand: c(onBrand, other.onBrand),
      barFill: c(barFill, other.barFill),
      barBorder: c(barBorder, other.barBorder),
      scrim: c(scrim, other.scrim),
      shadow: c(shadow, other.shadow),
    );
  }
}

final AppPalette _lightFallback = AppPalette.of(Brightness.light);
final AppPalette _darkFallback = AppPalette.of(Brightness.dark);

/// Theme-aware colour tokens read from `BuildContext`.
///
/// The short getters are a facade over [AppPalette] so the many older call
/// sites keep working. Prefer `context.palette` in new code.
extension AppColorsX on BuildContext {
  AppPalette get palette {
    final theme = Theme.of(this);
    return theme.extension<AppPalette>() ??
        (theme.brightness == Brightness.dark ? _darkFallback : _lightFallback);
  }

  Color get surface => palette.canvas;
  Color get cardSurface => palette.card;
  Color get ink => palette.label;
  Color get inkMuted => palette.labelSecondary;

  /// Tertiary: chevrons, hints, disabled. Below AA by design, so never use it
  /// for text that carries information (use [inkMuted]).
  Color get inkSubtle => palette.labelTertiary;
  Color get hairline => palette.hairline;
  List<BoxShadow> get softShadow => palette.softShadow;
}

/// Constants that must not follow the theme. Prefer `context.palette`.
class AppColors {
  /// A QR code is printed matter: dark modules on a white quiet zone in both
  /// themes, or scanners struggle.
  static const ink = LightTuning.label;
  static const surface = Color(0xFFFFFFFF);
}

ThemeData buildAppTheme() => _buildTheme(Brightness.light);
ThemeData buildDarkAppTheme() => _buildTheme(Brightness.dark);

ThemeData _buildTheme(Brightness b) {
  final p = AppPalette.of(b);
  final base = ThemeData(
    brightness: b,
    useMaterial3: true,
    fontFamily: kAppFontFamily,
  );

  final textTheme =
      base.textTheme.apply(bodyColor: p.label, displayColor: p.label);

  // Material's own surfaces (dialogs, menus, snackbars) are pinned to the
  // palette; otherwise seed-generated roles drift away from it and there are
  // two sources of truth again. Primary and secondary are the mint accent.
  final scheme = ColorScheme.fromSeed(
    seedColor: p.label,
    brightness: b,
    surface: p.canvas,
    surfaceContainer: p.card,
    surfaceContainerHigh: p.raised,
    surfaceContainerHighest: p.raised,
    onSurface: p.label,
    onSurfaceVariant: p.labelSecondary,
    outline: p.labelTertiary,
    outlineVariant: p.hairline,
    primary: p.primary,
    onPrimary: p.onPrimary,
    primaryContainer: p.primaryContainer,
    onPrimaryContainer: p.onPrimaryContainer,
    secondary: p.primary,
    onSecondary: p.onPrimary,
    secondaryContainer: p.fill,
    onSecondaryContainer: p.label,
    error: p.negative,
    onError: p.onNegative,
  );

  const buttonText = AppTextStyles.button;

  return base.copyWith(
    extensions: [p],
    scaffoldBackgroundColor: p.canvas,
    colorScheme: scheme,
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: p.canvas,
      surfaceTintColor: p.canvas,
      foregroundColor: p.label,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: p.overlayStyle,
      titleTextStyle: AppTextStyles.title.copyWith(color: p.label),
    ),
    dividerTheme:
        DividerThemeData(color: p.hairline, thickness: 0.5, space: 0.5),
    cardTheme: CardThemeData(
      color: p.card,
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: p.hairline, width: 0.5),
        borderRadius: BorderRadius.circular(AppRadii.card),
      ),
      margin: EdgeInsets.zero,
    ),
    // Primary = mint fill with dark-green text.
    //
    // Disabled = fill with tertiary text, ringed in tertiary. The fill alone
    // is within ~1.1:1 of `raised` (and of white cards in light), so a
    // disabled Save in a drawer read as a stray label. The ring is what makes
    // the button's shape visible on every surface (≥1.8:1 on canvas, card,
    // raised and fill in both themes; locked by palette_contrast_test).
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
        disabledBackgroundColor: p.fill,
        disabledForegroundColor: p.labelTertiary,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.inner)),
        textStyle: buttonText,
      ).copyWith(
        side: WidgetStateBorderSide.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? BorderSide(color: p.labelTertiary)
              : BorderSide.none,
        ),
      ),
    ),
    // Secondary = neutral fill with ink text.
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.label,
        backgroundColor: p.fill,
        side: BorderSide.none,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.inner)),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style:
          TextButton.styleFrom(foregroundColor: p.label, textStyle: buttonText),
    ),
    // Toggles use the accent. Money green and the mint are 15° apart, so no
    // toggle ever sits beside an amount without a sign and an arrow.
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) =>
          s.contains(WidgetState.selected) ? p.onPrimary : p.labelSecondary),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.primary : p.fill),
      trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? p.primary : p.hairline),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: p.accentText,
      selectionColor: p.primary.withValues(alpha: 0.35),
      selectionHandleColor: p.accentText,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: p.accentText,
      linearTrackColor: p.fill,
      circularTrackColor: Colors.transparent,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: p.primary,
      foregroundColor: p.onPrimary,
      elevation: 0,
      shape: const CircleBorder(),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: false,
      hintStyle: AppTextStyles.body.copyWith(color: p.labelTertiary),
      labelStyle: AppTextStyles.body.copyWith(color: p.labelSecondary),
      contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg, vertical: AppSpacing.lg),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.inner),
        borderSide: BorderSide(color: p.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.inner),
        borderSide: BorderSide(color: p.accentText, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.inner),
        borderSide: BorderSide(color: p.negative),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadii.inner),
        borderSide: BorderSide(color: p.negative, width: 1.5),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.raised,
      surfaceTintColor: p.raised,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(AppRadii.hero)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.raised,
      surfaceTintColor: p.raised,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.raised,
      surfaceTintColor: p.raised,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: p.label,
      contentTextStyle: AppTextStyles.body.copyWith(color: p.onLabel),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.chip)),
    ),
    splashFactory: NoSplash.splashFactory,
    // One transition on every platform, so this is one app rather than
    // "Material here, iOS there". Brings the interactive left-edge back-swipe
    // with it — disabled on the first route, so HomeShell's double-back-to-exit
    // is unaffected. See lib/core/routes.dart for the PopScope caveat.
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.fuchsia: CupertinoPageTransitionsBuilder(),
      TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
    }),
  );
}

/// The type ramp, all Inter. Left without `color` so DefaultTextStyle / Theme
/// provides it. Every style carries tabular figures so numbers align and
/// animate without jitter.
///
/// Hierarchy comes from size, weight and grey level, not colour. The brief
/// asks for 650 on [title] and [amount]; the bundled statics stop at 600 and
/// 700, and asking the engine for 650 resolves to 700 (heavier wins above
/// 500), which makes every amount in a list shout. So 650 maps to w600.
class AppTextStyles {
  static const FontWeight _w650 = FontWeight.w600;

  // ── r3 ramp ────────────────────────────────────────────────────────────
  /// Page titles in LargeTitleScaffold. 32/700, -0.8.
  static const TextStyle largeTitle = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 32,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    height: 1.1,
    fontFeatures: _kTabular,
  );

  /// The one hero number per screen. 40/700, -1.2.
  static const TextStyle heroMoney = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 40,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.2,
    height: 1.0,
    fontFeatures: _kTabular,
  );

  /// Card and sheet titles, the app-bar title. 20/650.
  static const TextStyle title = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 20,
    fontWeight: _w650,
    letterSpacing: -0.3,
    fontFeatures: _kTabular,
  );

  /// Grouped-section header. 13/600; render it in labelSecondary.
  static const TextStyle sectionHeader = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 13,
    fontWeight: FontWeight.w600,
    fontFeatures: _kTabular,
  );

  /// The first line of a list row. 15/600.
  static const TextStyle rowTitle = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    fontFeatures: _kTabular,
  );

  /// The detail line of a list row. 12.5/500; render it in labelSecondary.
  static const TextStyle rowDetail = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 12.5,
    fontWeight: FontWeight.w500,
    fontFeatures: _kTabular,
  );

  /// Amounts in rows. 15/650.
  static const TextStyle amount = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 15,
    fontWeight: _w650,
    fontFeatures: _kTabular,
  );

  /// Small supporting text. 11.5/500.
  static const TextStyle caption = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 11.5,
    fontWeight: FontWeight.w500,
    fontFeatures: _kTabular,
  );

  /// Button labels. 15/600.
  static const TextStyle button = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    fontFeatures: _kTabular,
  );

  /// Dock labels. 10.5/600.
  static const TextStyle navLabel = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 10.5,
    fontWeight: FontWeight.w600,
    height: 1,
    fontFeatures: _kTabular,
  );

  // ── Supporting styles (pre-r3 names still in use) ──────────────────────
  /// Body copy. 15/500.
  static const TextStyle body = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 15,
    fontWeight: FontWeight.w500,
    fontFeatures: _kTabular,
  );

  /// A heading between [title] and [largeTitle]. 22/700.
  static const TextStyle headline = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    fontFeatures: _kTabular,
  );

  /// Small uppercase label with wide tracking (pre-r3 section labels; new
  /// sections use [sectionHeader]).
  static const TextStyle overline = TextStyle(
    fontFamily: kAppFontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
    fontFeatures: _kTabular,
  );

  /// Alias of [heroMoney], kept for older call sites.
  static const TextStyle display = heroMoney;

  /// Alias of [heroMoney]: the Home balance.
  static const TextStyle heroAmount = heroMoney;

  /// 11pt — chart axis labels, badges. Nothing in the app is below this.
  static final TextStyle micro = caption.copyWith(fontSize: 11);

  /// 13pt — compact buttons and chips.
  static final TextStyle small = caption.copyWith(fontSize: 13);

  /// [small] at bold weight — figures under a stat caption.
  static final TextStyle metric = small.copyWith(fontWeight: FontWeight.w700);

  /// Headline sized up for onboarding slide titles.
  static final TextStyle headlineLg = headline.copyWith(fontSize: 26);

  /// Initials in a circular avatar.
  static final TextStyle avatarInitials = headline.copyWith(fontSize: 20);

  /// The big amount field on record / loan / project forms.
  static final TextStyle amountInput = heroMoney.copyWith(fontSize: 32);

  /// A single emoji glyph. Deliberately no tabular figures or custom family:
  /// it is a pictograph, not text.
  static const TextStyle emoji = TextStyle(fontSize: 22);
}
