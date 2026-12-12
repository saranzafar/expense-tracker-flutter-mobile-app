# Colour options: expand the green, or something else?

Date: 2026-12-12. Companion page: `../2026-12-12-colour-options.html` (10 live phones, contrast badges, compare mode). Generator and contrast script: kept outside the repo (scratchpad); every number below is computed, not estimated. Labels used: **Confirmed** (read from code or a cited page), **Strong hypothesis**, **Guess**.

## 1. What "green" ships today (Confirmed, read from `lib/core/theme.dart`)

There are two different greens, and the owner's question depends on which one is meant.

| Role | Light | Dark | Where it appears |
| --- | --- | --- | --- |
| `positive` (money coming to you) | #1A7340 | #5FCB8A | income amounts, "you're owed", returned loans |
| `AppBrand.green` (lime) | #A4F133 | #A4F133 | the dock "+" button (`home_shell.dart:908`), onboarding mark, app icon |
| `onBrand` | #1B2600 | #1B2600 | glyph on the lime, 11.5:1 |

Everything else is ink on neutral surfaces: primary buttons, selected chips, toggles, links, progress and chart emphasis are all `label` (#1C1C1E light, #ECECEF dark). The app therefore has **no accent colour today**. "I have green as primary" is true of the icon and the "+" (lime) and of income (forest green), but not of buttons or chrome.

History (Confirmed, `git show 40642c3:lib/core/theme.dart`): v1 used the same lime `#A4F133` as `AppColors.green` (and `greenSoft` at 12% alpha), with black ink as `primary` and `#E53935` as `danger`. So the lime was already the "secondary" colour in v1; `5b12baa` (Aug 2026) added the dark theme. The lime has never been a text colour: the code comment says as text on white it is about 1.4:1.

The "other colours" the owner noticed are most likely the indigo accent (#4452D6) and per-category hues in the v2 feedback PRD page (Confirmed: both are in `2026-12-12-v2-feedback-prd.html`). Neither is in shipped code.

## 2. The core conflict

In this app green means "money coming to you" (CLAUDE.md, Design system). If buttons, tabs, chips, progress and charts are also green, then a green number no longer carries information. Two measurements make this concrete (computed with Material's HCT hue):

- The shipped lime is only **24 degrees** of hue away from the shipped income green (131 vs 155). The conflict is already half-present on the "+" button.
- A leafy brand green for primary and an emerald income green (palette 2) are 24 degrees apart. The eye reads both as "green".

**Strong hypothesis:** with an all-green UI, hue stops working as the income signal and the app must lean on the sign, the arrow and the position (an income amount carries "+" and an up arrow, and sits in a green-on-card text role that no control ever uses). Fintech apps that went green converged on the same fixes, below.

### How green-brand money apps handle it

- **Robinhood.** Brand colour is a lime neon, "Robin Neon", in the 2024 rebrand by Porto Rocha ([Design Compass](https://designcompass.org/en/2024/10/18/robinhood-rebranding/): "lime neon that glows in the green reminiscent of a forest"). Gains and losses are separate colours in the product (a third-party summary, [oh-my-design.kr](https://oh-my-design.kr/design-systems/robinhood), lists green gains and an orange-red #FF5000 for losses; Strong hypothesis, not from Robinhood). Robinhood ships an "Accessible Colors" toggle for red-green colour blindness ([Robinhood support](https://www.robinhood.com/us/en/support/articles/accessibility-options) is the official page for accessibility options; the colour toggle itself is only evidenced by third-party tutorials, so treat that as unverified).
- **Cash App.** Green brand ("Cash Green" #00E013 per one brand-guide summary, other sites list #00D632 or #00C244, so the hex is unreliable: [Brandfetch](https://brandfetch.com/withcash.app), [design-system summary](https://oh-my-design.kr/design-systems/cashapp)). The same summary says the Bitcoin section switches to an orange accent (#ff7800). Pattern: a product area with a different meaning gets a different hue.
- **Wise.** Bright green #9FE870 on forest green #163300, per third-party write-ups ([Refero](https://styles.refero.design/style/367c0c6e-73a7-441c-a8ff-91d139ac60dc), [getdesign.md](https://getdesign.md/wise/design-md)). Bright green alone is 1.47:1 on white, so it is used as a fill with forest-green text on it, and forest green carries text. This is the same "lime as fill, dark ink on it" rule as palette 3. Wise's own account of the 2023 identity: [Wise Design on Medium](https://medium.com/transferwise-design/the-web-marketing-system-526f939a828c).
- **Monzo.** Not green: Hot Coral #ff4f40. Their web team wrote that "red shades usually mean 'something has gone horribly wrong'" and chose coral deliberately for moments of delight ([Monzo blog](https://monzo.com/blog/reimagining-monzo-com-building-a-modular-high-fidelity-web-design-system-that-scales)). Useful as the inverse lesson: a brand colour close to the error colour has a cost, which is why palette 9 reports its distance from the red.
- **Starling.** Teal and purple retained through the Sept 2025 rebrand ([Starling](https://www.starlingbank.com/about/branding-update/)). A teal brand is a precedent for palette 5, with green left to mean money.
- **Groww.** Teal-green #00D09C is widely cited as primary and a blue #5367F5 as secondary ([Brandfetch](https://brandfetch.com/groww.in); community-sourced). A green-teal brand with a second hue in reserve.
- **Spotify.** Green #1DB954 is black-on-green 8.12:1 and white-on-green 2.59:1 per [whatcoloristhis.com](https://whatcoloristhis.com/hex/1db954/) (I recomputed both; they are right). Not finance, but the same lesson: a mid-bright green takes dark text, not white.
- **Easypaisa and Google Pay.** Searched; I found the Jan 2025 Easypaisa rebrand to "easypaisa digital bank" ([ProPakistani](https://propakistani.pk/2025/01/28/telenor-microfinance-bank-rebrands-as-easypaisa-digital-bank/)) but **no source stating its colours changed or what its UI colours are**. Google Pay moved to a Material You redesign in 2023 ([9to5Google](https://9to5google.com/2023/02/15/gpay-material-you/)); no semantic colour detail found. I make no claim about either.
- **Reddit.** I searched for Reddit threads on this and the search tool returned none. No Reddit claim is made here.

### Patterns (Strong hypothesis: drawn from the sources above plus these two guides)

1. **Separate the brand green from the money green**, by hue, by role, or both. Brand green is a fill (buttons, the "+"); money green is text on a card with a sign.
2. **Never colour alone.** "Gains and losses in green and red also need a sign (+/-), an arrow or a label" and red-green deficiency affects roughly 8% of men ([colorarchive.org guide](https://colorarchive.org/guides/fintech-accessible-color-scheme/); a second guide suggests encoding by lightness too: [getfinny.app](https://getfinny.app/blog/colorblind-budget-app)). This app already does it for expenses ("-", ink) and now every income amount in the page uses "+" and an arrow.
3. **Tonal palettes from one seed.** Material 3 generates five key colours from a source colour and then tonal palettes from tone 0 (black) to 100 (white) ([m3.material.io](https://m3.material.io/styles/color/system/how-the-system-works)); HCT is "hue, chroma, tone" based on CAM16 and L* ([material-color-utilities](https://github.com/material-foundation/material-color-utilities)). Because tone is perceptual lightness, picking tone 40 on light and tone 80 on dark gives a predictable contrast pair for any hue. This is what palettes 2 to 10 use (library version looked up: `@material/material-color-utilities` 0.4.0 from npm).

## 3. Method

- Neutrals for palette 1 and the neutral base of 3 and 10 are the shipped r3 hexes. The other palettes tint neutrals with a little chroma of their seed hue (HCT tone 96 canvas, 100 card, 92 fill, 10 label in light; tones 4, 10, 13, 15 and 93 in dark).
- Accent tones: light primary at tone 30 to 42 (white text) or tone 80 (dark text on a fill); dark primary at tone 80 to 82. `accentText` is the accent used as text or icon on cards, searched until it reaches 4.5:1 on card, canvas and fill.
- `positive` and `negative` are tuned by tone until 4.5:1 on card and fill (hue 150, red hue 28). Palettes 1, 3 and 10 keep the shipped values exactly.
- Targets (the app's own, from CLAUDE.md): label 7:1 on canvas, card, fill (and raised, added); labelSecondary 4.5:1 on canvas and card; positive and negative 4.5:1 on card and fill; onPrimary 4.5:1 on primary. I added: accentText 4.5:1 on card, category glyph hues 4.5:1 on fill, onPrimaryContainer 4.5:1, and onBrand 7:1 where the brand is a bright fill with dark ink (palettes 1, 3, 4, 9, 10; palettes with a solid dark brand only need 4.5).
- Hue distances use HCT hue, which is not HSL hue, and wrap at 360.
- `labelTertiary` is exempt: it is below AA by design in the shipped app.
- Chart ramp: 5 tones of the accent hue, darkest first in light, lightest first in dark. Chart marks need 3:1 against the card for non-text use; the lightest ramp steps in light mode do not meet that, so use them for fills next to labelled values only. (Confirmed by inspection of the swatches; I did not script a 3:1 check on the ramp.)
- Category hues: 8 hues (orange 55, pink 340, blue 235, indigo 265, teal 200, violet 300, gold 100, olive 80) tuned per theme to 4.5:1 on fill. None is green, so none competes with money. **Palette 1 has none:** r3 draws every category glyph in ink on a neutral tile. The HTML has a switch to show palettes 2 to 10 with ink glyphs as well; if the owner dislikes "extra colours", the switch off state is the recommended default for any direction.

## 4. Results summary

| # | Palette | Accent (light primary) | Light | Dark | Accent hue | From red | From income green |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Current (r3, as shipped) | ink; brand lime #A4F133 | all 14 pass | all 14 pass | 131 | 104 | 24 |
| 2 | Expanded green | #1C6724 | all 22 pass | all 22 pass | 146 | 118 | 24 |
| 3 | v1 lime, revived safely | lime #A4F133 (fill) | all 22 pass | all 22 pass | 125 | 98 | 30 |
| 4 | Emerald + gold | #006146 (+ gold #F0B900) | all 22 pass | all 22 pass | 168 | 141 (gold 60) | 18 |
| 5 | Teal / ocean | #006370 | all 22 pass | all 22 pass | 212 | 176 | 62 |
| 6 | Indigo | #4351C8 | all 22 pass | all 22 pass | 281 | 107 | 131 |
| 7 | Deep forest + mint | #005233 | all 22 pass | all 22 pass | 162 | 134 | 12 |
| 8 | Violet | #8646AD | all 22 pass | all 22 pass | 316 | 71 | 166 |
| 9 | Warm sand + amber | #FFBB1A | all 22 pass | all 22 pass | 82 | 54 | 68 |
| 10 | Graphite + mint | #41DFAD | all 22 pass | all 22 pass | 170 | 143 | 15 |

**All 10 palettes pass every check in both themes after tuning.** The exceptions are choices, not failures: in palettes 3, 9 and 10 the accent (lime, amber, mint) is a fill only, and as text on white it would fail. They carry a darker `accentText` for that reason. Palette 9 (amber, hue 82) is 54 degrees from the overdue red, the closest of the set; palette 8 (violet) is 71. Both are far enough that nothing reads as a warning, but I would not push amber toward orange.

## 5. The ten palettes, full tokens

Hex values are what the HTML renders. `primary / accent` is the colour of primary buttons, selected chips, toggles and progress. For palette 1 that is ink, and the only coloured accent is the lime "+".

### 1. Current (r3, as shipped) (Current — what ships today)

Exact shipped tokens (r3). Brand lime is used only on the "+" and onboarding.

| Token | Light | Dark |
| --- | --- | --- |
| canvas | #F2F2F4 | #0B0B0D |
| card | #FFFFFF | #1A1A1D |
| raised | #FFFFFF | #222226 |
| fill | #EDEDF0 | #26262A |
| label | #1C1C1E | #ECECEF |
| labelSecondary | #6C6C72 | #9C9CA3 |
| labelTertiary | #AEAEB2 | #5C5C63 |
| hairline | rgba(28,28,30,.08) | rgba(255,255,255,.07) |
| primary / accent | #1C1C1E | #ECECEF |
| onPrimary | #FFFFFF | #1A1A1D |
| accentText (accent as text) | #1C1C1E | #ECECEF |
| primaryContainer | #EDEDF0 | #26262A |
| onPrimaryContainer | #1C1C1E | #ECECEF |
| positive | #1A7340 | #5FCB8A |
| negative | #C23A2B | #FF7B6B |
| brand (+ button) | #A4F133 | #A4F133 |
| onBrand | #1B2600 | #1B2600 |
| chart ramp (5) | #1C1C1E #48484C #6C6C72 #9A9AA0 #C7C7CC | #ECECEF #C4C4CA #9C9CA3 #6E6E75 #46464C |
| categories (ink, none) | label colour for all | label colour for all |

Contrast: all pass. light tightest: negative on fill 4.57 (needs 4.5); dark tightest: negative on fill 5.96 (needs 4.5). Accent hue 131, 104 from red, 24 from income green.

### 2. Expanded green

Primary is a leafy green (HCT hue 146). Income moves to emerald (hue 170) and always carries "+" and an up arrow. Chart ramp is the primary tonal ramp. Only 24 degrees separate them, so this is **not** a hue solution: it is a role solution (controls are filled green, money is green text with a sign).

| Token | Light | Dark |
| --- | --- | --- |
| canvas | #F5F4EE | #0D0F0C |
| card | #FFFFFF | #1A1C18 |
| raised | #FFFFFF | #20221E |
| fill | #E9E8E3 | #242622 |
| label | #191D17 | #ECEBE6 |
| labelSecondary | #6E706A | #959790 |
| labelTertiary | #ACABA7 | #5E5F5B |
| hairline | rgba(20,20,20,.08) | rgba(255,255,255,.07) |
| primary / accent | #1C6724 | #8CD987 |
| onPrimary | #FFFFFF | #002204 |
| accentText (accent as text) | #1C6724 | #8CD987 |
| primaryContainer | #B6F2AF | #144218 |
| onPrimaryContainer | #002605 | #D6EFCF |
| positive | #007759 | #32C095 |
| negative | #BD3928 | #FF9381 |
| brand (+ button) | #1C6724 | #91DE8C |
| onBrand | #FFFFFF | #002204 |
| chart ramp (5) | #004E11 #28712D #4D964D #71BC6E #97E491 | #99E794 #76C273 #57A156 #38813A #1C6724 |
| categories (8) | #9B4F00 #9F3C8C #006B91 #0260C7 #006F72 #704DC1 #726300 #845C00 | #FFAF74 #FFA3E6 #6ACBFF #A3C1FF #35D5DA #CBB5FF #D9C141 #F5B63D |

Contrast: all pass. light tightest: positive on fill 4.52 (needs 4.5); dark tightest: labelSecondary on card 5.81 (needs 4.5). Accent hue 146, 118 from red, 24 from income green.

### 3. v1 lime, revived safely

Lime returns as the primary fill (buttons, selected chips, "+") with #1B2600 on it, 11.5:1. Text and icons use an olive tone. Income stays the shipped forest green.

| Token | Light | Dark |
| --- | --- | --- |
| canvas | #F2F2F4 | #0B0B0D |
| card | #FFFFFF | #1A1A1D |
| raised | #FFFFFF | #222226 |
| fill | #EDEDF0 | #26262A |
| label | #1C1C1E | #ECECEF |
| labelSecondary | #6C6C72 | #9C9CA3 |
| labelTertiary | #AEAEB2 | #5C5C63 |
| hairline | rgba(28,28,30,.08) | rgba(255,255,255,.07) |
| primary / accent | #A4F133 | #A4F133 |
| onPrimary | #1B2600 | #1B2600 |
| accentText (accent as text) | #4E6700 | #A4F133 |
| primaryContainer | #D9F299 | #2F3E01 |
| onPrimaryContainer | #1E2A00 | #DEF0AE |
| positive | #1A7340 | #5FCB8A |
| negative | #C23A2B | #FF7B6B |
| brand (+ button) | #A4F133 | #A4F133 |
| onBrand | #1B2600 | #1B2600 |
| chart ramp (5) | #364800 #526C00 #73911C #96B740 #BCDE63 | #BFE165 #9CBD45 #7D9C27 #5F7C00 #4A6100 |
| categories (8) | #9B4F00 #9F3C8C #006B91 #0260C7 #006F72 #704DC1 #726300 #845C00 | #FFAF74 #FFA3E6 #6ACBFF #A3C1FF #35D5DA #CBB5FF #D9C141 #F5B63D |

Contrast: all pass. light tightest: negative on fill 4.57 (needs 4.5); dark tightest: negative on fill 5.96 (needs 4.5). Accent hue 125, 98 from red, 30 from income green.

### 4. Emerald + gold

Deep emerald primary. Gold (hue 88) marks the "+" and highlights, so the brand has two colours and neither is the income green. Gold is 60 degrees from the red.

| Token | Light | Dark |
| --- | --- | --- |
| canvas | #F4F4F1 | #0C0F0D |
| card | #FFFFFF | #191C1A |
| raised | #FFFFFF | #202220 |
| fill | #E8E8E5 | #232624 |
| label | #181D1A | #EBEBE8 |
| labelSecondary | #6E706D | #949793 |
| labelTertiary | #ABABA9 | #5D5F5D |
| hairline | rgba(20,20,20,.08) | rgba(255,255,255,.07) |
| primary / accent | #006146 | #6ADBAE |
| onPrimary | #FFFFFF | #002115 |
| accentText (accent as text) | #006146 | #6ADBAE |
| primaryContainer | #9DF4CD | #00422E |
| onPrimaryContainer | #002519 | #CEF0DD |
| positive | #087932 | #5FBF6F |
| negative | #BD3928 | #FF9381 |
| brand (+ button) | #F0B900 | #F7BE00 |
| onBrand | #251A00 | #251A00 |
| chart ramp (5) | #004C36 #007152 #159870 #4BBF94 #75E6B9 | #78E9BB #52C499 #28A37A #00825E #00664A |
| categories (8) | #9B4F00 #9F3C8C #006B91 #0260C7 #006F72 #704DC1 #726300 #845C00 | #FFAF74 #FFA3E6 #6ACBFF #A3C1FF #35D5DA #CBB5FF #D9C141 #F5B63D |

Contrast: all pass. light tightest: positive on fill 4.51 (needs 4.5); dark tightest: labelSecondary on card 5.81 (needs 4.5). Accent hue 168, 141 from red, 18 from income green.

### 5. Teal / ocean

Blue-teal primary (hue 212), 62 degrees from income green. Green stays money. Starling is a precedent for a teal brand.

| Token | Light | Dark |
| --- | --- | --- |
| canvas | #F3F3F4 | #0C0F0F |
| card | #FFFFFF | #191C1D |
| raised | #FFFFFF | #1F2223 |
| fill | #E7E8E9 | #222628 |
| label | #171D1E | #EBEBEB |
| labelSecondary | #6C7071 | #939698 |
| labelTertiary | #AAABAC | #5D5F5F |
| hairline | rgba(20,20,20,.08) | rgba(255,255,255,.07) |
| primary / accent | #006370 | #5CD7EC |
| onPrimary | #FFFFFF | #001F24 |
| accentText (accent as text) | #006370 | #5CD7EC |
| primaryContainer | #9FEFFF | #004049 |
| onPrimaryContainer | #002429 | #CBEEF6 |
| positive | #087932 | #5FBF6F |
| negative | #BD3928 | #FF9381 |
| brand (+ button) | #006370 | #62DCF2 |
| onBrand | #FFFFFF | #001F24 |
| chart ramp (5) | #004954 #006E7C #0094A7 #37BBD0 #69E2F8 | #6CE5FB #3FC0D5 #009FB3 #007E8E #006370 |
| categories (8) | #9B4F00 #9F3C8C #006B91 #0260C7 #006F72 #704DC1 #726300 #845C00 | #FFAF74 #FFA3E6 #6ACBFF #A3C1FF #35D5DA #CBB5FF #D9C141 #F5B63D |

Contrast: all pass. light tightest: positive on fill 4.51 (needs 4.5); dark tightest: labelSecondary on card 5.76 (needs 4.5). Accent hue 212, 176 from red, 62 from income green.

### 6. Indigo

Indigo primary. Furthest from both meanings (107 from red, 131 from green). This is the direction the earlier PRD page showed (#4452D6); here it is re-derived from HCT.

| Token | Light | Dark |
| --- | --- | --- |
| canvas | #F6F2F6 | #0E0E11 |
| card | #FFFFFF | #1B1B1F |
| raised | #FFFFFF | #212125 |
| fill | #EAE7EB | #252529 |
| label | #1B1B21 | #EDEAED |
| labelSecondary | #6D6C71 | #97959A |
| labelTertiary | #ADAAAD | #5F5E61 |
| hairline | rgba(20,20,20,.08) | rgba(255,255,255,.07) |
| primary / accent | #4351C8 | #C4C8FF |
| onPrimary | #FFFFFF | #0A1253 |
| accentText (accent as text) | #4351C8 | #C4C8FF |
| primaryContainer | #DFE0FF | #2E346A |
| onPrimaryContainer | #020D6D | #E6E6FF |
| positive | #087932 | #5FBF6F |
| negative | #BD3928 | #FF9381 |
| brand (+ button) | #4351C8 | #C4C8FF |
| onBrand | #FFFFFF | #0A1253 |
| chart ramp (5) | #2A369A #4E59BD #727DE4 #9AA4FF #CACEFF | #CED1FF #A1AAFF #7C88EF #5D69CE #444FB3 |
| categories (8) | #9B4F00 #9F3C8C #006B91 #0260C7 #006F72 #704DC1 #726300 #845C00 | #FFAF74 #FFA3E6 #6ACBFF #A3C1FF #35D5DA #CBB5FF #D9C141 #F5B63D |

Contrast: all pass. light tightest: positive on fill 4.52 (needs 4.5); dark tightest: labelSecondary on card 5.79 (needs 4.5). Accent hue 281, 107 from red, 131 from income green.

### 7. Deep forest + mint

Green-tinted neutrals. Light mode uses a forest primary, dark mode a mint one. Closest to "all green", and income is only 12 degrees from the accent.

| Token | Light | Dark |
| --- | --- | --- |
| canvas | #F0F5EE | #09100B |
| card | #FFFFFF | #151D18 |
| raised | #FFFFFF | #1B241E |
| fill | #E4EAE2 | #1F2821 |
| label | #161D18 | #EAECE7 |
| labelSecondary | #6B716C | #929791 |
| labelTertiary | #A7ADA6 | #5A605B |
| hairline | rgba(20,20,20,.08) | rgba(255,255,255,.07) |
| primary / accent | #005233 | #7EDFAB |
| onPrimary | #FFFFFF | #002112 |
| accentText (accent as text) | #005233 | #7EDFAB |
| primaryContainer | #A3F4C5 | #004229 |
| onPrimaryContainer | #002515 | #CFF0DA |
| positive | #087932 | #5FBF6F |
| negative | #BD3928 | #FF9381 |
| brand (+ button) | #005233 | #7EDFAB |
| onBrand | #FFFFFF | #002112 |
| chart ramp (5) | #004D30 #007249 #339769 #5DBD8C #84E5B0 | #87E8B3 #62C391 #40A273 #158256 #006741 |
| categories (8) | #9B4F00 #9F3C8C #006B91 #0260C7 #006F72 #704DC1 #726300 #845C00 | #FFAF74 #FFA3E6 #6ACBFF #A3C1FF #35D5DA #CBB5FF #D9C141 #F5B63D |

Contrast: all pass. light tightest: labelSecondary on canvas 4.52 (needs 4.5); dark tightest: labelSecondary on card 5.78 (needs 4.5). Accent hue 162, 134 from red, 12 from income green.

### 8. Violet

Purple primary. Not near any money meaning. The most "unlike a bank" option.

| Token | Light | Dark |
| --- | --- | --- |
| canvas | #F8F2F5 | #100D10 |
| card | #FFFFFF | #1D1B1E |
| raised | #FFFFFF | #242124 |
| fill | #EDE6EA | #282529 |
| label | #1E1A20 | #F0E9EC |
| labelSecondary | #736E73 | #9A9499 |
| labelTertiary | #AFAAAD | #615D60 |
| hairline | rgba(20,20,20,.08) | rgba(255,255,255,.07) |
| primary / accent | #8646AD | #E8BCFF |
| onPrimary | #FFFFFF | #2D0744 |
| accentText (accent as text) | #8646AD | #E8BCFF |
| primaryContainer | #F4D9FF | #4B2C5F |
| onPrimaryContainer | #350054 | #F7E1FF |
| positive | #087932 | #5FBF6F |
| negative | #BD3928 | #FF9381 |
| brand (+ button) | #8646AD | #E8BCFF |
| onBrand | #FFFFFF | #2D0744 |
| chart ramp (5) | #602584 #8449A9 #A96DCF #D192F7 #EBC3FF | #ECC7FF #D797FD #B577DA #9458B9 #793F9E |
| categories (8) | #9B4F00 #9F3C8C #006B91 #0260C7 #006F72 #704DC1 #726300 #845C00 | #FFAF74 #FFA3E6 #6ACBFF #A3C1FF #35D5DA #CBB5FF #D9C141 #F5B63D |

Contrast: all pass. light tightest: positive on fill 4.51 (needs 4.5); dark tightest: labelSecondary on card 5.76 (needs 4.5). Accent hue 316, 71 from red, 166 from income green.

### 9. Warm sand + amber

Warm neutral surfaces, amber fill with dark ink and a brown text accent. Warm and distinct from green, but only 54 degrees from the red.

| Token | Light | Dark |
| --- | --- | --- |
| canvas | #FCF2E7 | #120D07 |
| card | #FFFFFF | #211B12 |
| raised | #FFFFFF | #272117 |
| fill | #F1E6DB | #2C251A |
| label | #211B10 | #F2EAE1 |
| labelSecondary | #766E64 | #9E9589 |
| labelTertiary | #B2AAA0 | #645D55 |
| hairline | rgba(20,20,20,.08) | rgba(255,255,255,.07) |
| primary / accent | #FFBB1A | #FFC246 |
| onPrimary | #271900 | #271900 |
| accentText (accent as text) | #7C5800 | #FFBB1A |
| primaryContainer | #FFE5BB | #4C3500 |
| onPrimaryContainer | #312100 | #FFE5BB |
| positive | #087932 | #5FBF6F |
| negative | #BD3928 | #FF9381 |
| brand (+ button) | #FFBB1A | #FFC246 |
| onBrand | #271900 | #271900 |
| chart ramp (5) | #583D00 #825D00 #AF7E00 #DEA003 #FFC963 | #FFCD70 #E4A60F #BC8700 #956B00 #765300 |
| categories (8) | #9B4F00 #9F3C8C #006B91 #0260C7 #006F72 #704DC1 #726300 #845C00 | #FFAF74 #FFA3E6 #6ACBFF #A3C1FF #35D5DA #CBB5FF #D9C141 #F5B63D |

Contrast: all pass. light tightest: positive on fill 4.51 (needs 4.5); dark tightest: labelSecondary on card 5.78 (needs 4.5). Accent hue 82, 54 from red, 68 from income green.

### 10. Graphite + mint

Shipped graphite neutrals with a mint fill as the single accent, a calmer lime. Income green stays. Mint (hue 170) is 15 degrees from the income green.

| Token | Light | Dark |
| --- | --- | --- |
| canvas | #F2F2F4 | #0B0B0D |
| card | #FFFFFF | #1A1A1D |
| raised | #FFFFFF | #222226 |
| fill | #EDEDF0 | #26262A |
| label | #1C1C1E | #ECECEF |
| labelSecondary | #6C6C72 | #9C9CA3 |
| labelTertiary | #AEAEB2 | #5C5C63 |
| hairline | rgba(28,28,30,.08) | rgba(255,255,255,.07) |
| primary / accent | #41DFAD | #49E4B3 |
| onPrimary | #002116 | #002116 |
| accentText (accent as text) | #006C50 | #41DFAD |
| primaryContainer | #93FCD3 | #004230 |
| onPrimaryContainer | #002A1D | #C3F3DD |
| positive | #1A7340 | #5FCB8A |
| negative | #C23A2B | #FF7B6B |
| brand (+ button) | #41DFAD | #49E4B3 |
| onBrand | #002116 | #002116 |
| chart ramp (5) | #004C38 #007154 #009973 #16C294 #56EAB9 | #59EDBB #24C799 #00A47C #008261 #00664C |
| categories (8) | #9B4F00 #9F3C8C #006B91 #0260C7 #006F72 #704DC1 #726300 #845C00 | #FFAF74 #FFA3E6 #6ACBFF #A3C1FF #35D5DA #CBB5FF #D9C141 #F5B63D |

Contrast: all pass. light tightest: negative on fill 4.57 (needs 4.5); dark tightest: negative on fill 5.96 (needs 4.5). Accent hue 170, 143 from red, 15 from income green.

## 6. Recommendation

**Pick 5 (Teal / ocean) or 4 (Emerald + gold), and keep 10 (Graphite + mint) as the "closest to green" fallback.**

- **Why not an all-green UI (2 or 7).** Confirmed by measurement: the nearest income green is 12 to 24 degrees away from the accent. Strong hypothesis: that is too close for hue to do any work, so income would rely on "+" and the arrow alone. That is acceptable for accessibility but it removes the app's one glanceable signal.
- **4. Emerald + gold.** Closest to what the owner asked for (a green identity) while giving the app a second, non-money colour (gold) on the "+". Income green is still 18 degrees from the emerald, so the "role" rule (green text amounts only, never a green control with an amount in it) must hold. Strong hypothesis: this is the best green-flavoured option.
- **5. Teal / ocean.** Lowest conflict that still reads as "fresh money": 62 degrees from income green and 176 from red. Strong hypothesis: this keeps the meaning of green intact with the least rules to remember.
- **10. Graphite + mint.** Smallest change from r3: neutrals identical, one accent fill. Mint is 15 degrees from income green but only appears as a fill on buttons, so the role rule carries it. This is the safe choice if the owner wants it to look like the current app with "more green".
- **3. v1 lime.** Cheapest to ship, since the lime already exists, but it is the weakest as a system: lime has to stay a fill, and the owner will see it on every selected chip. Only pick it for continuity with the icon.

**Honest trade-off of all green.** You gain a single coherent brand. You lose the rule "green means money to you", which currently lets a user scan a list and find income by colour. You would replace it with sign, arrow and position, which are the accessible signals anyway, but it is a real downgrade in scan speed (Guess: I have no usage data on how much the owner or users rely on hue). A tonal green system also needs more discipline in code: no green control may sit beside an amount.

Not done: nothing in `lib/` was edited and nothing committed. If a palette is chosen, the change is confined to `DarkTuning` / `LightTuning` / `AppBrand` in `lib/core/theme.dart` plus a new accent token wired into `AppPalette`, and `palette_contrast_test.dart` should gain the accentText and onPrimary checks.
