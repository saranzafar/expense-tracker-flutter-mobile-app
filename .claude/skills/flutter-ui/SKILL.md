---
name: flutter-ui
description: Design-system rules for building or changing any UI in this Flutter app — tokens, Material 3 theming, light/dark parity, spacing, typography, money formatting, and the widget vocabulary to reuse. Use whenever writing or editing a widget, screen, card, chip, sheet, dialog, list row, empty state, or anything visual.
when_to_use: Any task that adds or edits a Flutter widget, screen, layout, colour, padding, radius, font, card, button, chip, bottom sheet, dialog, list row, badge, empty state, or theme.
---

# Flutter UI — house rules

## Tokens are mandatory. Never hardcode.

| Need | Use | Never |
| --- | --- | --- |
| Spacing | `AppSpacing.xs/sm/md/lg/xl/xxl/xxxl` (4/8/12/16/20/24/32), plus `xxs`, `tight`, `snug`, `cozy`, `roomy`, `jumbo` for the deliberate off-grid steps | raw `EdgeInsets.all(13)` |
| Radius | `AppRadii.hero/card/inner/chip/pill` (28/20/14/12/100), plus `tile`, `panel` | raw `BorderRadius.circular(17)` |
| Type | `AppTextStyles.display/headline/title/body/caption/overline`, plus `small`, `micro`, `metric` | raw `TextStyle(fontSize: …)` |
| Motion | `AppMotion.fast/med/slow`, `AppMotion.enter/exit` | raw `Duration(milliseconds: 300)` |
| Meaning colour | `context.palette.positive` (money coming to you) / `negative` (you owe, overdue, destructive); selection and emphasis are `label` | raw hex, the lime (`brand` is the dock "+" only) |
| Green status text | `context.palette.positive` | `AppBrand.green` / `AppColors.green` anywhere in features (design_guard_test) |

All from `lib/core/theme.dart` + `lib/core/motion.dart`. `design_guard_test` fails on raw spacing, radii and durations outside `lib/core/`.

## Theme-reactive colour comes from `BuildContext`

```dart
context.palette       // the full AppPalette; prefer it in new code
context.ink          // primary text
context.inkMuted     // secondary text
context.inkSubtle    // tertiary / hints
context.hairline     // 1px borders + dividers
context.surface      // page background
context.cardSurface  // cards — lifts above the page in dark mode
context.softShadow   // restrained elevation
```

Use these, not ad-hoc `Theme.of(context).colorScheme.*`. A literal `Colors.white`
/ `Colors.black` / `Colors.grey[300]` in a widget is a bug — it will invert
wrongly in the other theme.

**Every visual change must be checked in light AND dark.** This is the single
most common defect class in this repo's history.

## Visual restraint — don't build slop

The app is ink on neutral surfaces. Colour shows up only when it tells the user
something. Most generated UI looks generated because it decorates. Don't.
Sources: Apple HIG *Color*, *Materials*, *Accessibility*; the target palette is
in the local PRD (`docs/prd/`, section 6).

- **Colour is information, never decoration.** Green = money coming to you.
  Red = money you owe, or something late or destructive. The brand lime appears
  on one primary action at most. Each colour keeps one meaning: don't make sync
  status, toggles or links green, because green already means money.
- **Ordinary expenses are ink, not red.** Spending is the normal case. Red is
  for debt and lateness, so it keeps its alarm value.
- **Flat surfaces.** No `LinearGradient`, `RadialGradient`, glows, blurred colour
  blobs, tinted cards or per-tab "ambient" colour in the content layer. Depth
  comes from a card on the canvas plus a hairline. (Glass stays navigation-only;
  see CLAUDE.md.)
- **One accent fill per screen.** Apple: *"Refrain from adding color to the
  background of multiple controls."* Other buttons are ink or neutral.
- **Monochrome line icons.** `Icons.*_rounded` (see `core/icons.dart`) in
  `context.ink` on a neutral tile. No emoji as icons, no colour per category, no
  colour per avatar.
- **Never colour alone.** A coloured amount also carries a sign or a word
  ("you owe", "overdue"). Charts use shades of ink with gaps between segments,
  not a rainbow.
