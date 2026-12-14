# 2.1 notes: filters, due ordering, reports, PDF

Branch `feat/2.1-filters`. Owner-facing merge notes; CHANGELOG, README and CLAUDE.md are untouched on this branch.

## (a) CHANGELOG lines

**Added**
- One Filters drawer on Activity, Loans, Projects, Groups and each group's Activity feed, with an active-count badge and Reset.
- Activity: filter by amount range and by loan types; sort by Smallest and by Due date.
- Loans: filter by direction, status (open, overdue, settled), person, date and amount. Projects: status, still-to-receive, category and start date. Groups: name and balance (owes me, I owe, settled).
- A Report on each of those tabs: totals, top categories, top people, and (Activity) the change against the previous period. Numbers equal the on-screen totals.
- Export PDF from any report. Urdu and Arabic names render correctly (Noto Naskh Arabic is bundled).

**Changed**
- Loans and Projects are ordered by urgency: overdue, due within 14 days (soonest first), later, undated. Settled and delivered come last.
- Activity's Category and Sort chips moved into the Filters drawer.

**Fixed**
- Filtering Loans no longer flashes a skeleton; the last rows stay (dimmed) until the new ones arrive.

## (b) CLAUDE.md paragraphs

Add to Layout under `core/`: `due_order.dart  # DueTier, dueTierOf, sortByDue (shared by Up next, Loans, Projects)`, `report_model.dart · report_pdf.dart  # ReportModel (plain data, isolate-safe) and the pdf builder`. Under `data/`: `filters.dart · filter_providers.dart  # per-tab filter models and pure apply functions`. Add `features/reports/` and `features/shared/filters/` to the feature list.

Add a section after "Search":

> **Filters and reports (2.1).** Every filterable tab has one value class holding its whole filter (`ActivityFilters`, `LoansFilter`, `ProjectsFilter`, `GroupsFilter`, `GroupFeedFilter`) with `==`/`hashCode` over every field. Collection fields are stored sorted (`categoryKey`). The drawer is `showFilterDrawer` (`features/shared/filters`): it edits a draft and the list only reacts on Apply. Loans, Projects and Groups keep their filter in a `StateProvider` (app-session lifetime); Activity keeps it in page state. Amount, date and direction filter in SQL (`watchRecords`); loan status and person filter in Dart (`splitLoans`) because `personKey` is Dart-side. The Loans amount filter is on principal. The Projects date filter is on `startDate`.
>
> **Due order** is `core/due_order.dart`: overdue, due within `kDueSoonDays` (14) soonest first, later, undated, done last; stable. Up next, Loans and Projects share it. Activity stays chronological unless "Due date" is picked.
>
> **Reports** are `ReportModel` (strings and ints only, so it crosses an isolate) built by pure functions in `features/reports/data/report_builders.dart` from the same rows and totals the screen uses. The PDF is built in `core/report_pdf.dart` inside `Isolate.run`; fonts are read on the main isolate (`loadReportFonts`) and passed in. Urdu: a pure-Arabic string is one RTL paragraph in Noto Naskh with Inter as fallback; a mixed string is split into script runs laid out in a Row (dart_pdf does not shape mixed runs). Never use Naskh as a fallback font for Latin text, it corrupts shaping. Row count in the PDF is the filter total, not the page size.

## (c) docs/decisions.md rows

| Decision | Why |
| --- | --- |
| Filter state in `StateProvider`s, not persisted | A filter that survives a restart reads as missing data. Session lifetime matches the tab. |
| Loan status and person filtered in Dart | `personKey` normalisation is Dart-side; the ledger is small. |
| PDF built in `core/` | Layout constants (points, not dp) would trip `design_guard_test`; the PDF is not UI chrome. |
| Mixed Urdu/English split into runs | dart_pdf shapes Arabic only in an RTL paragraph with the Arabic font first; Latin in that paragraph reverses. |
| Report bars are ink | No category colour token exists, and the palette rule is colour only for meaning. |
| Reports one-shot, not live | A report is a snapshot you export; it reads unlimited queries once. |

## (d) Privacy and data safety

No new data collected or sent. The PDF is written to the app's temp directory and handed to the OS share sheet by the user's action; nothing leaves the device otherwise. Two OFL fonts are bundled; their licences are registered in the licence page. No change needed to `privacy-policy.md` or `play-data-safety.md`.

## (e) Manual steps for the owner

- Check an Urdu PDF on a real phone (names in loans, group members, notes) in a PDF viewer other than Preview. Rendering was verified by rasterising a sample on macOS only.
- Share-sheet check on a release build (obfuscated): `share_plus` file share and the isolate.
- APK grows about 0.5 MB (two Naskh weights).
- `pubspec.lock` moved `archive` 4.0.9 to 4.7.1, `xml` 6.6.1 to 7.0.1 and `vector_graphics_compiler` to 1.3.4 (needed by `pdf` 3.13.1 and `image`). `pdf` effectively requires Dart 3.12 although `pubspec` says `^3.11.5`.
- Run `tool/ui_tour.sh` for light, dark and 1.3x on the new chip rows.

## (f) Not done, and why

- No live "Show N results" count in the drawer: it would need a query per tap. The list updates on Apply.
- Previous-period comparison exists on the Activity report only; loans, projects and groups have no natural period.
- No saved or persisted filters.
- Group detail has no category filter (group expenses have a free-text category name, not an id).
- Widget tests cover Activity, Loans, Projects and the report sheet opening; Groups list and group feed filters are covered at the pure-function level (`filters_test`) plus the existing groups UI tests.
- A 5,000-row PDF takes about 18 s in a debug-VM test; release is much faster but unmeasured on a device.
- dart_pdf open issues (#2000, #1743) around bidi shaping may show on exotic scripts; Urdu and Arabic were checked.
