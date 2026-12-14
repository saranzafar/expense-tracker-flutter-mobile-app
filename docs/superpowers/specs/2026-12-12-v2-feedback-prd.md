# PRD — v2 feedback response (2.0.1 → 2.4)

Date: 2026-12-12 · Status: **approved 2026-12-12**. The owner accepted every decision in §3, chose palette #10 Graphite + mint, and asked for full execution on `release/2.1`. · Research: `2026-12-12-v2-feedback-research/` (one file per group, with sources)
Interactive before/after: `2026-12-12-v2-feedback-prd.html` (open in a browser)
Colour options (10 interactive palettes, pick one): `2026-12-12-colour-options.html` · research `2026-12-12-v2-feedback-research/colour-options.md`
Cat concept (roaming 3D black cat): `2026-12-12-cat-concept.html` · research `2026-12-12-v2-feedback-research/cat-3d.md`

## 1. The feedback, as received

| # | Feedback | Group |
|---|---|---|
| 1 | Two sign-ins; should be one that unlocks Drive backup and Groups | A Identity |
| 2 | Google sign-in does not persist across app restarts | A |
| 3 | Groups Google sign-in: no proper account chooser; picking an account crashed the app | A |
| 4 | After the crash, Groups sign-in was gone | A |
| 5 | Google login appears on every launch | A |
| 6 | Downgrading to the old version: backup restore says "update the app" | B Portability |
| 7 | Future-proof format; local file export + Drive; restore on any version | B |
| 8 | Settings toggles to enable/disable features, respecting dependencies | G Toggles |
| 9 | v2 is dull, "black and white, 1998"; v1 had good colours and looked clearer | C Design |
| 10 | Share component on everything | D Share |
| 11 | Loan receipt PNG/JPG to WhatsApp ("you owe me" / "I owe you") | D |
| 12 | Project instalment receipt (total, paid on date, remaining) | D |
| 13 | v1 filters gone; want more and better | E Filters |
| 14 | Filters on every tab, per-tab sets, bottom drawer, smooth | E |
| 15 | Export filtered results as PDF | E |
| 16 | Light reporting everywhere | E |
| 17 | Loan due-date alerts in the notification bar | F Alerts |
| 18 | "50 predefined" daily reminders with quick-add from the notification | F |
| 19 | Home-screen widget | F |
| 20 | Firebase or local? | F |
| 21 | Near-due entries float to the top automatically | E |
| 22 | Feels overcrowded | C |
| 23 | 3D realistic walking cat, reacts to taps, 50+ emotions, unpredictable | I Cat |
| 24 | Recycle bin, 3 days, restore, empty | H Bin |
| 25 | Keep and improve the Dynamic Island, possibly with colour | C |
| 26 | "Should feel like variant 2" | C (cross-cutting) |

## 2. What the research found (one line each; detail and sources in the research folder)

