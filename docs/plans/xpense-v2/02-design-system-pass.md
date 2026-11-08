# 02 · Design-system and performance pass

**Goal:** make the code follow its own design system again, and remove the
rebuild and paint costs the audit found. There should be no visual change unless
it is called out below.

**Branch:** `phase/02-design-system`. Commit one feature at a time:
home → records → loans → projects → settings/backup → search/shared. Run
`/ui-check` on each feature, in light and dark.

Load the `flutter-ui`, `flutter-performance` and `flutter-accessibility` skills
before you start.

## Baseline (2026-11-08 audit, excluding the `core/` token files)

| Smell | Count |
| --- | --- |
| Raw `EdgeInsets` numbers | 113 lines |
| Raw `SizedBox` gaps | 224 |
| Raw `BorderRadius.circular(N)` | 71 |
| `Icons.*` bypassing `AppIcons` | 116 |
| Raw icon `size: N` | 25 |
| Raw `fontSize:` | 39 |
| `MaterialPageRoute` bypassing `AppRoute` | 9 |
| Raw animation `Duration` | 3 outside the mascot |
| `Semantics(` widgets | 2 in the whole app |
| `.select(` in the UI | 1 |

Re-run the greps at the end and record the new numbers in the PR description.

## 2A · Performance (do first, since it changes widget structure)

1. **Home rebuild scope.** `home_page.dart:31-35` watches 5 providers in a
   single build, including `dashboardStatsProvider` (which scans every record).
   Any record change rebuilds the whole `ListView`. Split the page into section
   widgets (`_HeroBalance`, `_ChartSection`, `_RecentActivity`, …), each a
   `ConsumerWidget` that watches only what it renders. Use
   `.select((s) => s.valueOrNull?.availableBalance)` and similar where a section
   needs only one field. That brings the file under ~600 lines.
2. **`RecordTile` category lookup.** `record_tile.dart:35,49,81`: every row
   watches the whole `categoriesProvider` and scans it twice. Add
   `categoryMapProvider = Provider<Map<String, Category>>`, derived from
   `categoriesProvider`. The tile reads `ref.watch(categoryMapProvider.select((m) => m[id]))`.
   Each row then does an O(1) lookup and rebuilds only when its own category changes.
3. **Loan cards.** `loans_page.dart:378`: do the same with `loanRepaidTotalsProvider.select((m) => m[loan.id] ?? 0)`.
4. **Timelines.**
   - `loan_detail_page.dart:356,454` and `project_detail_page.dart:519` use
     `IntrinsicHeight`, which costs a second layout pass per row. The rows are
     built eagerly inside a `ListView(children: [for …])`.
   - Replace them with a shared `TimelineStep` whose rail is a `CustomPaint`
     filling a `Stack` behind the row. The rail needs no intrinsic height.
   - Move the page to a `CustomScrollView` with a `SliverList.builder` for the
     entries.
5. **Day groups.** `records_list_page.dart:418` builds each day as an eager
   `Column` inside a `ListView.builder`. Acceptable at 50 rows per page. Leave
   it unless profiling shows jank, and note the decision in the PR.
6. **Profile before and after.** Run in profile mode on a real device, scroll
   Records and Home with about 500 demo rows, and capture the DevTools frame
   chart. Never claim a speedup without that chart.

## 2B · Consolidation

| Duplicate | Replace with | Sites |
| --- | --- | --- |
| "New category" dialog ×5 | `promptForText` (fixed in Phase 1) | `loans_page:647`, `records_list_page:561`, `record_form_page:309`, `project_form_page:80`, `projects_page:561` |
| Delete confirm ×4 | `confirmDestructive` | `records_list_page:434`, `record_form_page:349`, `project_detail_page:303`, `settings_page:191` (`_confirm`) |
| Category filter sheet ×3 | new `shared/category_filter_sheet.dart` | `loans_page:725`, `records_list_page:654`, `projects_page:639` |
| Pill chip ×~7 | new `shared/pill_chip.dart` | `loans_page:960`, `home_page:899`, `records_list_page:885`, `record_form_page:424`, `project_form_page:299`, `projects_page:866`, `date_range_bar:97` |
| Timeline step ×2 pairs | new `shared/timeline_step.dart` | `loan_detail_page:338,440`, `project_detail_page:501,616` |
| Raw `showModalBottomSheet` | `AppSheet.show` | `settings_page:229,289`, `add_record_sheet:8`, `backup_page:186` |

Each extraction is one commit. Diff screenshots of the screen before and after.

## 2C · Tokens

- **Spacing and radii.** Map each value to `AppSpacing` or `AppRadii`. Some
  radii match no token: 16 (`settings_page:444,453`, `backup_page:410,621`),
  24 (`home_page:499`, `about_page:153`), 10 (`about_page:246`) and 2 (drag
  handles). For each one, decide on screen whether to snap it to the nearest
  token or add a named one (for example `AppRadii.sheet`). Don't add a token
  for a single use.
- **Icons.** Route every icon through `AppIcons` and every size through
  `AppIconSize`. `test/icon_convention_test.dart` already enforces the family.
  Extend it to fail on `Icons.` outside `core/icons.dart`.
- **Routes.** Send all 9 `MaterialPageRoute` pushes through `AppRoute`:
  `settings_page:64,75,86`, `add_record_sheet:54`, `projects_page:220,328`,
  `project_detail_page:44`, `profile_chip:28`, `onboarding_page:53`.
- **Text.** Fold the inline `TextStyle`s (`home_shell:459`, `loan_detail_page:372`,
  `project_detail_page:540`, `profile_chip:88`, `settings_page:56,462`) into
  `AppTextStyles`, keeping `tabularFigures`. Raise the fontSize-9 labels to the
  smallest existing token.
- **Durations.** Map `shared/loading.dart:57` (900 ms) and `global_search_page.dart:98`
  (80 ms) to `AppMotion` tokens. Add a token only if none fits.

## 2D · Accessibility

- **Tap targets ≥ 48dp:**
  - The `VisualDensity.compact` icon buttons: `loan_detail_page:427`,
    `categories_page:102,108`, `project_detail_page:603`, `searchable_app_bar:266`.
  - The 40×40 chips: `search_icon_button:50`, `profile_chip:33`.
  - `add_record_sheet:88` (44×44) and `empty_state:88` (min height 46).

  Grow the hit area, not the visual. Use `SizedBox.square(dimension: 48)` with
  the visual centred inside it.
- **Tooltips and Semantics on icon-only buttons:** `loans_page:214`,
  `records_list_page:269`, `projects_page:218`, `categories_page:52,104`,
  `record_form_page:98`, `loan_detail_page:423`, `project_detail_page:599`, and
  the `InkWell` in `profile_chip`.
- **Colour-only status.** Check that every colour-coded status (income/expense,
  settled/outstanding) also carries an icon or a word.

## 2E · New guard test

`test/design_guard_test.dart` greps `lib/**/*.dart`, excluding `lib/core/` and
`*.g.dart`. It fails on:
- `MaterialPageRoute(`
- `BorderRadius.circular(<digit>`
- `EdgeInsets.(all|symmetric|only|fromLTRB)(<digit>`
- `Duration(milliseconds:` outside an allowlist (snackbars, debounce timers)

Write it **at the end** of the phase, once the count is zero, so it locks the
result instead of failing for the whole phase.

## Exit criteria

- [ ] All the baseline counts above are at or near zero, with any exceptions listed in the PR.
- [ ] The guard test is green.
- [ ] `/ui-check` passes for every feature, and the screenshots match in light and dark.
- [ ] There is a DevTools frame chart for Home and Records, before and after.