- **Hierarchy from type and space, not colour.** One hero number per screen,
  and it is the largest type on the screen.
- **Contrast:** body text ≥ 7:1, secondary ≥ 4.5:1, icons ≥ 3:1, in both themes
  (`palette_contrast_test`).
- **Slop tells to reject on sight:** purple/blue gradients, glassmorphism on
  cards, glowing or animated borders, emoji icons, a different colour per card,
  sparkle accents, a shadow on every row, centred marketing-style headings,
  decorative badges.
- **Personality lives in motion** (springs, the island, rolling digits,
  resizing sheets; see `flutter-motion`), not in colour.

## Money

- Always `int` minor units end-to-end. Format only at the render edge.
- `formatMoney(minor, currency)` / `formatMoneySigned(...)` from `core/currency.dart`.
- Animating a figure → `AnimatedMoney(minor:, currency:)`, never a raw `Text`.
- Never negate by string. Pass `signed: true, negative: …` or negate the int first
  so `formatMoney` never receives a negative.
- Every `AppTextStyles` entry already carries `FontFeature.tabularFigures()`.
  Keep it on any new style, or digits jitter while animating and columns misalign.

## Reuse before you build

Check these first — they exist and are already styled:

| Need | Widget |
| --- | --- |
| Record row | `RecordTile` (`features/records/widgets/record_tile.dart`) — handles all 4 record types |
| Empty state | `EmptyState` (`features/shared/empty_state.dart`) |
| Sheet chrome | `AppSheet` (`features/shared/app_sheet.dart`) |
| Confirm / text prompt | `confirmDestructive`, `promptForText` (`features/shared/app_dialogs.dart`) |
| Loading | `DelayedVisible` + `SkeletonRows` (`features/shared/loading.dart`), not a bare spinner |
| Section label | `SectionHeader` — takes an optional `trailing` |
| Totals strip | `SummaryBoard` + `BoardStat` (`features/shared/totals_strip.dart`) |
| Entrance | `FadeIn({delay, offset})` |
| Swap content | `XSwitcher` — children need a `ValueKey` |
| Tap feedback | `PressScale` |

Filter chips (`_Chip`), add-chips and date tiles are deliberately duplicated per
page. Match the local copy in the file you're editing; do not extract them
mid-task.

## Structure

- One `Scaffold` per tab page, each with its own `RefreshIndicator`.
- Tab pages that hold filter state use `AutomaticKeepAliveClientMixin` and must
  call `super.build(context)`.
- Bottom padding on scrollables is `AppSpacing.navClearance` (120) — the floating
  nav bar overlays content (`extendBody: true`).
- `AppBar`: flat, `centerTitle: false`, no scroll elevation. Actions are icons.
  Translucent chrome goes through `lib/core/glass.dart` (`GlassAppBar`,
  `GlassSurface`), and only for the navigation layer. See CLAUDE.md § Glass.
- Theme sets `splashFactory: NoSplash.splashFactory` (`theme.dart`) — InkWell gives highlight,
  not ripple. Don't reintroduce ripples locally.

## Text safety

Every user-supplied string (`description`, `counterparty`, project `name`) can be
long. Always set `maxLines` + `overflow: TextOverflow.ellipsis`, or constrain the
width. Titles are 1 line; sublines are 1 line.

## States

Every async surface needs three: loading, empty, error — and the empty state must
distinguish "nothing exists yet" (offer the action) from "nothing matches the
current filter" (offer to adjust it). Wrap in `XSwitcher` with distinct
`ValueKey`s so they cross-fade instead of popping.

## Dialogs and sheets

Never hold a `TextEditingController` in a dialog or bottom sheet. Use a plain
`TextField` with `onChanged` writing to a local `String` and `onSubmitted`
popping the value. A controller disposed when the dialog future completes still
gets rendered for ~200ms during the close animation and throws
`_dependents.isEmpty is not true`. Use `promptForText`
(`features/shared/app_dialogs.dart`), which owns its controller in a `State` and
disposes it in `State.dispose`. Controllers otherwise belong in long-lived page
`State` (`initState`/`dispose`).
