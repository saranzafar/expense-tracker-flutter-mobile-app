# Feedback group I: The Cat

## 1. Feedback items covered
- Bring back the cat from the previous version.
- Wants it 3D, walking around, looking like a real cat.
- Reacts to taps, 50+ emotions, a "proper algorithm" deciding emotion from what the user does.
- "Cat is unpredictable: if a cat could reply it never would." (It must sometimes refuse or ignore you.)

## 2. Root cause in THIS codebase
- **Confirmed (git ae90c86, CHANGELOG.md:166):** the old cat "Xpy" was deliberately removed in v1.1.0: "It animated on every frame for as long as Home was open". So the real complaint history is a battery/frame cost, not a missing feature.
- **Confirmed (git 8fb1bd2 -> 0f7f0b3 -> f6fb4cb, lib/features/mascot/{pixel_cat,mascot_companion}.dart, 529 + 262 lines):** Xpy was a code-drawn 2D pixel cat on Home. Mood was 4 states (happy / content / worried / sleepy) derived from month net (`_moodFor`). It had speech-bubble pools, a walk (left-right glide with waddle), and tap cycling through 7 fixed faces (wink, squint, surprised, heart-eyes, star-eyes, tongue, dizzy). Tap reactions were a deterministic cycle, so it read as a toy, which is the opposite of "unpredictable".
- **Confirmed:** nothing cat-related remains in lib/ or pubspec.yaml. No Rive, Lottie or 3D package. Assets are only fonts, branding, 3 SVG illustrations. Release arm64 APK in the local build dir is ~32 MB (build/app/outputs/flutter-apk, Dec 6 build, so a local number, not the Play size).
- **Confirmed (CLAUDE.md):** constraints a new cat must respect. Glass/chrome is navigation-layer only and money rows/cards are "content layer". Transient feedback goes only to the island. `design_guard_test` scans lib/ outside core/ for raw colours, durations, gradients. schemaVersion is frozen at 8 and Drive restore refuses newer schemas, so no new table. Settings need the three-place wiring (repo, notifier, main.dart override). Clock must come from `clockProvider`.
- **Strong hypothesis:** a "realistic 3D cat with 50+ animations" is mostly an art problem, not a code problem. No one on the team has produced such an asset, and nothing in the repo suggests one exists.
- **Guess:** the owner's "3D" likely means "feels alive and cat-like", not literally a polygon mesh. A well-made 2.5D (layered 2D with parallax and shading) cat may satisfy it. Needs the owner to confirm.

## 3. How popular apps handled it
- **Duolingo (Rive):** characters are Rive state machines, with poses and mouth shapes as states, shipped as one runtime file. Rive's Lily writeup says the state machine blends animations live rather than pre-baking each reaction. https://blog.duolingo.com/world-character-visemes and https://rive.app/blog/duolingo-s-ai-powered-video-call-brings-lily-to-life (search-result summaries; I did not read the full pages).
- **Neko Atsume:** cats are not dependent on the player and "come and go freely", so players need not manage health or mood. Unpredictability comes from absence, not from an elaborate mood model. https://en.wikipedia.org/wiki/Neko_Atsume and https://medium.com/@laurielepham/neko-atsume-a-lesson-in-universal-usability-4c54a1507a84 (search summaries only).
- **Android Neko easter egg:** every attribute derives from one seed with weighted random picks (`chooseP`), so a cat is deterministic per seed and varied across seeds. Useful pattern for per-user personality. https://android.googlesource.com/platform/frameworks/base/+/android-7.1.1_r50/packages/EasterEgg/src/com/android/egg/neko/Cat.java (fetched).
- **Finch:** pet energy is fuelled by the user's real-world completions. The complaint is notifications and guilt: one reviewer "got tired of seeing the notifications" and felt guilt after lapsing. I found no Reddit thread; blog/App Store reviews only. https://www.aidorable.ai/blog/finch-app-reviews. Lesson: never punish absence, never notify from the cat.
- **Talking Tom:** reactions vary by tap zone (face, belly, feet, tail) and by touch type (poke, pet). Only fan/review sites found, no primary source. Lesson: zone-aware taps give variety cheaply.
- **Clippy:** failed on timing, control and value. Real off switch only came in 2001; internal focus groups called it "patronizing, annoying, not helpful". Suggests but never does. https://windowsforum.com/news/clippy-lessons-for-microsoft-copilot-when-assistants-become-intrusive.411922/ (summary). Lesson: the cat must not talk about money decisions, must be dismissible, and must never interrupt.
- **Finance-app mascots on Reddit:** I searched and found no usable thread. Not claiming sentiment either way.
- **Tamagotchi, Forest, Bongo Cat:** not researched in depth. I have no sources for them. Do not cite.
- **Rive cost evidence:** Rive's own docs say the widget "draws only when its Artboard changed. On frames that change nothing, the draw is skipped" (https://rive.app/docs/runtimes/flutter/flutter, fetched). Native lib size regressions are real: +1.8 MB arm64 in 0.13.0 (https://github.com/rive-app/rive-flutter/issues/367), and 16 KB page-size Play rejections on older versions (https://dev.to/uianimation/psa-for-flutter-developers-using-rive-animations-fixing-google-plays-new-16kb-page-size-error-lnd).
- **3D in Flutter:** Flutter's own blog: "Both Flutter GPU and Flutter Scene are currently in preview" and "might occasionally introduce breaking changes", Impeller required (https://flutter.dev/blog/getting-started-with-flutter-gpu).

