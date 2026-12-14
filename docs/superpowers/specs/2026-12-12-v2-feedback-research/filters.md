# Group E: Filters, PDF, Reports

## 1. Feedback items covered
1. v1 had "really good and amazing filters"; v2 lost them. Users want more filters, a professional UI, on every tab, in a bottom-up drawer, each tab with its own set, smooth.
2. After filtering, download the result as PDF.
3. Light, basic reporting everywhere.
4. Entries with a near due date should float to the top automatically.

## 2. Root cause in THIS codebase

**Inventory of filters today**

| Tab | Filters | Evidence |
|---|---|---|
| Activity | Date range (6 presets + custom), Type (All/Expenses/Income), Category (multi), Sort (Newest/Oldest/Largest), text search | Confirmed (records_list_page.dart:445-475 chips, 526-533 presets, 556-558 type, 579-581 sort) |
| Money > Loans | None. Only text search. | Confirmed (loans_board.dart:20-25 hardcodes `LoanTypeFilter.all`, `DateRangeFilter.all`) |
| Money > Projects | None. Only text search. | Confirmed (projects_board.dart:~100 filters by text only) |
| Groups (list) | None | Confirmed (no filter symbols in groups_page.dart) |
| Group detail > Activity | One member filter, set by tapping a hero chip | Confirmed (group_detail_page.dart:210, 470-479) |
| Global search | 5-ish quick filters (overdue loans, unpaid projects, large amounts, last week) | Confirmed (search_providers.dart:118-126) |
| Home / Insights | Period only (week/month/year) | Confirmed (insights.dart, CLAUDE.md) |

**Why users feel filters were "lost"**
- Confirmed: v1.0.5 had a bottom-sheet filter on Records, Loans and Projects (`_FilterSheet`, `_LoansFilterSheet`, `_ProjectFilterSheet`; `git show v1.0.5:lib/features/*/ui/*_page.dart`). Loans had type + category + date range. Projects had status + category + date range. Records had type + category + range with From/To.
- Confirmed: v2 kept this only on Activity, as inline chips plus an expanding panel, not a drawer. Loans and Projects lost all filters. `LoansQuery` still supports type/category/range (providers.dart:150-181) and `ProjectStatusFilter` still exists (providers.dart:229), so the data layer is intact. The UI was removed.
- Confirmed: Activity's Type offers only All/Expenses/Income. `RecordsFilter` is a set of types (providers.dart:49-56), so loan types are queryable but not offered. Loan rows in Activity can't be isolated.
- Confirmed: no filters for amount range, loan direction/status, project state, person/counterparty, or payer. Nothing is persisted or saved.
- Strong hypothesis: the "more filters" ask is mainly about Loans and Projects, where v1 had filters and v2 has none, plus Activity gaps (amount, loan types).

**PDF / export**
- Confirmed: no PDF, CSV or export code in lib/. `share_plus` is present (pubspec.yaml:61), `path_provider` too. `pdf`, `printing`, `csv` are absent. The v2 PRD lists "Export a group (CSV)" as a phase-4 idea only (docs/prd/xpense-v2-prd-r2.html).
- Confirmed: Inter is the only bundled font (assets/fonts/inter) and does not cover Arabic-script glyphs. A PDF containing Urdu names or notes would render blank or boxes unless an Urdu font is embedded. Confirmed no Urdu/RTL handling in lib/.

**Reporting**
- Confirmed: Activity has an In/Out/Net/Count strip over the whole filter (`_SummaryStrip`, records_list_page.dart:~952, backed by unlimited `filteredTotalsProvider`). Insights has expense-by-period (insights.dart). Loans/Projects have StatTiles. Missing: by-category and by-person breakdown anywhere except Insights, no month-over-month comparison, nothing on Groups or Money beyond tiles.

**Due-date floating**
- Confirmed: Loans board already sorts by `_urgency` (loans_board.dart:94-98) and Projects only pushes *overdue* ahead (projects_board.dart:109-114); "due soon" projects are not promoted and the rest keep newest-first. Home "Up next" does full tiering with a 14-day window (up_next.dart, `kUpNextDueSoonDays = 14`).
- Confirmed: Activity orders only by occurredAt/amount (database.dart:513-526). Open loans with a near `expectedReturnAt` are not promoted there. There is no "Due date" sort option.
- Strong hypothesis: the feedback is about Loans/Projects/Activity not surfacing near-due items, so the existing urgency logic needs to be applied consistently, not invented.

