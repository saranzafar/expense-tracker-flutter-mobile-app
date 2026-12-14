# 2.1 palette stream notes (r4, Graphite + mint)

Branch: `feat/2.1-palette`. Screens for design QA: `screens-palette/` (90 PNGs: every screen in light, dark and 1.3x text, plus six island tones).

## (a) CHANGELOG lines

Added
- Mint accent (palette #10 Graphite + mint): primary buttons, selected chips, toggles, progress and the dock "+" are mint.
- Category tiles now carry a colour per category (8 hues, none green), derived from the category name.
- Dynamic Island messages have a coloured icon on a soft tinted disc: mint for saved, green for income, soft violet for info, soft amber for offline and warnings, soft red for errors. The pill stays dark and calm.
- The Home balance card has a faint mint tint. Charts use a mint ramp.

Changed
- Home: Income and Spent are one card; Up next shows 2 rows (see all for the rest); four blocks above the dock.
- Income and Spent amounts on Home now carry a "+" or "−".
- The brand lime is retired.

Fixed
- (none)

## (b) CLAUDE.md edits

Replace the whole "**Colour — `lib/core/theme.dart` (r3: monochrome plus two meanings).**" paragraph and its bullets with:

> **Colour — `lib/core/theme.dart` (r4: graphite plus mint).** Graphite neutrals, one mint accent, two money meanings. `DarkTuning` / `LightTuning` hold the table, `AppPalette.of(brightness)` reads it.
> - Surfaces and text are unchanged from r3 (canvas → card → raised, fill, avatarFill; label / labelSecondary / labelTertiary).
> - Accent: `primary` (#41DFAD light / #49E4B3 dark) is a FILL: primary buttons, selected chips, toggles, FAB, the dock "+" (`brand`). `onPrimary` (#002116) is the text on it. `accentText` (#006C50 / #41DFAD) is the accent as text, an icon or a thin mark (progress, focus ring, selection ring). Never use `primary` as text on a card: it is ~1.6:1 on white. `primaryContainer` / `onPrimaryContainer` is the quiet accent surface (done chips). `heroTint` is the Home hero card.
> - Meanings are unchanged: `positive` is money coming to you, `negative` is you owe, overdue, destructive. Ordinary expenses are ink with a "−". Income always carries a "+" and an arrow. The mint is 15° from the income green, so no mint control sits beside an amount without the sign and arrow.
> - Categories: `core/category_hues.dart` maps a name to one of `palette.categoryHues` (8, none green) with FNV-1a over the normalised name; the same name always gets the same hue. `CategoryGlyph` draws the glyph in the hue on `palette.categoryTint(hue)`. Loans, groups and any `icon:` / `color:` use stay on the neutral tile.
> - Charts: `palette.chartRamp` (5 steps; index 0 is the emphasis in both themes).
> - `info` (soft violet) and `warning` (soft amber) are the island's tones, also AA as text on card and fill.
> - The lime `#A4F133` is gone. `AppBrand` (mint) is still off-limits in feature code (`design_guard_test`); read `palette.brand` / `palette.primary`.
> - `test/palette_contrast_test.dart` asserts every pair above in both themes, plus accent and category hues staying 25°+ from `negative`.

In "Dynamic Island", add: "Every message has an `IslandTone` (neutral, success, income, info, warning, error) that colours a glyph on a 20% tinted disc; the pill stays dark. `showSaved` defaults to success (income when `subtitlePositive` or `tone: income`), `showInfo` to info; use `showError`, `showWarning`, `showNeutral` for the others. Offline is warning, a sync problem is error, undo is a neutral glyph in a mint ring. `island_test` locks each tone glyph at ≥ 3:1 on the pill."

In "Layout / Home", replace "Home shows 3" with "Home shows 2" (`kUpNextHomeLimit`), and describe the Home as: hero, one Income/Spent card, Loans + Groups tiles, Up next, then the donut and recent activity below the fold.

In the "Testing" list: the `palette_contrast_test` line now covers r4.

## (c) docs/decisions.md

Done: one row added reversing r3's monochrome.

## (d) Privacy / data safety

None. No data collected, sent or stored differently. No schema change (the category hue is computed from the name).

## (e) Manual steps for the owner

- Regenerate the launcher icon and native splash: `assets/branding/*.png` are still the lime artwork, and `flutter_launcher_icons` / `flutter_native_splash` read those PNGs (`pubspec.yaml`), not a token. Replace them with mint artwork (#41DFAD on graphite is the suggestion), then `dart run flutter_launcher_icons` and `dart run flutter_native_splash:create`. The splash background colours (#FFFFFF / #000000) are not palette tokens and were left alone.
- Look at `screens-palette/` in light and dark (especially home, activity, add, money, island-*). Check the new hero tint and the category tile colours on a real phone.

## (f) Not done, and why

- The income glyph is the existing `AppIcons.income` (arrow_downward, "money coming in"), not an up arrow: `AppIcons.expense` is already arrow_upward, and an up arrow on both would contradict the in-app convention. Say so if you want it flipped.
- Controls that are ink by design stay ink: the dock's selected tab, segmented-control selection (ink label on a raised bubble), the date range chip, HoldToConfirm fill, the unread badges. Only primary buttons, selected pills/chips, toggles, progress, FAB and the dock "+" use the accent. Say if you want more of it.
- Category hue collisions: 8 hues for unlimited names, so two categories can share a hue. The glyph shape still differs.
- No Android resource changes: the app has no token-driven launcher or splash colour config beyond the images above.
- The hue-distance test uses CIELAB hue (no package); it approximates HCT, which the research page used. All hues clear 25°.
- Existing tests changed: `disabled_button_test` (enabled FilledButton is now `primary`, not `label`), `palette_contrast_test` (lime and r3 table assertions replaced by r4 mint). Nothing was weakened.
