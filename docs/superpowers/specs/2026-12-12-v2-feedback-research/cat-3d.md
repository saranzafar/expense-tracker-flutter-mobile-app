# Cat, revised brief: a 3D black cat that roams the screen

Date: 2026-12-12. Supersedes the "perch strip" layout and the Rive 2.5D call in [cat.md](cat.md). The CatBrain model in cat.md is kept and extended (section 6).
Companion prototype: [../2026-12-12-cat-concept.html](../2026-12-12-cat-concept.html), self-contained, no network.

Confidence labels: **Confirmed** (I read the primary source or measured it), **Strong hypothesis** (several secondary sources agree, or it follows from confirmed facts), **Guess** (my estimate, nothing cited).
Where a page returned 403 to me (Adobe, ArtStation, Upwork, Fiverr) I say so and the claim is only as good as the search-result summary.

## 1. The call

**Ship pre-rendered 3D. Do not ship real-time 3D yet.**

1. Model, rig and animate the cat once in Blender. Render each clip to transparent image sequences (body, tail, eyes, and a separate rim-light layer). Pack them into WebP atlases. Flutter draws frames with `drawAtlas`, no native engine, no new platform dependency.
2. Keep `flutter_scene` as a time-boxed spike (2 days, section 4). If it passes on a low-end phone, the same rigged model drives it with no new art, and we can drop the sprites.
3. Everything else (Unity, Filament platform views, WebView viewers, Lottie) is rejected for this app.

Why, in one paragraph: the old cat was removed in v1.1.0 for animating every frame (confirmed in cat.md). Real-time 3D is strictly more GPU work than that cat. The only credible Flutter engine, `flutter_scene`, is pre-1.0 and needs Flutter 3.47 or newer. Pre-rendered frames look 3D, cost about what a 2D sprite costs, and run on every device the app already supports.

What you give up with sprites, honestly: the cat can only face the directions we rendered (we render three and mirror), every new pose is a re-render, and emotions compose from a smaller set of layers than live 3D would allow. Section 3 costs this.

## 2. Prior art: how roaming pets avoid being a nuisance

Sources are search-result summaries unless stated. I could not retrieve any Reddit thread (search returned none). Treat sentiment as indicative.

| Product | What happened | Lesson for us |
|---|---|---|
| Desktop Goose | Disruptive by design. It grabs the mouse and drags windows. Users ask how to close it without deleting it. Answer is hold Esc or kill the process. https://samperson.itch.io/desktop-goose/comments?after=1051 , https://getanimate.app/desktop-pet-software-list (Strong hypothesis, forum/aggregator summaries) | A pet must never take input it was not given. A one-tap off switch is part of the design, not a setting buried deep. |
| Shimeji | Complaints found are about setup (Java runtime, fragmented forks), not behaviour. https://pets-therapy.com/best-desktop-pets-apps.html (Guess: behaviour complaints may exist, I did not find them) | Nothing on blocking. Do not cite Shimeji as evidence either way. |
| Neko / oneko / ANeko | Cat chases the cursor (or your finger on Android), sleeps when it catches it. ANeko Reborn draws over other apps. https://en.wikipedia.org/wiki/Neko_(software) , https://zapstore.dev/apps/org.nqmgaming.aneko , HN thread exists at https://news.ycombinator.com/item?id=32641192 (listing only, not read) | The cat's goal is the user's pointer, so it is always on top of what you are doing. Ours has goals that are places (perches), never the finger. |
| Android Neko easter egg | One seed drives every attribute (confirmed in cat.md). | Per-install personality seed, already in CatBrain. |
| Clippy | Failed on timing, awareness of attention, and control. Idle animations were themselves a distraction. https://medium.com/@Ramshaq/clippy-was-right-the-rise-and-fall-of-annoying-assistants-4738b76471e4 , https://windowsforum.com/news/clippy-lessons-for-microsoft-copilot-when-assistants-become-intrusive.411922/ | No speech, no advice about money, no interruptions. Idle motion is allowed to be boring and rare. |
| BonziBuddy | Hated mostly for ads, data collection and being hard to remove. One reader complaint: it "kept popping up and obscuring things you needed to see". https://en.wikipedia.org/wiki/BonziBuddy , https://www.techbloat.com/a-brief-history-of-bonzibuddy-friendly-malware.html | The obscuring complaint is the one that applies. Hence the keep-out rule below. |
| Pou / Talking Tom | Pou reviewers describe it as ad-free; Talking Tom reviews are dominated by ads, including accidental taps on the pet launching long videos. https://apps.apple.com/gb/app/my-talking-tom/id657500465?see-all=reviews&platform=iphone | Tapping the pet must never lead anywhere else. Tap on the cat only ever changes the cat. |
| Finch | No Reddit found. Blog reviews split between "daily nudges feel optimistic" and "tired of the notifications" (cat.md). | Cat never sends a notification. Absence is never punished. |
| Dynamic Island pets (Pixel Pals, Pebbo) | The pet lives inside the island as a Live Activity, so it can never overlap content. https://www.digitaltrends.com/phones/pixel-pals-app-iphone-14-pro-dynamic-island-pet-cute/ , https://fueled.com/blog/pixel-pals/ , https://apps.apple.com/us/app/pebbo-dynamic-island-pets/id6794359468 | They avoid the problem by having a reserved slot. Our island is reserved for transient feedback (CLAUDE.md), so the cat gets perches instead. |
| Bongo Cat (Steam) | Community threads about CPU use (about 10% on one Ryzen 5700X until VSync was turned off), stutter in other games, "always on top" bugs. https://steamcommunity.com/app/3419430/discussions/0/597410286607041767/ , https://steamcommunity.com/app/3419430/discussions/0/580550781202208256/ (Confirmed these threads exist; numbers are one user's report) | Idle render cost is what users complain about, same as our own Xpy history. Budget it and cap it. |
| Duolingo (Rive) | Characters are Rive state machines (cat.md, summaries only). | Not a roaming pet. Relevant only for "state machine blends live". |