## 3. How popular apps handled it

Sources actually opened are marked (opened). Others came from search snippets only.

- **Wallet by BudgetBakers.** Export lets you pick PDF/XLS/CSV with optional filters by account, record type, payment type (search snippet of support.budgetbakers.com/hc/en-us/articles/7151606064018; page returned 403 to my fetch). Non-premium web users can filter and print via the browser (support.budgetbakers.com/hc/en-us/articles/34607304316562). Pattern to copy: export = "what's on screen now", filters first.
- **Money Manager (Realbyte).** Help states filters apply to income/expense, transfers only if a setting is on (help.realbyteapps.com/hc/en-us/articles/360043267433; snippet only, fetch 403). Lesson: tell users which record kinds a filter excludes.
- **Monarch.** Saved reports restore filters, timeframe, chart type and grouping; exclude ("is not") filters; mobile is view-only for saved reports (help.monarch.com/hc/en-us/articles/21846787088916 and the October product update; snippets only). Lesson: filters and reports share one filter object.
- **YNAB.** Spending Breakdown has category and date filters and click-through from a chart slice to the transactions (support.ynab.com/en_us/spending-breakdown-H1H7YxmD0; snippet). Lesson: reporting is a view of the same filter, with drill-down.
- **Cashew.** Play listing: history with custom filters, CSV export, Google Sheets import (play.google.com/store/apps/details?id=com.budget.tracker_app; snippet). No PDF.
- **Todoist.** Smart sort for Today: date/time, then priority, deadline, manual order, creation (opened: todoist.com/help/todoist/features/default-sorting-order-in-todoist-mqmgerY7). Quote: "If you have overdue tasks, these can't be manually sorted in the Today view." Overdue is a fixed tier above due-today, not a user sort. Matches `up_next.dart`.
- **Material 3.** Filter chips narrow a collection and can open a menu for more options; menus can be adapted into bottom sheets on compact screens; scrim tap/swipe dismisses a modal sheet (m3.material.io/components/chips/guidelines and /bottom-sheets/guidelines; snippets, the chips page fetch gave only a title).
- **Complaints when apps removed filters.** I searched Reddit/Play/GitHub-style queries and found no citable thread of an expense app removing filters. I will not invent one. The only evidence of the complaint is this user feedback itself.
- **Not found:** Reddit/HN threads on these specific apps. Direct fetches of Wallet, Realbyte and Monarch help pages were blocked (403), so those rows rest on search-result snippets.

## 4. Recommended solution

**Decision: one shared filter drawer, per-tab filter models, one export path.** I'd do this, in this order.

**A. Filter drawer (use `showFamilyDrawer`, CLAUDE.md-mandated, not a stock bottom sheet).**
- Entry point: a single "Filters" chip with an active-count badge at the left of each tab's chip row. The inline chip row stays for the 1-2 most used filters per tab (Date, Type). Everything else lives in the drawer. Pinned actions row: "Reset" and "Show N results" (live count from the existing totals provider). Apply-on-close for the heavy fields, live count preview only.
- New shared widgets in `features/shared/filters/`: `FilterDrawer`, `FilterSection` (title + chips), `AmountRangeField` (uses `parseMoneyMinor`), `PersonPicker`. Reuse `PillChip`, `CategoryFilterSection`, `SlidingSegment`. Tokens only, so `design_guard_test` stays green.
- Per-tab filters:
  - Activity: date (presets + custom), type incl. loan given/taken (already supported by `RecordsFilter`), categories, amount min/max, "has counterparty/person", sort (Newest, Oldest, Largest, Smallest, Due date).
  - Loans: direction (all/lent/borrowed), status (open, overdue, due in 14 days, settled), person, date range, amount range, sort (Due soonest default, Largest, Newest). Data layer mostly exists in `LoansQuery`; add status/person/amount.
  - Projects: status (ongoing/overdue/due soon/delivered, `ProjectStatusFilter` exists), unpaid only, category, date range, sort (Due soonest default, Largest balance, Newest).
  - Groups list: owe/owed/settled, currency. Group detail: member (payer), category, date, amount.
