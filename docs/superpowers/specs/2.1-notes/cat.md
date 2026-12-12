# 2.1 notes: the cat (R-I)

Branch `feat/2.1-cat`. Route: pre-rendered 3D (three.js model from the concept, rendered headless to WebP atlases, drawn with `Canvas.drawAtlas`).

## (a) CHANGELOG lines

### Added
- A black cat that lives on Home. It walks to the balance and sits beside the digits, grooms, licks a leg, lies down, stretches, naps, flicks its tail, startles and turns its back when it is cross. It has 60 named moods and a personality that is different on every install.
- Tap the cat to interact. It often says no (it turns away, yawns or washes itself), more so if you poke it repeatedly.
- The cat reacts to your money: it perks up when you log something, celebrates income, sulks after a big expense, misses you after a few days away and sleeps at night.
- Settings > Companion > Cat turns it off completely.

### Changed
- None.

### Fixed
- None.

## (b) CLAUDE.md additions

**Layout** (add under `features/` in the tree): `features/cat/ · data/ (CatBrain, emotion table, manifest, world + path planner, actor, prefs, assets) and ui/ (CatLayer, CatPerch, CatScrollGate, Settings row)`. Also `tool/cat/`: `render_cat.js · cat_rig.js · cat_clips.js · cat_page.js` and `assets/cat/` (`manifest.json` + `light/` `dark/` WebP atlases).

**State management**: add `catEnabledProvider` to the list of settings notifiers overridden in `main.dart` (with `catSeedProvider` and `catAbsenceHoursProvider` values). Its default in tests is **off**, in a real install **on**.

**New section, after Search:**

> ## The cat
>
> `lib/features/cat/`. A pre-rendered 3D black cat on Home. Pure Dart brain and actor, one overlay widget.
>
> - **Assets are generated, not drawn.** `node tool/cat/render_cat.js` lifts three.js out of `docs/superpowers/specs/2026-12-12-cat-concept.html`, builds the model in `cat_rig.js`, animates the 11 clips in `cat_clips.js` and renders each frame in headless Chrome (SwiftShader) at 256 px, 4x supersampled, into `assets/cat/{light,dark}/<clip>.webp` plus `assets/cat/manifest.json` (frame counts, fps, hub poses, per-frame tight bounds, anchor). Needs Google Chrome and `cwebp` (`brew install webp`). The dark variant has a rim light: 80 to 88 percent of its edge pixels are at 3:1 or better against `#0B0B0D` (light: 99 percent). Ears are sharp extruded triangles with an inner-ear tint. Change the look by editing the rig and re-running; commit the atlases.
> - **Clips face right**; Flutter mirrors for left. Each clip is an optional intro (plays once, backwards to leave) plus a loop. Two hub poses, standing and sitting, chain the clips: `sit`'s intro is stand to sit, reversed it is sit to stand.
> - **CatBrain** (`data/cat_brain.dart`): five moods (affection, energy, curiosity, annoyance, trust) drifting to a per-install baseline; a softmax over the 60 emotions in `cat_emotions.dart`; a refusal gate on taps (more refusals the more it is poked; the first touch after a long absence is always welcome); never the same emotion three times in a row; own Mulberry32 RNG so a seed replays exactly. It never shows text. Decay reads `clockProvider` time, never `DateTime.now()`. Events: `classifyStatsChange` turns a rise in this month's income or expense (from `dashboardStatsProvider`) into income, recordSaved or bigExpense (adds at least 35 percent of the month so far).
> - **Emotions are composed.** An emotion is a clip plus modifiers (playback rate, hold time, preferred perch, back turned, `CatFx` tilt/puff/hop/bob). Adding a mood is a table row, not a render.
> - **Keep-outs and perches.** Every `AppRollingMoney` / `AppMoneyText` and every `StatTile` value registers its rect with `PerchRegistry.shared` through `CatPerch.keepOut` (no render object, no rebuilds: it registers a rect getter that is read only when the cat plans). The cat's footprint (the sprite's opaque bounds per clip, from the manifest) never overlaps one, at a perch or on the way: `CatNav` is A* on a grid over obstacles grown by the footprint, then string-pulled. Perches are `CatPerch(kind, placement)` wrappers: balance gutter (right of the digits), the hero card's top edge, tile top edges, left of an Up next amount, and the dock lane. Rects of widgets inside an offstage tab are ignored. Locked by `test/cat_actor_test.dart` (20 simulated minutes, six seeds, zero overlap frames).
> - **Cost model.** One `drawAtlas` per frame inside a `RepaintBoundary`. One `Ticker` that runs only while something changes: it stops when the cat holds a pose (breathing loops freeze after about 3 s), is hidden (not Home, a drawer or page above, the keyboard, scrolling, app paused), under reduced motion (the cat just sits at a perch), and does not exist when the toggle is off. While still, a plain `Timer` wakes the brain. Up to six atlases are decoded at once (6 to 12 MB each) and evicted least recently used.
> - **Layering.** `CatLayer` is in `HomeShell`'s body stack above the tabs and below the "+" tray; sheets, drawers and the island sit above the whole shell. Hit-testing is the sprite's current-frame bounds only (`CustomPainter.hitTest`); everything else taps through. The layer is excluded from semantics: it is decorative.
> - **Settings.** `catEnabledProvider` (repo, notifier, `main.dart` override), own small Settings > Companion group.