**Design rules that fall out of this** (all implemented in the concept):
1. A pet is allowed to be ignored. Never block, never speak, never notify.
2. It moves only between declared places, and it never stops mid-route over content.
3. Real off switch, and automatic off for reduced motion and battery saver.
4. Idle cost is capped (30 fps while sitting, 15 fps on battery saver, 0 when hidden).

## 3. Getting a real-looking 3D black cat into Flutter on Android

Versions looked up on pub.dev today (2026-12-12) through https://pub.dev/api/packages/NAME. The project's `pubspec.yaml` says `sdk: ^3.11.5` (confirmed). Flutter itself is not on PATH in this environment, so I could not verify which Flutter version the project builds with.

| Route | Version today | Fidelity | APK / size | GPU, battery | Transparent over Flutter UI | Tap hit-test | Switch clips live | Verdict |
|---|---|---|---|---|---|---|---|---|
| **a1. flutter_scene** (Flutter GPU) | 0.24.6, 2026-11-24, Flutter >=3.47, Dart ^3.10 (Confirmed) | High: PBR, skinned meshes, morph targets, blended animation, glTF/.glb import (Confirmed on https://pub.dev/packages/flutter_scene) | Not measured. Engine is Dart plus shaders, but Flutter GPU needs a manifest flag on Android (Confirmed) | Continuous 3D draw. Not benchmarked. Strong hypothesis it is the heaviest option on a low-end GPU | **Not verified.** It is a Flutter widget (`SceneView`), not a platform view, so compositing with widgets is plausible. I found no doc on a transparent background. Guess | Raycast picking listed in its README (Confirmed). Pointer events still need our own wrapper | Yes, native blending | **Spike only.** Pre-1.0, "minor releases can carry breaking changes" (Confirmed), needs Flutter 3.47+ |
| a2. Filament via **thermion_flutter** | 0.8.0, 2026-12-01, needs Dart >=3.12 and Flutter >=3.44 (Confirmed), Filament 1.81.0 per https://thermion.dev | High | Not measured; native Filament libs | Native renderer, good. Not benchmarked | Filament supports a translucent blend mode on Android (https://github.com/google/filament/discussions/6746), Thermion's viewer exposes a `background` color. Whether the Flutter plugin composites with alpha: **not verified** | Not verified | Yes | Reject. Needs Dart >=3.12, above this project's floor, and a native renderer is the larger maintenance burden |
| a3. **flutter_unity_widget** | 2022.2.1, last published 2024-01-08 (Confirmed), almost three years stale | High | Unity runtime is large. No number sourced. Guess: tens of MB | Heavy, runs a second engine | Known problem: opaque background, needs a Unity camera alpha-0 clear plus native view edits, results vary by version. https://github.com/juicycleff/flutter-unity-view-widget/issues/190 (Confirmed, fetched) | Via Unity | Yes | **Reject.** Stale, heavy, transparency is a known fight. A newer `unity_kit` 2.3.0 (2026-12-02) claims a transparent mode, I only saw iOS snippets. Not evaluated |
| a4. **model_viewer_plus** | 1.10.0, 2025-11-26 | Good (three.js in a WebView) | Small package, but a WebView | A WebView per cat. Strong hypothesis: poor on low-end | WebView over Flutter content is a known pain | Inside web content | Limited | Reject |
| a5. **three_js** (Dart port) | 0.3.0, 2026-05-02 | Medium | Pure Dart | Dart-side software overhead (Guess) | Not verified | Own | Yes | Reject, cat.md marks it "Legacy" |
| **b. Pre-rendered frames** (Blender to WebP atlas) | No dependency (uses `dart:ui`) | Looks 3D because it was 3D. Fur, lighting and rim are baked | **Measured on the concept:** a 380x300 lossy WebP frame of the procedural cat is 3.6 to 4.6 KB (PNG about 30 KB). A real fur-textured cat will be larger. Guess: 3 to 5x. For about 170 frames that is roughly 2 to 3.5 MB measured-scaled, up to about 8 MB worst case (arithmetic mine, not measured on a real asset) | Cheapest. One atlas blit per frame. Guess: well under 1 ms raster | Yes, plain RGBA in Flutter | Our own: per-clip alpha mask, or an ellipse. Trivial | Yes, by choosing the next clip. Blends only through authored transition frames | **Recommended** |
| c. **Rive** (raster mesh and bones) | rive 0.14.11, 2026-08-03 | Mesh deformation on raster images exists (https://rive.app/docs/editor/manipulating-shapes/meshes , /bones). Confirmed on the docs via search summary | Past regressions: +1.8 MB arm64 on one upgrade, `librive_text.so` about 1.3 MB (https://github.com/rive-app/rive-flutter/issues/367, Confirmed, fetched) | Skips draw on unchanged frames (cat.md, fetched) | Yes, ordinary widget | Via listeners or our own | Yes, state machine | Fallback if the artist is a Rive animator. Otherwise it adds a native lib and a second authoring tool for no gain over b |
| d. **Lottie** | 3.8.2, 2026-11-02, needs Flutter >=3.47 | Vector, flat | Small | Light | Yes | Own | Play/seek only | Reject, no live blending, same Flutter floor as flutter_scene |

### How route b handles the things real 3D gets for free

- **Direction.** The concept turns the cat to face its heading with one yaw angle. With sprites we render **three facings** (side, toward, away) and mirror the side one. Walking is restricted to horizontal and vertical segments, so the planner emits axis-aligned paths. Sit, groom, lick, lie, sleep and stretch are side clips only. Honest cost: roughly 3 walk facings x 16 frames + 6 clips x 20 frames = about 170 frames.
- **Emotions as composition** (cat.md's key idea). Render the cat as separable layers: body, tail (4 states), eyes (5 states), ears (5 states), and a rim-light layer. 60 emotions then stay data, not 60 renders. Layers cost more atlas space (Guess: +50%) and more draw calls (4 to 5 per frame, still tiny).
- **Rim layer** so dark and light can differ without a second bake. See section 5.

### Real-time spike, to decide if sprites are ever replaced (2 days, manual device work)
Run `flutter_scene` with the same .glb on a low-end Android phone, one `SceneView` of about 190x150 logical px over the Home screen. Pass criteria: transparent background shows Home beneath (the Guess in the table), raster frame time within budget, 30 min on battery saver is not worse than cat-off, Flutter 3.47 builds the app. If any fail, stay on sprites.

## 4. Assets: where a rigged black cat can come from

| Source | What I found | Fit |
|---|---|---|
| **Quaternius** (CC0) | The Ultimate Animated Animal Pack has 12 animals with 12+ animations each, FBX/OBJ/glTF/Blend, CC0, free for commercial use. The page does not name the animals and does not mention a cat. https://quaternius.com/packs/ultimateanimatedanimals.html (Confirmed, fetched). A cat appears in the Ultimate Monsters Bundle with attack, death and walk only (poly.pizza listing, search summary) | Licence is perfect, but low-poly style and no groom, lick, sleep, lie. Not enough clips |
| **Sketchfab** | "Black Cat" by Adam (shaow798): CC BY 4.0, fully rigged, 6.4k triangles. Page does not say whether clips are included. https://sketchfab.com/3d-models/black-cat-44734c6bb2994e148ed42952bf1917b4 (Confirmed, fetched). CC BY needs credit (About screen). Other rigged cats exist; I did not check each licence | Good rigging base for a prototype. You still author the clips |
| **ArtStation Marketplace** | Listings for rigged cats, including "Fur Cat Black Rigged and Animated in Blender" (https://www.artstation.com/marketplace/p/k1Pm9/fur-cat-black-rigged-and-animated-in-blender , 403 to me, price and clips not read). Search summaries: a cartoon cat at $19.99 with an unlimited-commercial licence, a kitten at $20 Extended Commercial with 18 animations, cheaper tiers licensed to a single user only (Strong hypothesis, not page-verified) | Best value for a base mesh. Must buy the extended commercial licence, a "single user" tier does not cover a shipped app |
| **Mixamo** | Auto-rigger and library are for bipedal humanoids only. Adobe's FAQ is the primary source, https://helpx.adobe.com/creative-cloud/faq/mixamo-faq.html , 403 to me. Several independent write-ups say the same (Strong hypothesis) | **Cannot be used for a cat.** Do not plan on it |
| **Unity Asset Store, CGTrader, TurboSquid** | Not researched. cat.md's "$4 to $99" range is unsourced | Unknown. Check licence for app embedding before buying anything |
| **Commission** | Fiverr (pages 403, search summary only): animal rigging gigs start around $10 to $15, stylised animal modelling $35 to $45, realistic animal with fur, rig and animation $50 to $100. These are "From" prices, not project costs. Upwork 3D animators: roughly $17 to $30/h, median $25, advanced tier $60 (https://www.upwork.com/hire/3d-animators/cost/ , 403 to me, summary only). An independent guide puts US freelance 3D at $50 to $100/h | **My estimate (Guess, arithmetic on the cited rates):** model + rig + 14 to 16 clips + render passes is about 40 to 80 hours. At $25 to $60/h that is $1,000 to $4,800. Treat anything under $500 as a base-mesh edit, not a bespoke cat |

**Recommended asset route:** buy or commission a rigged base cat with an extended commercial licence (or CC BY with credit), then commission the 14 to 16 clips and the render passes. Budget in the $1.5k to $3k band as a Guess, and get a fixed quote against the clip list in the concept page.

**Clips needed** (the concept's nine, expanded): sit idle, walk (side, toward, away), lie down, loaf, sleep (breathing), groom paw, lick hind leg, stretch, stand-up/sit-down/lie-down transitions, startled jump, crouch, spin (tail chase), head-butt, knead. Tail layer: still, flick, lash, puffed. Eyes: open, wide, half, slow, closed.

## 5. A black cat on a dark theme

The canvas is #0B0B0D and cards are #1A1A1D. A pure black cat is invisible there. I measured the concept (procedural cat, headless Chrome with software GL (SwiftShader), edge pixels of the silhouette against the app's own colours):

| Rim light strength (dark theme) | Median edge contrast vs canvas #0B0B0D | vs card #1A1A1D | Edge pixels at or above 3:1 vs canvas |
|---|---|---|---|
| 0.4 | 2.0:1 | 1.8:1 | 10 to 19% |
| 0.7 | 2.6:1 | 2.3:1 | 33 to 40% |
| 1.0 | 3.3:1 | 2.9:1 | 51 to 57% |
| light theme (rim 0.22) | about 12:1 | about 13:1 | 99 to 100% |

Confirmed on this prototype only. A real model will differ, so re-measure on the real asset.

What I'd do (a decision, not just a possibility):
1. Bake a **separate rim-light layer** (cool white, thin, from behind) and set its opacity per theme: about 0.8 in dark, about 0.2 in light. Dark ends near 2.9:1 median edge contrast, which is a visible but not neon outline.
2. Do **not** lighten the fur. Keep it near #16161B. A grey cat is not the brief.
3. The yellow-green eyes carry recognition even when the silhouette is soft. Keep them as their own emissive layer.
4. Light mode gets a soft contact shadow under the feet. Dark mode skips it (a shadow on near-black adds nothing).
5. A "dark-mode visibility" acceptance check: render every clip over #0B0B0D and #1A1A1D and require median silhouette contrast at or above 2.5:1.

## 6. Movement design (all running in the concept)

**Layering.** Order: content, cat, sheets and drawers, island. In the real app the cat layer is a `Stack` child of `HomeShell` above tab content and below the dock. FamilyDrawer routes cover the shell, so it pauses when its route is not current. Keyboard (`viewInsets.bottom > 0`), a sheet, a scroll fling, and `MediaQuery.disableAnimations` hide it. Tabs are kept mounted offstage, so the cat also stops when Home is not the visible `_TabLayer` (cat.md rule).

**Perches.** Widgets register a perch with a `GlobalKey`. After layout we read each rect through its `RenderBox`. The prototype has four: beside the balance digits, on the hero card's top edge, in the gap beside a loan amount, and a dock lane along the bottom. Each perch lists the clips allowed there (the balance gutter is sit and groom only, because lying down there would cover things). Anything that scrolls moves its perches, so the cat hides on scroll start and re-picks a perch on scroll end.

**Keep-out.** Every amount registers a keep-out rect (the number's own render box) with a 4 px safety margin for planning. The cat's body footprint may never intersect the real number rect. Tail may cross a card edge. Text labels are soft: allowed but costly in the path planner.

**Path.** A* on a 6 px grid over the keep-outs, 8-connected, with the cat's width depending on heading (a cat walking down the screen is narrow, one walking sideways is wide), then string-pulled to a short polyline. It turns on the spot before moving so its body is the width the planner assumed. Narrow gaps are allowed but cost extra, so it prefers the open route. For sprites, restrict to 4-connected paths.

**Hit-testing.** The cat's layer ignores pointers. A `Listener` on the cat's silhouette only claims the tap when it hits the mask (prototype: ray cast against the meshes). A tap inside the cat's bounding box but off its silhouette passes to the widget beneath. In Flutter: `IgnorePointer` on the layer plus a custom `RenderBox` with `hitTestSelf` checking the mask.

**Idle schedule.** Weighted pick: groom, lick leg, lie, sleep, stretch (after rest), sit, walk to another perch. Weights come from the mood vector and the clock: low energy raises lie and sleep, curiosity and energy raise walking, night raises sleep and sends the cat to the dock lane. Sleeping is 30 fps or less.

**App events.** Income logged: walks to the balance perch, happy emotion. Large expense: goes to the nearest perch and turns its back, a Wary emotion. Never "angry at the user". Two days away: found asleep on the dock lane, the first tap after returning is protected from the refusal gate, then "missing-you". Spam taps: annoyance rises, refusal probability rises, the cat grooms with its back turned. Night: sleeps. Tap during a walk: reacts on arrival, never stops mid-route.

**CatBrain extension** (adds to cat.md, same five-axis mood vector and softmax and refusal gate):
- 60 emotions, each = (weights over mood, body clip, eyes, ears, tail, optional preferred perch, optional "turn back", optional effect).
- Tap zone (head, back, tail, belly) biases the group; tail and belly raise annoyance.
- Hysteresis, no emotion three times running, softmax temperature from curiosity and energy.
- Refusal is shown by the cat doing something else: back turned, yawning, pointedly grooming.
- Idle scheduler and event reactions use the same brain, so the cat's whole behaviour is one seeded, testable object.

## 7. What the concept measured

Prototype, headless Google Chrome 158.0.8127.109 with software GL (SwiftShader), 3 independent runs of 600 to 900 simulated seconds with income, expense, spam taps, night, morning and absence events:
- Footprint overlap with any real number: **0 of about 63,000 frames**. A first version overlapped on roughly 1 to 5% of frames until I (1) made the planner heading-aware, (2) made the cat turn before moving, and (3) stopped it reacting mid-route. Those three are requirements for the Flutter port.
- Paths: 0 failed out of about 80 planned in the final runs.
- Perch audit: 32 of 32 perch-and-clip placements are clear of every number.
- Tap routing test: 1 tap on the cat's body reached the brain, 3 taps in its bounding box but off the silhouette passed through.
- The three.js build is r180 (MIT), inlined.

These are prototype numbers. The Flutter port must pass the same checks on a real device with 1.3x text.

## 8. Effort, risks, split

**Effort.** Art: L, and it blocks everything visible (40 to 80 hours, Guess). Flutter: M, about 1.5 weeks for the perch registry, layer, planner port, brain extension, tests and docs. Spike: 2 days. Because the art is the long pole, the Flutter side can land first with a placeholder atlas rendered from this concept's rig.

**Risks.**
1. The asset is the product. A cheap cat will read worse than the old pixel Xpy. Get a fixed quote against the clip list.
2. Sprites cap facing and blending. The three-facing limit shapes the path planner.
3. Atlas size is a Guess until a real asset exists. Set the budget now.
4. Mascot fatigue. Mitigation is the off switch and silence.
5. Scrolling lists move perches. The hide-on-scroll rule is mandatory.
6. Licence. Wrong tier of a marketplace cat is a legal problem in a shipped app.

**Push back.** Do not make the cat comment on spending. Do not use Mixamo for a cat. Do not buy a "single user" licence tier. "Looks like a real cat" is an art budget, not a tech choice.

**MANUAL (owner):** approve route b over live 3D (or ask for the spike first). Choose the base cat and licence tier. Commission clips and renders, approve the look in dark and light. Run the flutter_scene spike on a low-end phone. Decide the default (on or off) for upgrading users. Re-check Play data-safety (expected unchanged, nothing collected).
**AUTONOMOUS (Claude):** CatBrain extension and tests; perch registry and cat layer; path planner port and its tests; hit-test mask; pause rules (hidden tab, keyboard, drawer, fling, reduced motion, battery saver); Settings toggle (three-place wiring); atlas loader and placeholder atlas; docs per CLAUDE.md (CHANGELOG, decisions.md, README).

## 9. Solved when

1. Cat off: no cat widget, no ticker (widget test).
2. Hidden or backgrounded: zero frames drawn (test with a visibility flag).
3. Overlap: across a seeded 1-hour simulated run with all app events, **0 frames** where the cat's body footprint intersects any registered number, at 1x and 1.3x text, light and dark.
4. Tap-through: a tap inside the cat's box but off its silhouette reaches the widget beneath (widget test). A tap on the silhouette does not.
5. Frame budget: idle clip at or under 30 fps, added raster time at or under 2 ms on a low-end device (manual profile), no battery regression versus cat-off over 30 min on battery saver (manual).
6. APK growth from cat assets: agreed budget set before commissioning. Suggest 6 MB or less, same as cat.md.
7. Dark visibility: median silhouette edge contrast at or above 2.5:1 over #0B0B0D and #1A1A1D for every clip (script on the atlas).
8. Behaviour: CatBrain tests from cat.md (56 emotions reachable becomes 60), refusal rate 10 to 35% at default mood, first tap after 24 h never refused, never the same emotion three times running, a tap during a walk waits for arrival.
9. `design_guard_test`, `flutter analyze`, full `flutter test` pass.

## 10. What I could not verify

- Whether `flutter_scene` composites with a transparent background, and its frame cost on a low-end Android phone. Needs the spike.
- Real atlas size. 3.6 to 4.6 KB per frame is for a flat-shaded procedural cat.
- Prices on Fiverr, Upwork and ArtStation. All three returned 403, so figures are from search summaries.
- The Adobe Mixamo FAQ page (403). The "humanoid only" claim rests on consistent third-party summaries.
- Reddit or HN sentiment on any of the pets. None retrieved.
- Unity Asset Store, CGTrader and TurboSquid licences and prices.
- Which Flutter version this project builds with (Flutter is not on PATH here).
- Pou and Finch behaviour beyond review snippets.