- Data model: **no schema change**. Add fields to key classes `RecordsQuery`, `LoansQuery` and a new `ProjectsQuery`. Per CLAUDE.md update **both** `==` and `hashCode`, use `categoryKey()`-style canonical ordering for any new list, keep search-keyed families `autoDispose`. Add SQL in `watchRecords` for `minAmountMinor`/`maxAmountMinor`. Extend `RecordSort` with `smallest`, `dueSoonest`. Persisting last-used filters via SharedPreferences is optional and I'd skip it in v1 of this feature (wiring is 3 places per CLAUDE.md).
- Performance: filters are SQL (`watchRecords`), the list is paginated, `limit` is already in the key. Drawer state is local until Apply, so no provider churn while tapping chips. Keep the last good value while a new key loads, as Activity already does.

**B. Due-date float (small, do first).**
- Add a pure `dueTier(item, now)` shared with `up_next.dart`: overdue < due within 14 days < later < no date. Use it as the default sort on Loans and Projects (Projects currently promotes overdue only). In Activity add an opt-in "Due date" sort that puts open loans with `expectedReturnAt` first. Don't auto-reorder Activity by default, since it is a chronological ledger. That is the one point I'd push back on (see 7).
- Test as a pure function, like `screen_data_test`.

**C. PDF.**
- Packages (looked up on pub.dev API today): `pdf 3.13.1` (2026-09-19) and `printing 5.15.1` (2026-09-19). **Version trap:** both 3.13.x/5.15.x require Dart >=3.12 and Flutter >=3.41; the app is at Dart ^3.11.5 (pubspec.yaml:22). Either upgrade Flutter or pin `pdf ^3.12.0` and `printing ^5.14.3` (sdk >=3.3, flutter >=3.22). Check `flutter --version` before choosing; I could not run flutter in this environment.
- I would skip `printing` unless in-app preview/print is wanted. `pdf` plus the existing `share_plus` (write to a temp file from `path_provider`, then share) covers "download". `printing` adds a native plugin. If preview matters, use `Printing.sharePdf`/`PdfPreview`.
- New `lib/features/reports/`: `report_model.dart` (plain value classes: title, filter summary, totals, rows), `report_pdf.dart` (a top-level pure function taking the model and font bytes, returning `Uint8List`), `report_actions.dart`.
- Off the UI isolate: `Isolate.run(() => buildPdf(model, fontBytes))`. Isolates cannot use `rootBundle` (docs.flutter.dev/perf/isolates, opened via search), so load font bytes on the main isolate first and pass them in. Keep the model to plain data. For large ledgers use `pw.MultiPage` and a plain table of strings, no images; fetch the *unlimited* filtered rows with a one-shot query, not the paginated stream.
- Urdu/RTL: embed **Noto Naskh Arabic** (OFL) as a fallback font in `pw.ThemeData.withFont(fallback:)`, not Nastaliq. Evidence: pdf has had Arabic/RTL support since 3.9-3.10 (opened pub.dev/packages/pdf/changelog, entries 3.9.0 bidi, 3.10.5 RTL, 3.10.8 Arabic without bidi). But dart_pdf issue #1743 (opened, still open, "needs triage") reports disconnected letters when the Arabic font is a *fallback*, and #2000 reports a missing-letter cmap bug on 3.12.0 and 3.13.1 (github.com/DavBfr/dart_pdf/issues/1743, /2000). So: Strong hypothesis that Latin-primary + Arabic-fallback will misrender; use the Arabic font as the *primary* font for any text run containing Arabic characters (detect by code point range). Nastaliq is Guess-level unsupported, since I found no evidence dart_pdf runs GSUB shaping (a third-party README, payv-dart, claims Dart PDF libs substitute presentation forms only). Must be verified on-device with sample Urdu names.
- Content: header (app, date generated, filter summary as text, currency), totals strip, by-category table, row table. Money via `formatMoney` from minor units. PDF is a render of the same `ReportModel` the on-screen report uses.
- Entry: an "Export PDF" action in each tab's filter drawer footer and the app-bar menu. It exports exactly the active filter.
- Optional: CSV with the `csv` package (8.1.0, 2026-12-11). Cheap, and Wallet and Cashew both offer it. Not requested, so I'd leave it out unless you want it.

