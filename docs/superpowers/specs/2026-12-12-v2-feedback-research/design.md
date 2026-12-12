# Group C: Visual design (r4 colour direction)

## 1. Feedback items covered
1. v2 is "really dull", "just black and white", "feels like 1998 software", v1 "had good colors" and "looked clear".
2. "Overcrowded". Owner suspects missing colour.
3. "Should look like variant 2 - cool features, smooth experience."
4. Owner likes the Dynamic Island notifications and wants more of them, possibly in colour.

## 2. Root cause in THIS codebase
- **Confirmed (lib/core/theme.dart:85-160, DarkTuning/LightTuning).** Every surface and text token is a neutral grey. The only chromatic tokens are `positive` (#1A7340 / #5FCB8A) and `negative` (#C23A2B / #FF7B6B). `docs/decisions.md:27` records this as deliberate ("monochrome plus two meanings"). The complaint is the stated design working as intended.
- **Confirmed (docs/prd/assets/goldens/home-light.png, insights-dark.png).** Home is one white hero plus four white tiles on grey. Insights category bars and chart are all ink/white. Category glyphs are ink on a grey tile (CLAUDE.md: "no colour per category"). Nothing but numbers carries hue, so a screen of six cards has no entry point.
- **Confirmed (docs/prd/assets/01-home-scrolled.png, 02-records.png: v1).** v1 was black ink + lime accent: lime income, red expense, lime-tinted income icon tiles, black active-tab pill with a lime label, lime buttons. Users remember that as "good colors". r3 kept lime only for the dock "+" and the onboarding mark.
- **Confirmed (decisions.md:27).** The r3 rationale is real but over-applied. "Expenses red = alarm everywhere" and "lime is 1.4:1 as text" were valid. Neither requires removing hue from icons, charts, hero, selection and buttons. Those need no alarm value.
- **Strong hypothesis (item 2, overcrowded).** Density is a hierarchy problem, not a count problem. With one grey level family, 4 stat tiles + hero + Up next + dock all weigh the same. v1's Home had fewer blocks (chart + recent). Colour would help scanning, but Home also needs fewer tiles above the fold. I can't prove how much each contributes.
- **Strong hypothesis (item 3).** "Variant 2" likely means the 2.0 feature set (Groups, Insights, Money). The reviewer wants it with v1 energy. Not literally a request to revert.
- **Confirmed (dynamic_island.dart:272-303).** The island is already structured by state (Undo, Saved, Live, Syncing, Synced, SyncProblem, Offline, Info). All glyphs use `_p.label` except SyncProblem (`_p.negative`). Colour by meaning is a small change. Saved always shows `AppIcons.check`, so the icon never varies.
- **Confirmed (test/design_guard_test.dart:99-114).** The guard fails on `Color(0x...)` outside core, gradients, and `AppBrand.`/`AppColors.green` in features. Any r4 colour must be added to `core/theme.dart` and read through `context.palette`. This is a feature: it forces a token table.

## 3. How other apps handled the same complaint
- **iOS 26 Liquid Glass.** Criticism was legibility and contrast: MacRumors collected "contrast is awful", "hard to read things like notifications" (https://www.macrumors.com/2025/09/17/ios-26-liquid-glass-critiques/). Apple added a Clear/Tinted switch in 26.1 because users "wanted the option to set a more opaque look" (https://techcrunch.com/2025/10/20/apple-will-let-users-roll-back-the-liquid-glass-look-with-new-tinted-option/). Lesson: ship the opinionated look, then give a user-level dial. Apple did not revert.
- **iOS 7.** Secondary sources say 7.1 added Reduce Transparency and Increase Contrast and darkened pastels (https://cultofmac.com/271539/bright-tone-ios-7-visuals-ios-tips). I found no primary Apple statement from 2013. Treat as context, not a citation for specifics.
- **Revolut redesign.** Play Store reviewers call a redesign confusing; replies only say feedback was passed on (https://play.google.com/store/apps/details/Revolut?id=com.revolut.revolut). App Store reviewer credits an "option to keep the old interface". Lesson: complaints about hard-to-find things are layout, not colour.
- **Monzo 2022 refresh.** Monzo said it "felt limited by the colours and assets we had to work with", kept hot coral as lead, and added secondary colours "for extra bursts of energy" (https://monzo.com/blog/weve-had-a-little-makeover). Direct precedent: one brand colour plus a controlled secondary set. The page has no accessibility statement.
- **Material 3 / Material You.** One seed colour expands via HCT into tonal palettes; tone 40 on light, tone 80 on dark for primary roles. Secondary source: https://coloracci.ai/blog/material-design-3-color-system. I did not reach m3.material.io; verify there before citing tone numbers. This is the established "accent picker without losing contrast" mechanism.
- **Spotify.** Backlash was about removed functionality, and Spotify reverted the repeat-button move (https://www.phonearena.com/news/spotify-repeat-button-now-playing-screen-app-update_id114354). No colour-specific Spotify complaint found.
- **Instagram 2016.** Logo backlash ("travesty", Adweek) over flat gradient icon (https://www.creativebloq.com/design/branding/rebrand-revisited-instagrams-controversial-2016-redesign). Not a direct analogue; it was brand identity.
- **Not found:** Cash App monochrome complaints, Reddit threads on "new UI too grey". My searches returned none. I am not citing any.

## 4. Recommended solution: "r4: ink plus hue where it is free"
Principle: keep the alarm rule (red = owe/overdue/destructive, green = money to you). Add hue only to things with no alarm value: category identity, selection/primary actions, hero, charts. Avoid red-orange and green hues in the decorative set so alarm stays unique.

**A. Per-category hue (7 families, low saturation).** Tile = hue at 14% (light) or 18% (dark) over `card`; glyph = hue. Contrast of glyph on its tile (script: /private/tmp/claude-501/s/840012298569/scratchpad/c3.js):

| Family | Light glyph | on tile | Dark glyph | on tile |
|---|---|---|---|---|
| food (amber) | #A64A08 | 4.76 | #F2A65A | 6.00 |
| transport (blue) | #1A64A6 | 5.00 | #6DB3F2 | 5.51 |
| home (violet) | #6D4FC2 | 4.84 | #B7A0F5 | 5.52 |
| shopping (magenta) | #B8327A | 4.50 | #F19AC8 | 5.90 |
| health (teal) | #0F766E | 4.50 | #5CD3C6 | 6.54 |
| fun (cyan) | #0C6E8A | 4.76 | #6FD0EC | 6.62 |
| bills (slate-blue) | #475A8C | 5.51 | #9DB0E6 | 5.69 |
| other (olive) | #6B6B3A | 4.59 | #CFCB86 | 6.84 |

I rejected orange-red (#B23A0A, 4.82) because it reads as `negative` (#C23A2B). Teal and cyan are close; if the owner dislikes it, merge them.
Mapping: no schema change. Hash `categoryId` or name into the family (stable), with `iconForCategory` unchanged. Same family colours the Insights bars and chart segments. This is the single biggest "v1 energy" win.

**B. User-selectable accent (6 swatches).** Drives primary button fill, selected segment, toggle, progress rails, links and the active dock label. Contrast (accent on white card / on #1A1A1D card; white text on accent / dark text on dark accent):

| Accent | Light | on card | Dark | on card |
|---|---|---|---|---|
| Indigo (default) | #4452D6 | 6.13 | #A3ABFF | 8.12 |
| Teal | #0B7A75 | 5.18 | #4FD1C5 | 9.31 |
| Violet | #7B3FD0 | 6.06 | #C3A2FF | 8.21 |
| Coral | #C8442F | 4.86 | #FF9A85 | 8.44 |
| Amber | #9A5B00 | 5.43 | #F5B544 | 9.57 |
| Lime (v1) | #4D7C0F | 4.99 | #A4F133 | 12.57 |

Notes: coral on the light canvas is 4.34 (fails AA there; fine on cards only), so exclude coral or darken to ~#BE3F2B. Coral also sits near `negative`; I'd drop it. Keep the lime as a pick: it is the nostalgia option and the existing `brand`. Default: I would pick Indigo, because blue/violet cannot be confused with the green/red meanings, and the dock "+" stays brand lime. Reverse CLAUDE.md's "selection is ink" rule: selection becomes accent. Accent text on a coloured fill: use white (light) / #0B0B0D (dark), all >= 4.9 above.

**C. Tinted hero.** Hero card fill = accent at 10% (light) / 14% (dark) over `card`. Measured: label 14.7 / 11.3, labelSecondary 4.51-4.58 light and 4.53-4.90 dark, positive 5.1 / 6.1+. labelSecondary margin is thin (about 4.5), so use 8% in light or lift the token. Tint is a flat fill (no gradient; guard forbids it).

**D. Island by meaning** (keeps all rules: one surface, priority slots, no SnackBars, drop don't queue):
- Add a `tone` (neutral / positive / negative / accent) to Saved, Info, Undo. Leading glyph tile gets the tone at 18% tint and the glyph in the tone colour. The pill itself stays near-black/ink so contrast is bounded.
- Saved income: positive tone + `south_west` icon; saved expense: ink + `check`; loan saved: accent + loan icon; deleted: neutral + delete icon; error/parked: negative.
- Undo ring takes the tone of the thing deleted. SyncProblem already negative. Synced stays neutral (ink); green still means money.
- Files: island_state.dart (add `IslandTone`), island_controller.dart (`showSaved({tone, icon})`), dynamic_island.dart (`_GlyphTile`), plus callers. Add islands tests to island_test.dart.

**E. Density (separate from colour).** On Home, merge Income/Spent into one tile or put them into the hero footer, and show 2 not 3 Up-next rows by default. Keep the 4-tab dock. Verify with a screenshot tour before and after; I cannot measure "overcrowded" from the repo.

**F. Files and process.**
- `lib/core/theme.dart`: add `CategoryHue` table to Dark/LightTuning, `accent`/`onAccent`/`accentTint` to `AppPalette` (and its lerp, copyWith), `AppPalette.of(brightness, accent)`.
- Persisted `accentProvider` wired in three places (repo, notifier, main.dart overrides), as CLAUDE.md requires. Add a Settings row with 6 swatches. Also include accent in the Drive backup settings payload.
- `category_icons.dart` / `CategoryGlyph`: read hue; `insights.dart` chart colours.
- Update `palette_contrast_test.dart`: loop over all accents x both themes and all category hues; `design_guard_test` unchanged. Update goldens, `decisions.md` (new r4 row superseding r3), CLAUDE.md design section, CHANGELOG.
- Packages: **none required**. Material You wallpaper colour (`dynamic_color` 2.1.0, `material_color_utilities` 0.13.1, both confirmed via pub.dev API) is optional and would defeat the hand-verified contrast table, so I'd skip it for now. `flex_color_scheme`: search results conflicted (8.4 vs 9.0.0), and it duplicates the existing token system. Don't add.

## 5. Solved when
1. Home and Insights screenshots (light and dark) show at least 3 distinct hues beyond ink/green/red without the owner calling it "black and white". Owner sign-off on goldens.
2. Every category tile/glyph pair >= 4.5:1; every accent on card/canvas >= 4.5:1 (or documented exception); asserted in `palette_contrast_test`, for all accents x both themes.
3. `negative` and `positive` remain the only red/green hues: test asserts hue distance of each category hue and accent from both is above a threshold (e.g. >= 25 degrees in HSL).
4. Accent persists across restart (shell_boot test) and backup/restore.
5. Island: each of Saved/Info/Undo accepts a tone; widget test shows tone glyph colour for income, expense and error; offline/problem still outrank a Saved.
6. `design_guard_test`, `glass_contrast_test`, `flutter analyze`, full `flutter test` pass; the Home first screen holds at most 4 blocks above the dock.

## 6. Work split
**MANUAL (owner):** decide default accent and which swatches survive; approve category-hue assignment; try on a real device in sunlight (contrast numbers don't replace this); decide whether lime comes back as default; replace README/Play screenshots after the change; decide how much to cut from Home.
**AUTONOMOUS (Claude):** palette tokens and tests, accent provider and settings UI, category hue mapping, chart/bar colouring, island tone API and callers, Home density change, goldens, `tool/ui_tour.sh` runs, docs (decisions, CLAUDE.md, CHANGELOG).

## 7. Effort and risks
**Effort: M** (palette + category + accent + island tone: about 2-3 days; Home density reshuffle adds S). Island alone is S.
**Risks:** (a) Overturning the r3 decision. Do it explicitly in `decisions.md`, keep the alarm rule. (b) Accent in 6 hues x 2 themes multiplies golden and contrast matrices; cap at 5-6. (c) Glass app bar/dock over tinted content: re-run `glass_contrast_test`. (d) Category hue derived by hash can give surprising colours for user-named categories; offer a manual override later only if asked (would need a schema change; schema is frozen at v8, so use SharedPreferences map). 
**Push back:** do not revert to v1's lime-on-white text (1.4:1 as text, a known failure) or red expenses. Do not add a Material You wallpaper mode now. Colour alone will not fix "overcrowded": that claim is a guess until Home is thinned and re-shown to the same users. Treat the feedback as 3 reviewers' opinion until a second round confirms; the one cheap test is shipping category hues + tinted hero alone first.
