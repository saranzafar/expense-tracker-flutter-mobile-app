# v2 regressions vs v1.x: history findings

Repo: expense-tracker-flutter-mobile-app. v1 baseline = tag v1.0.5 (2026-08-15, schemaVersion 7, pubspec 1.0.5+6). v2 = v2.0.0 (2026-12-06, schemaVersion 8). Tags: v1.0.0 to v1.0.5, v2.0.0 (no v1.1.0 tag exists).

## 1. Feedback items covered
(a) v2 is "dull black and white, 1998 software, overcrowded"; v1 had good colours and was clear.
(b) v1 had "really good and amazing filters", gone in v2.
(c) v1 had a cat.
(d) Whether v1 had share/export/PDF/notifications/recycle bin.
(e) Why a downgrade restore of a backup fails.

## 2. Root cause in THIS codebase

### (a) Colour and density
- Confirmed (git show v1.0.5:lib/core/theme.dart): v1 was lime-accented. `AppBrand.green = #A4F133` drove every accent (accent, accentSoft wash, onAccent). Dark base `#090C12` (cool-tinted, ramp 0/.04/.082/.13 toward white), labelBase `#DDE1E8`, separator `#4A4F5A`, danger `#DF211D`. Light base `#FFFFFF` (cards same white as page, split by hairline+shadow). accentSoft mix 0.07 dark / 0.12 light.
- Confirmed: v1 used colour as accent, not per category. Record tile: income amount in `palette.accent`, expense in ink (record_tile.dart:143 at v1.0.5). `IconBadge(tinted: isIncome || isLoan)` gave income/loan rows a lime-soft badge. Home hero card had a top-sheen gradient and the chart had accent/danger area gradients (home_page.dart:252, 1030, 1052). There were NO per-category colours in v1 (grep for category colours is empty). So "good colours" = lime accent, tinted dark canvas, soft accent washes, gradient chart fills, red expense line.
- Confirmed (lib/core/theme.dart:60-135 now): r3 = canvas `#0B0B0D`, card `#1A1A1D`, raised `#222226`, fill `#26262A`, label `#ECECEF`, labelSecondary `#9C9CA3`, positive `#5FCB8A` dark / `#1A7340` light, negative `#FF7B6B` / `#C23A2B`. Light canvas `#F2F2F4`, card white. Lime is dock "+" and onboarding only. Gradients, per-category colour, tinted income badges, coloured expense all removed on purpose.
- Confirmed (docs/decisions.md 2026-12 row; docs/prd/build-spec.md:16-25, 253-259): the reason given is a11y and signal value. Lime text on white was ~1.4:1 ("Rs 300,000 paid", "Lent out" nearly unreadable, audit #5), red on every expense read as alarm, "a colour that decorates can no longer warn". So v2 is a reaction to a real contrast bug, but it over-corrected: it removed all non-semantic colour, including the identity colour and category differentiation.
- Strong hypothesis: "like 1998 software" is the visible result of (1) every icon tile being ink on grey `fill` (CategoryGlyph, MonogramAvatar), so rows differ only by text; (2) expenses (the majority of rows) being ink; (3) no lime anywhere except the dock "+"; (4) neutral grey canvas where v1 had a cool-blue tint (`#090C12` vs `#0B0B0D`).
- Strong hypothesis on "overcrowded": v1 Home was five stacked cards; v2 Home added Up next, insights tiles, island status, search, avatar. v2 also added filter toolbar + inline panel + summary + sticky day headers on Activity, dock with 4 tabs + "+" and groups badge. I did not measure rows per screen; CLAUDE.md says only that v1 Records rows used vertical padding 10 (record_tile.dart:102 at v1.0.5). Guess: density is up mostly on Home and Activity, not in list rows. Needs on-device screenshots (tool/ui_tour.sh) to confirm.

### (b) Filters
v1.0.5 (confirmed, per-screen filter sheets from an app-bar icon):
- Records: Type (All/Income/Expense), Category multi-select + add category, Date range (All, 1W, 1M, 1Y, Custom From/To), reset button. Search in app bar. Swipe-delete (Dismissible).
- Loans: Type (All/Lent out/Borrowed), Category multi-select, Date range (All/1W/1M/1Y/Custom). Two tabs Outstanding/Returned.
- Projects: Status (All/Ongoing/Completed, default Ongoing), Category multi-select, Date range.
- Home chart: week/month/year/custom period and legend toggle. Global search.
v2 (confirmed):
- Activity (records_list_page.dart:38-96, 425-560): toolbar chips Date range (This month, Last month, Last 7 days, Last 30 days, This year, All time, Custom), Type, Category (multi), Sort (Newest/Oldest/Largest). So Activity filters are a superset of v1. Not gone, but moved from a sheet to inline chips.
- Money > Loans (loans_board.dart:20-25): query is hard-coded `type: all, range: all`; there is NO filter UI. No category filter, no date range, no lent/borrowed filter (replaced by "Owed to you" / "You owe" sections). Money > Projects (projects_board.dart): no filter UI, no status filter (Ongoing/Completed replaced by state chips and a settled section), no category, no date. Only text search under the segment.
- Global search: 4 quick filters (overdue loans, unpaid projects, large amounts, last week).
- Confirmed: CHANGELOG v1.0.4 line 223 "Filter by several categories at once on Records, Loans and Projects" and line 264 "Projects: All/Ongoing/Completed filter" are features lost on Money. The loans/projects filter sheets were deleted when boards were rewritten (git log 407fd3f "P3-P4 All screens").
- Strong hypothesis: the complaint is mainly Loans and Projects (no filters at all now) and possibly that Activity's date default is "This month" instead of v1's "1M" rolling; also the filter panel is hidden behind chips so discoverability dropped. CategoryFilterSection and PillChip remain in lib/features/shared and are reusable.

### (c) Cat
- Confirmed: "Xpy", a code-drawn pixel cat (no image assets). lib/features/mascot/pixel_cat.dart (529 lines, CustomPainter on a pixel grid) and mascot_companion.dart (262 lines). Added in 8fb1bd2, v2 (0f7f0b3) autonomous moves and hearts, v3 (f6fb4cb) walking and tap-to-change faces (wink, squint, surprised, heartEyes, starEyes, tongue, dizzy).
- Behaviour: mood from month net (happy saving, content, worried overspending, sleepy quiet); speech bubbles from pools; reacts when balance moves (income/expense reactions), pet on tap; idle breathing, blinking, tail wag, look, ear twitch, yawn, hop, walk. Body = ink with mascotAlpha 0.72 in dark; eyes green; hearts red.
- Confirmed removal: commit ae90c86 "feat(ui)!: remove the Xpy mascot", 2026-11-08, deleted ~836 lines incl. mascotAlpha/mascotBody tokens. Reason (CHANGELOG, Removed): "It animated on every frame for as long as Home was open, and the space now holds the groups summary". decisions.md: shipped in v1.1.0/2.0, not a v1.0.6.
- Recovery is trivial: git show ae90c86^:lib/features/mascot/pixel_cat.dart. Need a rewrite against r3 tokens and a battery fix.

### (d) Share / export / PDF / notifications / recycle bin in v1
- Confirmed: NONE. At v1.0.5 pubspec has no share_plus, pdf, csv, notifications or file picker; grep for share/export/csv/pdf/notification/trash in lib returns only unrelated hits. v1 deletion was hard delete from Dismissible (records_list_page.dart:421) with no undo store (undo helper did not exist; "undo" matched only an icon). Only the Drive "trashed = false" query matched "trash".
- So these are not regressions. v2 added: island undo (restoreDeletedRecord), share_plus ^12.0.2 for group invites (pubspec:61). No export, PDF, reminders or recycle bin in v2 either (decisions.md: push notifications not built). If users ask for them, they are new features.

### (e) Backup version gate
- Confirmed (lib/features/backup/data/backup_repo.dart:97-115): `restoreFromDrive` reads Drive file metadata, `remoteSchema = info.metadata?.schemaVersion ?? localSchema`; if `remoteSchema > localSchema` returns `RestoreOutcome.schemaTooNew`. UI string (backup_page.dart:242): "Backup is from a newer version. Update the app first". The same gate exists byte-for-byte in v1.0.5 (backup_repo.dart:104-107, backup_page.dart:221-222). So a v1.x app (schema 7) restoring a v2 backup (schema 8) is refused with "Update the app first".
- Why it fails (confirmed mechanism): the backup is one file, `xpense-backup.sqlite` in appDataFolder, overwritten on each upload (drive_client.dart). v2 uploads a schema-8 SQLite with Groups, GroupMembers, GroupExpenses, ExpenseShares, Settlements, PendingOps, SyncState tables and `Records.groupExpenseId`. A schema-7 app cannot know them. Drift migrations only go up (`if (from < N)`; no onDowngrade in v1 database.dart:166-200), so the app gates before touching the file. Note the failure is also a data trap: once a v2 device auto-backs up, the user's v1-era backup is overwritten and cannot be restored on v1, ever.
- Gap, strong hypothesis: if metadata is missing or unparsable, `remoteSchema` falls back to `localSchema` and the gate is skipped (tryParse returns null on bad JSON). Then a schema-8 file would be swapped into a v7 app. I did not test what drift does on user_version > schemaVersion (guess: it opens without migrating and queries on missing columns fail). Should be verified.
- v2 restoring older backups works: v7 file migrates up (migration_v8_test).
- Not a bug in v2 for same-schema restores. The "downgrade" scenario is a user who installs v2, backs up, reinstalls an old APK (v1 signing key differs for v1.0.2; v1.0.3+ share key), then restores.

### Docs on reasoning
decisions.md (2026-12 colour row) and docs/prd/build-spec.md §1 "Colour (r3: monochrome + two meanings)" and the flutter-ui skill's "Visual restraint" section ("colour only for meaning, flat surfaces, no gradients"). No spec in docs/superpowers/specs covers the colour change; those cover charts and groups. The r3 decision was driven by audit findings (contrast, Home density #11), not by user research.

## 3. How popular apps handled the same complaint
Honest status: my web searches did not turn up good primary sources, and I am not inventing any.
- Found, weak: Spendee review aggregators describe the same pattern after a redesign: "the latest update ruined the UI: it's cluttered with visual noise and useless info that you can't hide, turn off, or customize" and complaints that a map filter and location tags were removed ("The map feature by filter was an amazing trait to this app!"). Source: https://appgrooves.com/app/spendee-budget-and-expense-tracking-and-bank-sync-by-cleevio-sro/negative (aggregated Play/App Store reviews, many 2020-2021, dates unverified). Lesson: users punish removing filters/customisation in a redesign.
- Not found: Reddit/HN threads on monochrome finance redesigns, official changelogs on restoring colour. Needs a manual pass (r/androidapps, Play Store reviews of the app itself, which the owner can read).
- General practice (from my knowledge, unverified here): Material 3 and Apple HIG use a single accent plus semantic colours, and money apps typically keep category colours for scanning. Treat as design judgment, not citation.

## 4. Recommended solution
Principle: keep the semantic discipline of r3 (green/red mean something) but reintroduce identity and scanability. Do not revert to v1's lime-as-text.
1. Colour (M). Add a muted per-category tint, stored not hard-coded: new nullable `Categories.colorValue` (drift schema v9; `if (from < 9)` addColumn; update migration test, v9 backup compatibility, and CLAUDE.md "schemaVersion = 8" lines; this lifts the "frozen at 8" constraint, which is an owner decision). Alternative with no schema change: derive a stable tint from the category name hash into a fixed 8-colour pastel palette in core/theme.dart (matches how `iconForCategory` already derives icons). I recommend the derived palette first (no migration, works on restored backups). Apply to CategoryGlyph fill/ink only, via AppPalette tokens with contrast tests (extend palette_contrast_test, design_guard_test must allow the new tokens). Also give the canvas a faint cool tint (`#0B0D12`-ish) and use brand lime for primary buttons/selected chip fill (onBrand 11.5:1 is already AA) so the app has an identity colour that is never text. Keep the "expense = ink with −" rule.
2. Filters (M). Put back Type (Lent/Borrowed), Category (CategoryFilterSection exists), and Date range on Loans; Status (Ongoing/Completed/All), Category, Date on Projects. Reuse the Activity inline toolbar pattern (_ToolbarChip + _panelArea): extract it from records_list_page.dart into features/shared/filter_toolbar.dart and reuse. LoansQuery/ProjectsQuery already carry type/range/categoryIds with equality (CLAUDE.md rules; keep categoryKey()). Lock with tests like category_filter_test.
3. Cat (S-M). Restore from `git show ae90c86^:lib/features/mascot/pixel_cat.dart`, re-token to palette (body = ink, eyes = positive, no mascotAlpha), and fix the cause of removal: animate only while visible and not on every frame (Ticker disabled by TickerMode, pause at 12fps idle with a low-rate controller, stop when Home is offstage; respect MediaQuery.disableAnimations). Offer a Settings toggle. Sits in Home's slot; mood from monthSoFarProvider.
4. Density (S-M, needs screenshots): run tool/ui_tour.sh before/after, then collapse Home to hero + 3 Up next + tiles with section spacing AppSpacing.xl. Treat as design pass, not code.
5. Backup (S). (i) Make the gate robust: treat missing metadata as unknown and read PRAGMA user_version from the downloaded file before swapping; refuse if > local. (ii) Before the first v2 overwrite, keep the previous backup as `xpense-backup-v7.sqlite` in appDataFolder (drive_client.dart) so a v1 install can still be restored. (iii) Clearer message: "This backup was made by a newer version (schema 8, app 2.0.0). Install 2.0.0 or newer to restore it." Include metadata appVersion (already in the description JSON). A v1.x app cannot be patched retroactively; the only fix for v1 users is not to destroy their old backup.
6. Export/share/notifications/recycle bin: not regressions, so not needed for this feedback. If wanted later: share_plus 13.3.1 (project has ^12.0.2), csv 8.1.0, pdf 3.13.1 + printing 5.15.1, flutter_local_notifications 23.0.4 (+ timezone 0.11.2). Recycle bin = soft-delete column, schema bump. I would push back on adding them now.

## 5. Solved when
- Light and dark screenshots of Home/Activity/Money show category tints; palette_contrast_test passes with the new tokens (>=4.5:1 for text on tints); design_guard_test passes.
- Loans: filter by Lent/Borrowed, category (multi), date range; Projects: Ongoing/Completed/All + category + date; reset works; widget tests assert each filter changes the visible rows; family keys equal for reordered categories.
- Home shows the cat in its slot; mood follows monthSoFar; Flutter DevTools shows no continuous frame scheduling when Home is offstage or reduced motion is on; toggle in Settings hides it.
- A v8 backup on a v7 test DB returns schemaTooNew without touching the live file, also when metadata is absent (unit test with fake DriveClient). After the first v2 upload, the previous backup file still exists.
- Rows-per-screen on Home above the fold does not exceed the v1.0.5 baseline (measure with ui_tour.sh at 1.0 and 1.3x text).

## 6. Work split
MANUAL (owner): decide whether to lift the schemaVersion 8 freeze (needed only for stored category colours); approve the palette (pick tints, whether lime returns on buttons); collect actual Play Store reviews/Reddit quotes for section 3; test on devices (low-end Android for cat battery, 1.3x text); test downgrade with real Drive account (Google Cloud/Drive); communicate to affected v1 users in release notes; Play Console release.
AUTONOMOUS (Claude): all code in lib/ and tests listed above, theme tokens and contrast tests, filter toolbar extraction, mascot restoration and ticker gating, backup gate and previous-copy retention, CHANGELOG/CLAUDE.md/decisions.md updates, ui_tour screenshots on an emulator.

## 7. Effort and risks
Total M-L (colour M, filters M, cat S-M, backup S, density design pass unknown). Risks: colour work can re-introduce the contrast failures that caused r3, so tests must come first; the cat adds a ticker (the original reason it was removed); retaining an old Drive file costs quota and complicates the "single file" doc; schema bump forces a v9 backup gate (v2.0.0 installs will refuse v9 backups, same trap as (e)).
Pushback: do not revert to v1's lime-as-accent (it was the contrast bug). Do not treat "overcrowded" as one thing until screenshots exist. "Filters gone" is only true for Money (Loans/Projects), and Activity actually has more than v1, so fix those two and make the Activity chips more discoverable rather than rebuilding it. Export/PDF/notifications/recycle bin were never in v1.