**D. Light reporting.**
- One reusable `ReportSheet` (drawer) opened from each tab, driven by the active filter: totals (in/out/net/count), top 5 categories with bars, top people (loans, groups via `personKey`), and this-period vs previous-period delta. Reuse `insights.dart` pure functions and `ProgressRail`. No new chart dependency (`fl_chart` is already in).
- Per tab: Activity (totals, by category, month comparison), Loans (outstanding, by person, overdue count), Projects (billed/received/outstanding, by category), Groups (net per group, by member).

## 5. Solved when
1. Activity, Loans, Projects, Groups and Group detail each open a drawer from one "Filters" chip with an active-count badge; Reset clears; closing keeps state.
2. Loans offers direction, status, person, date, amount; Projects offers status, unpaid, category, date; Activity offers loan types and amount range. Widget tests per tab assert the list changes.
3. Key classes include every new field in `==`/`hashCode`; a test asserts two equal queries built separately are equal (like `category_filter_test`).
4. Default Loans and Projects order: overdue, then due within 14 days (soonest first), then later, then undated. A pure test covers boundaries (today, day 14, day 15, null, settled excluded).
5. Export PDF from a filtered view produces a file whose row count equals the filter's total count (not the page size), totals equal the on-screen strip, and filter summary is printed.
6. PDF generation runs via `Isolate.run`; a 5,000-row ledger does not drop frames on a mid-range device (verify with a profile run).
7. A PDF containing an Urdu counterparty name renders joined letters in correct order, checked visually on-device.
8. A report view exists on each tab and agrees with the Home/Activity numbers for the same filter.
9. `flutter analyze`, `design_guard_test`, `icon_convention_test`, `layout_kit_test` (1.3x text, 48dp) pass; light and dark checked.

## 6. Work split
**MANUAL (owner)**
- Decide whether to upgrade Flutter to >=3.41 or pin older `pdf`/`printing`.
- Confirm which tabs matter most and whether saved/persisted filters are wanted.
- Choose the Urdu font (Noto Naskh vs. another) and OK its OFL licence in the app's licence list.
- On-device checks: Urdu PDF rendering, large-ledger export on a real phone, opening the PDF in the user's viewer.
- Share the PDF sample with the feedback senders; confirm "more filters" means what is listed above.
- Update `docs/play-data-safety.md` only if exports ever leave the device by something other than the share sheet (they do not, so likely no change).

**AUTONOMOUS (Claude, in repo)**
- Filter drawer widgets, per-tab query classes, SQL for amount/status/person, new sorts, due-tier function and tests.
- `ReportModel`, PDF builder, isolate wrapper, share flow, report sheet, tests against the in-memory DB.
- Bundle font asset, pubspec, CHANGELOG, CLAUDE.md and decisions.md updates.

## 7. Effort and risks
- Filter drawer + per-tab queries: **M-L** (five surfaces, key-class correctness).
- Due-date float: **S**.
- PDF export (Latin only): **M**. With Urdu verified: **M+** because of the dart_pdf RTL bugs.
- Light reports: **M**.
- Total: **L**; ship in three releases: (1) due sort + Loans/Projects/Activity drawer, (2) PDF, (3) reports.

**Risks**
- SDK constraint mismatch with `printing` 5.15.x / `pdf` 3.13.x (Confirmed from pub.dev API).
- dart_pdf Arabic fallback bugs (#1743, #2000), so Urdu could look wrong (Confirmed open issues; effect on this app is a hypothesis).
- A new key class that misses `==`/`hashCode` leaks providers (CLAUDE.md warns).
- Apps in this category share a pitfall: filters that silently exclude record types (Money Manager docs). Always show the active-filter summary on the list and in the PDF.

**Push back**
- Don't auto-float due entries in Activity by default; it is the ledger and its order should stay chronological. Put urgency on Loans, Projects and Home, with an opt-in "Due date" sort in Activity.
- "Every tab" should not mean identical UI. Groups list has little to filter. A search box and one status chip is enough there.
- Don't add `printing` just to share a file.
- PDF "light reporting everywhere" is wide. I'd cap v1 at four numbers and a by-category table per tab.