## 4. Recommended solution

### Technical options, costed (versions from pub.dev today)
| Option | Verdict |
|---|---|
| **rive 0.14.11** (+ rive_native 0.1.11, verified publisher rive.app, ~4 months old) | Recommended. 2D/2.5D, state machine + inputs, skips draw on unchanged frames. Cost: native libs (APK growth, I did not measure; **guess** low single-digit MB per ABI), build-time download of prebuilt libs, 16 KB alignment needs a current version. |
| lottie 3.8.2 | Pure Dart, but no real interactivity (play/seek only). A 50-emotion cat with blending is awkward. Reject. |
| **flutter_scene 0.24.6** | Real 3D, pure Dart on Flutter GPU. But pre-1.0 ("minor releases can carry breaking changes"), needs Flutter 3.47+, Impeller, build hooks/native assets. Project is on Dart ^3.11.5 and Flutter was not on PATH here, so I could not verify the installed Flutter version. Risk: high. |
| model_viewer_plus 1.10.0 | WebView wrapper (webview_flutter), minSdk 24. A WebView per cat is heavy on low-end phones and cannot be driven per-frame by Dart state. Reject (strong hypothesis, not benchmarked). |
| three_js 0.3.0 | Page marks it "Legacy", Linux limited, GPU features unsupported. Reject. |
| flutter_3d_controller 2.3.0 | Also WebView based (flutter_inappwebview). Reject. |

**The call: Rive, 2.5D cat, not real 3D.** Reasons: (1) the cat was removed for per-frame cost, and a 3D scene is strictly more expensive; (2) real 3D needs a preview engine on an offline-first app that ships to Play; (3) the art for 50+ emotions is the real budget either way, and Rive lets one cat be recomposed from layers instead of authoring 50 clips. If the owner insists on 3D look: render the 3D cat in Blender to layered raster parts and rig those in Rive. That gives the shaded look at 2D cost.

### Asset (the real cost)
One Rive file, one artboard "Cat", one state machine "Brain". Roughly 12 body clips (sit, loaf, walk, trot, sleep-curl, stretch, groom, pounce, flop, knead, head-butt, tail-flick), plus independent layers: eyes (8), ears (5), tail (6), mouth/whiskers (4). Emotions are layer combinations, not clips. Marketplace rigged 3D cats cost $4-$99 (CGTrader/itch.io), but those are 3D meshes with a handful of clips, not 50 emotions. A custom Rive cat is an art commission; I have no sourced price, treat any figure as a guess.

### Where it lives (no fight with the content layer)
A fixed-height "perch" strip as an ordinary list child at the bottom of Home (not an overlay, not glass, not above any money number). The cat walks only inside that strip. It is **not** shown on Activity, Money, forms, or drawers. Optional: a long-press on the dock "+"-less area is not needed. Island remains the only text feedback; the cat shows **no speech bubbles** (avoids Clippy, and the cat "never replies" in words). Meows are optional and off by default.
Off switch: Settings -> "Show cat" (default on for new installs, one tap off; off = widget not built, zero cost). Also off automatically when `MediaQuery.disableAnimations`, battery saver, or app lifecycle is paused. Pause rendering when Home tab is hidden (tabs are kept mounted offstage: use the existing `_TabLayer` visibility).

### Emotion model (pure Dart, `lib/features/cat/data/cat_brain.dart`)
State (persisted in SharedPreferences, **no drift change**, so schema stays 8 and backups are untouched; add to Drive settings blob only if owner wants it):
- Vector in [0,1]: **affection, energy, curiosity, annoyance, trust**. A per-install seed (Neko pattern) fixes a personality: baseline offsets and a "stubbornness" scalar, so every user's cat behaves differently but consistently.
- Decay toward baseline by wall-clock time (`clockProvider`), not by a ticker. The brain is only evaluated on events and on a coarse timer (every 20-40 s while visible), never per frame.

Events (stimuli) -> deltas: record saved (energy+, curiosity+), income logged (affection+), month net negative or large expense (cat gets "wary", never "angry at the user"), app opened after 3+ days (annoyance small, then affection on return), streak days (trust+), tap (affection+ if gentle, annoyance+ if >N taps in 10 s), tap zone (head, back, tail, belly: belly raises annoyance with high stubbornness), no input for 5 min (energy-, sleep). Sources: `dataChangeProvider`, `monthSoFarProvider`, `clockProvider`, tap handler.