**A. Identity.**
- **Item 5, confirmed.** With backup on, `GoogleAuthNotifier.build()` calls `attemptLightweightAuthentication()` on every cold start (`google_auth.dart:146-163`). In google_sign_in_android 7.2.18 that call falls through to the account sheet when the quiet path fails, which always happens on multi-account phones (flutter/flutter#172066).
- **Item 2, confirmed for Google/Drive.** No Google state is persisted, and Groups sign-in throws away the GoogleSignInAccount (`account_repo.dart:94-115`). The Supabase session itself looks persisted (hypothesis). A Google consent screen left in *Testing* mode expires grants after 7 days, which would cause the same symptom. Check this first.
- **Item 3, not diagnosed.** The known null-email NPE is fixed in the installed version, and R8 keep rules look fine. A stack trace is needed before writing a fix.

**B. Portability.**
- **Confirmed.** `backup_repo.dart:109-114` refuses any backup with a newer schema. That is a policy choice, not a technical limit.
- **Confirmed.** Drive holds one file that is overwritten. The first v2 auto-backup therefore replaced the user's v1-compatible copy.
- **Hypothesis.** Because v8 was additive-only, a v7 app could probably open a v8 file if the gate let it.
- **Shipped APKs cannot be patched.** The only lever is what new builds write.

**C. Design.**
- **Confirmed.** r3 is monochrome by decision (`docs/decisions.md:27`). v1 used lime as the accent with tinted income tiles. Removing lime fixed a 1.4:1 contrast bug, but r3 over-corrected: every glyph tile is now grey on grey.
- **"Overcrowded" is a strong hypothesis.** With one grey level, six equal-weight blocks on Home give the eye no entry point. Colour helps, and so does cutting blocks.
- **Industry precedent.** Apple answered the iOS 26 Liquid Glass backlash with a Clear/Tinted switch rather than a revert. Monzo keeps one lead colour plus secondary bursts.

**D. Share.**
- **The data exists.** `LoanPayments` and `ProjectPayments` both exist, and `share_plus` is already a dependency. Nothing renders a receipt today.
- **Market risk.** Fake "Payment successful" slip generators are a known fraud tool in Pakistan, so the receipt must not imitate a bank slip.

**E. Filters.**
- **Half true.** Activity has more filters than v1 did. Loans and Projects lost theirs: `loans_board.dart:20-25` hard-codes `all`.
- **Only the UI is missing.** `LoansQuery` and `ProjectStatusFilter` still exist.
- **Missing features.** There is no PDF or reporting. `up_next.dart` already holds the urgency tiering that item 21 needs.

**F. Alerts.**
- **Confirmed.** There is no notification, alarm or widget code anywhere.
- **No Firebase needed.** Local scheduling covers items 17–19. FCM would only be needed for server-to-device pushes, such as "Ali added an expense in Trip".

**G/H. Toggles and bin.**
- **Toggles need no schema change.** They go in SharedPreferences.
- **Deletes are hard today.** Project delete has no undo, and loan delete orphans its instalments.
- **The bin needs schema v9.** It is one snapshot table, which keeps every invariant intact.
- **3 days is short.** Every mainstream bin keeps 7–30 days.

**I. Cat.**
- **What v1 had.** It was "Xpy", a 529-line code-drawn pixel cat, removed in `ae90c86` because it animated every frame.
- **Real 3D in Flutter is not production-ready.** flutter_scene is a preview, and three_js is marked legacy.
- **The art, not the code, is the real cost.**

## 3. Decisions this PRD takes (owner can overturn; each changes scope)

1. **One identity.** The Supabase session is the only sign-in. Google Drive is a *permission* granted once on top of it, with an opt-in "Also back up to Drive" box at sign-in. Nothing Google runs at launch.
2. **The bin keeps items for 30 days, not 3.** Three days means a weekend away loses data. Every reference app keeps 7–30.
3. **Reminders are 1 daily reminder plus loan alerts, with a pool of 30 rotating messages.** Fifty separate daily notification *types* is the documented path to users muting or uninstalling.
4. **The cat is a 2.5D Rive cat, not real 3D.** It can be modelled in Blender for a 3D look, then rigged in Rive. It lives in a perch strip on Home, never over money, and can be turned off.
5. **Receipts say "Statement", never "Payment successful".** They show no bank-style TID. They stay clear of the fraud-slip pattern.
6. **The portable backup format ships before any schema bump.** The recycle bin's v9 migration would otherwise repeat the downgrade failure.
7. **Colour is the owner's pick from 10 palettes** (`2026-12-12-colour-options.html`). Two of them are green: "Current" and "Expanded green". Whatever is chosen, income keeps a "+" and an arrow, so it does not depend on colour alone. Red stays reserved for owing and overdue.
8. **The cat roams the screen, as a pre-rendered 3D black cat.** It is modelled and animated in Blender and drawn from WebP atlases with `drawAtlas`. It walks between perches beside the numbers and never covers them. Real-time 3D (`flutter_scene`) gets a 2-day spike on a low-end phone before it is ruled in or out.

## 3b. Owner decisions, final (2026-12-12)
- **Palette: #10 Graphite + mint.** Values are light / dark.
  - primary `#41DFAD` / `#49E4B3`
  - accentText `#006C50` / `#41DFAD`
  - brand `#41DFAD` / `#49E4B3`
  - positive `#1A7340` / `#5FCB8A`
  - negative `#C23A2B` / `#FF7B6B`
  - canvas `#F2F2F4` / `#0B0B0D`
  - card `#FFFFFF` / `#1A1A1D`
- **Dynamic Island in colour.** Each message gets a coloured icon on a tinted disc, chosen by meaning: mint for saved and success, the positive green for income, a soft violet for info, a soft amber for offline and warnings, and the soft red for errors. The pill stays dark and calm. The goal is "calm, not stress". There are no flashing or saturated full-pill fills, and the contrast is tested.
- **Cat.** The owner approved the procedural black cat from the concept page, with two changes: sharp, pointed ears, and smoother motion that is cheap enough not to lag. It is shipped pre-rendered as frame atlases, generated from that model.
- **Execution.** Everything in this PRD ships in 2.1, built in parallel streams and merged into `release/2.1`.

## 4. Roadmap (order and why)

| Release | Theme | Items | Why this slot |
|---|---|---|---|
| **Now (parallel, no code)** | Owner decisions + long-lead art | Pick the palette; commission the cat model and animation (40–80 h of art, the longest lead time in the plan) | Both gate later releases; starting the art now keeps the cat from slipping |
| **2.0.1 hotfix** | Stop the bleeding | A (1–5), B-safety (6) | Crashes and lost sessions drive uninstalls; overwriting the only backup is data loss |
| **2.1** | Your data, any version | B (7) portable JSON + local export/import | Must precede any schema change |
| **2.2** | Colour and control | Chosen palette applied (9, 22, 25, 26), E filters + due sort (13, 14, 21), G toggles (8) | Biggest perceived regression; no schema change |
| **2.3** | Share and remind | D (10–12), F (17–20) | New value; independent of schema |
| **2.4** | Safety net and reports | H bin (24, schema v9), E PDF + reports (15, 16) | Bin needs v9, safe only after 2.1 |
| **2.3 → 2.5** | The cat | I (23): the CatBrain, perch system and roaming layer are built with placeholder art alongside 2.3; the real asset swaps in when delivered | Code is not the bottleneck, the art is |

## 5. Requirements per group

Each block gives the problem, the fix, and what "solved" means. The solved-when criteria are written to be testable.

### R-A Identity (2.0.1) — items 1–5
**Fix.**
- Delete the launch-time `attemptLightweightAuthentication`.
- Persist `googleEmail` in `BackupPrefs`.
- Get Drive tokens at backup time via `authorizationClient.authorizationForScopes`.
- Sign-in becomes one sheet: Continue with Google, then `authenticate`, then optional `authorizeScopes(drive)`, then `signInWithIdToken`.
- The Backup page shows "Connected as …" or "Reconnect", never a sign-in prompt of its own.

**Solved when.**
- Killing and reopening the app shows no Google UI, on a phone with two or more accounts, on Android 13, 14 and 15, with a release APK.
- One sign-in shows both "Groups on" and "Drive connected".
- Picking an account in the chooser causes no crash.
- Revoking access in the Google account leads to "Reconnect Drive".
- A grep test fails the build if launch-time auth reappears.

**Manual (you).**
- Set the OAuth consent screen to *In production*.
- Get the crash logcat or a Play vitals trace.
- Test on a multi-account device.

### R-B Portability (2.0.1 safety, then 2.1) — items 6–7
**2.0.1.**
- Rotate the Drive backup so the previous copy always survives.
- Take a safety copy before any restore.
- Keep writing a legacy `.sqlite` tagged schema 7 for v1.0.x, while changes stay additive.

**2.1.**
- One versioned JSON format: `formatVersion` and `minReaderVersion`, rows keyed by column name, unknown fields ignored, missing fields defaulted.
- Export and import through the system file picker (`file_picker`, no storage permission) and the share sheet.
- Import accepts JSON, v8 SQLite and v7 SQLite.

**Solved when.**
- A round trip of export, wipe and import gives an identical dataset, with the invariants intact.
- A file with an extra table or column imports.
- A corrupt file leaves the data untouched.
- A v1.0.5 APK built from its tag restores a file written by the new build.

**Honest limit.** "Any version" applies from this release onward. The v1.0.x versions are reached only through the legacy mirror.

### R-C Colour, density, island (decision now, ships 2.2) — items 9, 22, 25, 26
**The choice.** Ten interactive palettes are in `2026-12-12-colour-options.html`. Each has Home, Activity, Money and the add drawer, light and dark, and an island demo. All ten pass the app's contrast targets in both themes.
1. Current (as shipped): ink, with the lime `#A4F133` "+".
2. Expanded green: `#1C6724`.
3. v1 lime, revived safely: lime as a fill only, never as text.
4. Emerald + gold: `#006146`.
5. Teal: `#006370`.
6. Indigo: `#4351C8`.
7. Deep forest + mint: `#005233`.
8. Violet: `#8646AD`.
9. Sand + amber: `#FFBB1A`.
10. Graphite + mint: `#41DFAD`.

**What "green" means today (confirmed).** There is no green primary. The green the owner sees is the lime "+" button and the app icon. The only other green is income (`#1A7340` light, `#5FCB8A` dark).

**The green conflict.**
- **Confirmed:** in this app green means "money coming to you". The lime is already only 24° from the income green in hue (HCT, the hue model Material 3 uses). Expanded green (2), Forest (7) and Graphite+mint (10) sit 12–24° from it.
- **Strong hypothesis:** in an all-green UI, income loses its at-a-glance signal.
- **Mitigation, whichever palette is chosen:** income always carries a "+" and an up arrow, and no green control sits next to an amount.

**Recommendation.**
- **Teal (5):** 62° from the income green, so the meaning survives.
- **Emerald + gold (4):** if the brand must stay green.
- **Graphite + mint (10):** the smallest change from today.

**Also in scope.** Category hues have a switch on the options page, because the owner may not want them. Home density changes: merge the Income and Spent tiles, show 2 Up-next rows, and allow at most 4 blocks above the dock. The island gets tones. Record the reversal of r3 in `docs/decisions.md`.

**Solved when.**
- The owner has picked a palette.
- The contrast and hue-distance tests pass for it in both themes.
- Income stays identifiable in a greyscale screenshot, by its "+" and arrow.
- The original reporters no longer call it "black and white".

### R-E Filters, due ordering (2.2) — items 13, 14, 21
**Fix.**
- **One filter drawer.** A shared FamilyDrawer opens from one "Filters" chip with an active-count badge on every tab.
- **Loans:** direction, status, person, date, amount.
- **Projects:** status, unpaid, category, date.
- **Activity:** adds the loan types and an amount range.
- **Groups:** search plus status.
- **Ordering.** Loans and Projects default to the `up_next` urgency tiers: overdue, due within 14 days, later, undated. Activity stays chronological, with an opt-in "Due date" sort.

**Solved when.**
- Every tab's filters change the rows (widget tests).
- The key classes have field-complete `==`/`hashCode`.
- A boundary test passes for day 0, day 14, day 15, null and settled.

### R-G Feature toggles (2.2) — item 8
**Fix.**
- **Settings → Features.** Toggles for Groups, Split, Loans, Projects, Insights and the cat.
- **Dependencies.** A dependent toggle is disabled with a text reason, for example "Turn on Groups first".
- **Data.** Hiding a feature never deletes data and never changes the balance.

**Solved when.** All 2^5 combinations are tested. The tab index stays valid when tabs disappear. The setting persists and restores from backup.

### R-D Share and receipts (2.3) — items 10–12
**Fix.**
- **Where.** Share on loan detail, project detail and instalment rows. It opens a preview drawer with *Share image* and *Share text*.
- **Image.** A fixed-light statement card captured at 1080 px with `RepaintBoundary`.
- **Content.** Direction ("You owe me" / "I owe you"), person, principal or total, each instalment with its date, paid, remaining, due date, and a short reference from the uuid.
- **Text.** Urdu names render right-to-left, and amounts stay left-to-right.
- **Hidden amounts.** The preview warns that the receipt shows real amounts even when hiding is on.

**Solved when.** The 1000 / 500 / 500 project case matches. Images open as images in WhatsApp. There is no "successful" wording. The 1.3x text and long-name cases don't overflow.

### R-F Alerts and widget (2.3) — items 17–20
**Fix.**
- **Packages.** flutter_local_notifications with inexact `zonedSchedule`, and no exact-alarm permission.
- **Channels.** "Daily reminder" and "Loans due" are separate, so each can be muted.
- **Daily reminder.**
  - It schedules a rolling 14 days ahead.
  - It is skipped on any day you already logged something.
  - Its text comes from a 30-line rotating pool.
  - It has Expense and Income action buttons that open the add drawer with the type preselected.
- **Loan alerts.** At 3 days before the due date, on the day, then daily while overdue with a cap. They cancel when the loan is settled.
- **Widget.** A quick-add home widget (`home_widget`). A balance widget is optional, respects "Hide amounts", and is off by default.
- **Firebase.** Not needed.

**Solved when.**
- The permission prompt appears once, in context.
- The schedule survives a reboot.
- The same message never repeats on consecutive days.
- Hide-amounts leaves no amounts in notifications.
- A notification action opens the right form from a cold start.

**Toolchain.** These plugin versions need newer Flutter/Dart than `sdk ^3.11.5`. Upgrade Flutter first, as one decision covering this release and PDF.

### R-H Recycle bin (2.4, schema v9) — item 24
**Fix.**
- **Storage.** One `Trash` table of JSON snapshots, with no `deletedAt` columns on the live tables, so every query and invariant stays as it is.
- **What goes in.** Records, loans with their instalments, projects with their payments and mirrored income, single payments, and categories.
- **What stays out.** Group expenses and settlements, because the server has no undelete.
- **Purge.** Expired items are purged on launch and resume.
- **Screen.** Settings → Recycle bin, with restore and "Empty bin". The island's undo becomes "Moved to bin · Undo".

**Solved when.**
- Delete then restore gives identical rows (ids and timestamps) for every type.
- The project-payment↔income invariant holds after every restore.
- An orphan restore is blocked with a message.
- `migration_v9_test` passes, and a v8 backup restores on v9.

### R-E2 PDF and reports (2.4) — items 15, 16
**Fix.**
- **Report sheet.** One per tab, on the same filter: totals, top categories, top people, and a comparison with the previous period.
- **PDF.** "Export PDF" uses `pdf` built in `Isolate.run` and shared via share_plus.
- **Urdu.** A bundled Noto Naskh font for Urdu runs.

**Solved when.**
- The PDF row count equals the filter's total, not the page size.
- Its totals equal the totals shown on screen.
- A 5,000-row export runs without jank.
- Urdu letters join, checked on a device.

### R-I Cat (code alongside 2.3; real asset when delivered) — item 23
**Revised brief.**
- A black, smooth-edged 3D cat that roams the screen. It walks to the balance digits and sits beside them.
- It grooms: licks a paw and licks a leg.
- It lies down, stretches, sleeps, sits, flicks its tail and startles.
- It reacts to taps, with 60 emotions and an unpredictable CatBrain.
- Concept: `2026-12-12-cat-concept.html`, a three.js procedural placeholder with 9 clips and live CatBrain.

**Tech route (call).**
- **Pre-rendered 3D.** Model, rig and animate in Blender. Render transparent frames into WebP atlases, and draw them in Flutter with `Canvas.drawAtlas`. It looks 3D and costs about as much as 2D.
- **Real-time 3D.** `flutter_scene` 0.24.6 is pre-1.0 and needs Flutter 3.47+. It gets a 2-day spike on a low-end phone (transparent background, frame cost) before it is chosen.
- **Rejected:** Unity, Filament and WebView viewers, for size, battery and compositing cost. Rive and Lottie are not recommended for a realistic 3D look.

**Movement.**
- **The layer.** The cat lives in an overlay above content and below sheets, drawers and the island.
- **Perches.** Widgets register perches through their `GlobalKey` rects: the balance gutter, the hero card's top edge, a gap in a loan row, and the lane by the dock.
- **Keep-out.** Every amount is a keep-out rectangle. Between perches the cat follows an A* path through the gaps. It turns in place before walking and never stops mid-route.
- **Concept result.** About 63,000 simulated frames with 0 overlapping a number.
- **Taps.** Only the cat's silhouette catches a tap; everything else taps through.
- **Hiding.** It hides while a sheet is open, while the keyboard is up, and during a scroll fling.
- **Pausing.** It pauses when the tab is hidden or the app is backgrounded, and under reduced motion or battery saver. A Settings toggle turns it off.

**Behaviour.**
- The CatBrain mood vector, plus time of day and app events, drives the idle schedule.
- It walks to the balance when income is logged.
- It turns its back after a big expense.
- It sleeps at night.
- It ignores spammed taps.

**Dark mode (confirmed).** A pure black cat is invisible on canvas `#0B0B0D`. It needs a separate rim-light layer with per-theme opacity, about 3:1 edge contrast in dark (about 12:1 in light), plus eyes that catch the light.

**Assets and cost.**
- **Free options:** Quaternius (CC0) has no grooming cat. A rigged base is available: Sketchfab black cat, CC BY 4.0, 6.4k triangles, or an ArtStation cat at about $20 with an extended licence.
- **Mixamo can't help.** It rigs humanoids only.
- **Commissioning the clips:** about 40–80 h of animation. At search-summary Upwork/Fiverr rates that is roughly $1.5–3k. That is an estimate, not a quote.

**Solved when.**
- 0 frames cover a number, tested with the keep-out rects on every perch screen.
- Taps off the silhouette reach the UI underneath (widget test).
- No frames tick while the cat is hidden, toggled off or paused.
- The cat reads at 3:1 or better at the edge in dark mode.
- APK growth stays at 6 MB or less.
- The CatBrain tests from the first brief pass, with all 60 emotions reachable.
- The owner signs off on the animation on a real low-end phone.

## 6. Work split

| Owner (manual) | Claude (autonomous) |
|---|---|
| Google Cloud: consent screen to *In production*; confirm Drive appdata scope | All Dart, native Android XML/Kotlin, manifests, migrations, codegen |
| Supabase dashboard: Google web client in Authorized Client IDs; session lifetime | Tests listed in each "solved when", fixtures (v7/v8 SQLite) |
| Crash logcat / Play vitals trace for item 3; device models | Contrast and hue scripts, goldens, `tool/ui_tour.sh` runs on emulator |
| Real-device tests: multi-account phone; Android 13/14/15; Xiaomi/Samsung battery; WhatsApp share; Urdu PDF; low-end phone for cat | Build v1.0.5 from tag on emulator for the downgrade test |
| Decisions in §3 (retention, reminders default, accent default, cat 3D vs Rive) | CHANGELOG, CLAUDE.md, decisions.md, privacy/data-safety text edits |
| Flutter SDK upgrade go-ahead | Release build via `tool/build_release.sh` |
| Commission the cat: rigged black cat + clips (walk, sit, lie, groom paw, lick leg, stretch, sleep, tail, startle), now | CatBrain, perch/keep-out layer, atlas player, placeholder art, \`flutter_scene\` spike |
| Pick a palette from the 10 | Apply palette tokens, contrast and hue tests |
| Approve receipt wording, reminder copy, palette | — |
| Play Console: releases, Data safety form, store screenshots | — |
| Tell affected users: old APKs can't be patched; wait for 2.0.1 | — |

## 7. Out of scope / pushed back
- **Real-time 3D cat (unless the spike passes).** The pre-rendered route gives the same look at a fraction of the risk.
- **Fifty notification types.** Replaced by one reminder with rotating copy.
- **"Share on everything".** It starts with loans, projects and instalments, and extends only where someone asks.
- **Red expenses or lime text.** These were the v1 contrast and alarm bugs.
- **FCM pushes for group activity.** Possible later; this would add Firebase and change the data-safety form.
