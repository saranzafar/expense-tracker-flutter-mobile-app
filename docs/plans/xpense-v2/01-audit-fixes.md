# 01 · Audit fixes

**Goal:** fix the confirmed bugs and likely crash risks the audit found, with no
visual change. This is small and lands first.

**Branch:** `phase/01-audit-fixes`

## Confirmed bugs

### 1.1 `RecordsFilter.hashCode` depends on Set order

`lib/data/providers.dart:54`: `==` ignores order (`containsAll`), but
`hashCode => Object.hashAll(types)` doesn't. Two equal filters built in different
orders can hash differently. That breaks the `==`/`hashCode` contract for a
family key, so the app can create a duplicate provider and flash `AsyncLoading`.

**Fix:** `Object.hashAllUnordered(types)`, the same as `search_providers.dart:46`.
**Test:** add a case to `test/category_filter_test.dart`:
`RecordsFilter({income, expense}) == RecordsFilter({expense, income})`, and the
two hashes are equal.

### 1.2 Pull-to-refresh waits on the wrong provider during search

`lib/features/records/ui/records_list_page.dart:287`: the build creates
`RecordsQuery(..., query: _query)`, but `onRefresh` creates it without `query`.
During a search, the refresh spinner waits on a different autoDispose provider.
That provider is created, awaited and then thrown away.

**Fix:** add a single `RecordsQuery _currentQuery()` helper that both the build
and the refresh use. Do the same for the totals query if it is built twice.

### 1.3 Outer `context` read inside dialog and sheet builders

This is the known `_dependents` crash class (see `CLAUDE.md`, Conventions). Sites:

- `records_list_page.dart:448-450, 575`
- `record_form_page.dart:323`
- `project_form_page.dart:94`
- `projects_page.dart:575`
- `loans_page.dart:661`
- `project_detail_page.dart:316`
- `settings_page.dart:206`, plus the builders at 229 and 289 (`context.ink`)

**Fix pattern:** inside `builder: (ctx) => …`, use only `ctx`. Read colour values
from the outer context into locals before calling `showDialog` or
`showModalBottomSheet`. Many of these sites are deleted in Phase 2, when they
move to `promptForText` or `confirmDestructive`. Fix them here anyway, so this
phase ships safe on its own.

## Likely risks

### 1.4 `promptForText` controller lifecycle

In `lib/features/shared/app_dialogs.dart:30`, the `TextEditingController` is
created inside the `showDialog` builder. If the builder runs again (for example
when the keyboard changes the insets), the text resets, and the controller is
never disposed.

**Fix:** a private `_PromptDialog extends StatefulWidget` that owns the
controller in `initState` and disposes it in `dispose`. `promptForText` keeps
its signature.

### 1.5 `GlobalObjectKey(this)` in `search_icon_button.dart:24`

The key is built from the widget instance, so each time the parent rebuilds
there is a new key and the subtree is torn down. **Fix:** make the button stateful
and keep a `final _key = GlobalKey()` in its state. Check that the
expand-from-button rect animation (`ExpandReveal`) still finds the key.

### 1.6 Families that leak streams

Each of these keeps its stream alive forever:

- `customChartDataProvider` (`providers.dart:337`): one stream per custom date range ever picked.
- `projectByIdProvider` and `projectPaymentsProvider` (`:208-214`): one per project detail opened.
- `loanByIdProvider` and `loanPaymentsProvider` (`:220-225`): one per loan detail opened.

**Fix:** switch them to `StreamProvider.autoDispose.family`. If a detail page
reads one of these from a callback after an `await`, check `mounted` and re-read
it with `ref.read` (`loan_detail_page.dart:132`, `project_detail_page.dart:327`).
Run the loan and project detail flows by hand, because autoDispose can make
"open detail, then pop" show a loading frame.

## Docs

- `CLAUDE.md`: change `version: 1.0.4+5` to the real value from `pubspec.yaml`,
  and replace "single smoke test" with the actual test list.

## Exit criteria

- [ ] `flutter analyze` is clean, and `flutter test` passes, including the new hash test.
- [ ] Hand-check on the emulator: search Records, pull to refresh, and the spinner ends.
- [ ] Hand-check: each "new category" and delete dialog opens and closes 5×
      with no exception in the logs.
- [ ] `CHANGELOG.md`, under Unreleased → Fixed: the refresh-during-search item.