**Testing list**: add `cat_brain_test` (determinism, 60 reachable emotions, refusal rates, no three repeats, absence, decay), `cat_actor_test` (keep-out simulation, planner, perches, idle-still, hit bounds), `cat_layer_test` (off builds nothing, idle stops the ticker, hidden states, reduced motion, tap-through, keep-out registration).

## (c) docs/decisions.md rows

| Decision | Why |
| --- | --- |
| The cat is pre-rendered frames, not a real-time 3D scene | `flutter_scene` needs a newer Flutter than 3.44 and is pre-1.0; WebView and engine embeds cost size and battery. Atlases cost one `drawAtlas`. |
| Atlases are 256 px cells (drawn at 128 logical, 2x), 8 columns, at most 64 frames | Keeps every atlas at 2048 px wide, inside the guaranteed texture size on low-end GPUs, and the total under 2 MB. |
| Emotions are table rows over 11 clips plus modifiers | 60 emotions at one clip each would be 60 renders. The mood vector, perch and timing carry the personality. |
| `CatPerch` uses a shared registry, not a provider | Tiles built in tests or previews without a `ProviderScope` must keep working (`StatTile`, money widgets are everywhere). |
| Keep-outs are registered inside `AppMoneyText` / `AppRollingMoney` / `StatTile`, not at each call site | "Every amount" stays true when a screen is added. Offstage tabs are filtered by `RenderOffstage`. |
| The cat is mounted in the shell, not in `MaterialApp.builder` | Sheets, drawers and the island then cover it for free, and it lives and dies with Home. |
| The cat toggle defaults on for installs and off in tests | The first-run delight is the point; tests must not depend on decoding assets. |

## (d) Privacy and data safety

No change to what is collected or sent. Everything is local. Three SharedPreferences keys: `cat_enabled`, `cat_seed` (a random personality seed) and `cat_last_seen_ms` (when the app was last in the foreground, to decide whether the cat "missed" you). None is in the Drive backup or the Supabase sync, so a restored backup starts a new cat. `docs/privacy-policy.md` and `docs/play-data-safety.md` need no edit.

## (e) Manual steps for the owner

1. **Profile on a low-end phone** (Flutter DevTools, profile build): Home idle with the cat walking, then scroll, then open a drawer. Expect the raster thread to stay flat and the ticker to stop when the cat sits. I could not run a device here (the emulator is reserved).
2. **Look at it.** The frames were checked in the pipeline and in a widget test render, not on a device. Check the ears, the dark-mode rim and the walk speed (`CatActor.walkUnitsPerSecond` is 0.75 and may skate a little; tune it).
3. **APK size.** Estimate: +1.6 MB per ABI APK (1.57 MB of WebP, which does not compress further, plus a 10 KB manifest, plus about 60 KB of Dart). Measure with `tool/build_release.sh` before and after. Budget was 6 MB.
4. **Regenerate** after any change to the rig or clips: `brew install webp` once, then `node tool/cat/render_cat.js` (about 75 s). Options: `--clips walk,sit`, `--variants dark`, `--q 80`, `--work <dir>`. Set `CHROME` if Chrome is not in /Applications.
5. **CHANGELOG, CLAUDE.md, decisions.md** from this file at integration.

## (f) Not done, and why

- **No on-device check** (see 1). The only visual check was a widget-test render of the real atlases in the real layer; it confirmed scale, anchor, mirroring and light/dark selection.
- **Variety inside a clip family is thin.** 60 emotions share 11 clips. A content cat and a serene cat look the same apart from timing and modifiers. More clips (yawn, head-butt, knead, sneeze) are a render-script addition, and about 150 KB each.
- **Dark-mode edge contrast is 80 to 88 percent of edge pixels at 3:1**, not 100. The rim is a fresnel term, so the underside of paws and the back of the tail catch less light. Raising it further makes the cat look glassy. The concept had the same trade-off.
- **No "zzz" or speech marks.** The concept drew those in DOM; I left them out so nothing text-like appears (taps are never answered with text).
- **Atlas memory.** Up to six decoded atlases (6 to 12 MB each) can be live. If a profile shows pressure, lower `CatLayerState._atlasCap` to 4.
- **The cat is Home only**, by design (PRD).
- **Cat prefs are not in the Drive backup** (a restore starts a new cat).
- **Chrome/SwiftShader output is deterministic per build but not across versions**, so regenerating may change bytes slightly.
- No schema change, so no drift migration test was needed.