Selection (this is the "unpredictable" part): score every emotion = dot(weights_e, mood) + context bonus, then sample with **softmax temperature T** (T rises with curiosity, falls with energy-depletion). Add a **refusal gate** evaluated before the pick: P(ignore) = clamp(0.15 + 0.5*annoyance + 0.3*stubbornness - 0.3*affection). On refusal the cat turns away, yawns or walks off for a cooldown; the tap still gets haptic-free silence. Never refuse in the first tap after a long absence (avoid feeling broken). Hysteresis: a chosen emotion holds a minimum duration, and the same emotion cannot repeat three times running.

### 50+ named emotions (composition, not 50 clips)
Calm: content, relaxed, sleepy, drowsy, asleep, dreaming, loafing, serene. Happy: purring, delighted, playful, zoomies, proud, smug, cuddly, grateful. Curious: alert, intrigued, stalking, pouncing, investigating, confused, startled, surprised. Wary: wary, nervous, suspicious, hiding, flattened-ears, puffed, scared, worried (month net negative). Annoyed: grumpy, irritated, sulking, aloof, ignoring, offended, hissing, tail-lashing. Needy: lonely, bored, hungry, begging, clingy, sad, missing-you, neglected. Idle/odd: grooming, stretching, yawning, kneading, head-butt, slow-blink, tail-flick, staring-at-nothing, chasing-tail, falling-off, loaf-flip, sneezing. That is 56. Each maps to (body clip, eyes, ears, tail, mouth) as a table in one const file, so adding emotion 57 is data, not art.

### Files to change
New: `lib/features/cat/{data/cat_brain.dart, data/cat_prefs.dart, data/cat_provider.dart, ui/cat_perch.dart}`, `assets/cat/cat.riv`. Edit: `pubspec.yaml` (rive ^0.14.11, asset), `lib/main.dart` (`RiveNative.init()` and settings override), `lib/features/home/ui/home_page.dart` (perch slot, the one Xpy used before), Settings page toggle, `lib/core/theme.dart` only if tokens needed (cat colours live inside the .riv, outside the design_guard scan; confirm the cat's palette is neutral so it does not compete with `positive`/`negative`). Docs per CLAUDE.md: CHANGELOG, README, decisions.md, CLAUDE.md layout, plus play-data-safety (no new data collected, state is local).

## 5. Solved when
1. With cat off in Settings, the widget tree contains no Rive widget and no ticker (widget test).
2. Home hidden (other tab) or app paused: zero Rive frames advance (test via controller/visibility flag).
3. `CatBrain` unit tests with seeded Random: same seed + same events = same emotions; different seeds differ; >=56 distinct emotions reachable; refusal rate within 10-35% over 1000 simulated taps at default mood; 10 taps in 10 s raises refusal rate.
4. The same emotion never fires 3 times consecutively; first tap after 24 h absence is never refused.
5. Mood decays using `clockProvider` (pin the clock in tests).
6. Logging an expense or income changes the cat's state within 2 s without any island message or text.
7. No overlap with money UI at 1.3x text, light and dark (extend `layout_kit_test`); cat strip contributes no semantics noise (one labelled node, excludable).
8. Release arm64 APK growth from cat+Rive documented and under an agreed budget (owner sets; suggest <= 6 MB). Profile on a low-end device: Home idle-with-cat frame times within budget and no battery regression vs cat-off over 30 min (manual).
9. `design_guard_test`, `flutter analyze`, full `flutter test` pass; 16 KB alignment check passes on the AAB.

## 6. Work split
**MANUAL (owner):** decide 2.5D-Rive vs insist on real 3D (and accept the cost). Commission or draw the Rive cat (or pick a marketplace base and license it for commercial use). Approve the emotion list and personality feel. Decide default on/off for upgrading v1 users. Test on a low-end Android device and battery. Play Console: re-check data-safety (expected unchanged). Decide whether cat state should ride in the Drive backup.
**AUTONOMOUS (Claude):** CatBrain + tests, prefs/provider/settings wiring, perch widget with a placeholder .riv or a Flutter-drawn stand-in, visibility/lifecycle pausing, docs, APK-size measurement, 16 KB check, wiring the emotion table to state-machine inputs once the .riv exists.

## 7. Effort and risks
**Effort:** code M; asset L (blocks everything visible). With a placeholder rig, code can land first.
**Risks:** (a) asset quality is the product; a cheap Rive cat will look worse than the pixel Xpy. (b) rive_native build-time library download and size/alignment regressions, pin the version. (c) Battery: the exact reason Xpy was removed, so the pause rules in section 4 are mandatory, not optional. (d) Mascot fatigue, mitigated by off switch, no text, no notifications.
**Push back:** do not do literal 3D on flutter_scene now (preview, Flutter 3.47+ requirement, native assets, breaking changes) in an app shipping to Play with a lost-keystore history. Do not let the cat comment on spending: a cat that scolds about money is Clippy, and it contradicts the app's rule that ordinary spending is not alarming. "50+ emotions" should be 50+ names composed from ~25 layers; 50 bespoke clips is a budget trap. Version numbers for packages are current as of today per pub.dev; I did not install or build them.
