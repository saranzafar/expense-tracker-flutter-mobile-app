# Feedback groups G + H: feature toggles and recycle bin

## 1. Feedback items covered
- **G.** Settings with toggle switches to enable/disable features, respecting dependencies (Groups needs sign-in, Split needs Groups, Loans/Projects/Insights hideable).
- **H.** Recycle bin: anything deletable goes to a bin for 3 days; restore; empty bin; smooth.

## 2. Root cause in THIS codebase

### G. Toggles
- Confirmed (lib/shell/home_shell.dart:42-47): `shellTabsProvider` only reads `supabaseEnabledProvider`, a build-time constant (Env dart-defines, overridden in main.dart:57). There is no user-level feature switch anywhere.
- Confirmed (home_shell.dart:141-158): `addTrayOptionsProvider` gates Split/Settle on sign-in + a writable group in the app currency. Dependency logic already exists, but only as "hide when unavailable", never as a user choice, and never explained.
- Confirmed (home_shell.dart:70-83): `goToTab(loans/projects)` maps to Money. Money is one tab holding Loans and Projects halves (`moneySectionProvider`). Hiding only Loans or only Projects means Money shows one half; hiding both removes the tab.
- Confirmed (CLAUDE.md "Settings notifiers"; settings_repo.dart; main.dart:56-71): a persisted setting needs three places: repo, notifier, `overrides:` in main.dart. Existing Switch rows in settings_page.dart ("Hide amounts" ~l.260, "Google Drive backup" ~l.489) are the UI pattern.
- Confirmed (backup_repo.dart:161): app settings ride in the Drive backup metadata (`themeMode` etc.). New toggles should be added there too or a restore resets them. Backup keys are additive JSON, so old backups just lack them (default on).
- Confirmed: no schema change is needed for G. SharedPreferences only.
- Other consumers of the same features that a toggle must also gate (Strong hypothesis, not exhaustively traced): Home tiles/"Up next" (up_next.dart: loans, projects, group debts), Insights entry on Home, global search sections and quick filters (overdue loans, unpaid projects), "+" tray, Activity loan type in the record form (loanGiven/loanTaken), Person page, ui_tour. Needs a grep pass during implementation.
- Design decision, not a bug: hiding must not delete or stop counting data. `watchStats` and `availableBalance` include loans and group positions. If Loans is "off" but balance still subtracts lent money, the number is unexplainable. Recommend: toggle hides UI surfaces only, and the balance stays the same, with one line saying so. Alternative (exclude from balance) changes accounting and I would not do it.

### H. Recycle bin
Delete paths today, all hard deletes unless noted:
- **Records**: `deleteRecord` (database.dart:613-631) hard-deletes; also hard-deletes the linked `ProjectPayments` row. Throws `GroupMirrorLockedException` for group mirrors. Undo exists only as a 5 s island callback: `deleteRecordForUndo` / `restoreDeletedRecord` (activity_data.dart:55-95), in-memory snapshot, lost on app kill. Confirmed.
- **Loans** are Records. `deleteRecord` does not touch `LoanPayments` (they key on loan id, docs at activity_data.dart:53-55). Confirmed: deleting a loan leaves orphan instalments forever. A bin must purge them at expiry, or snapshot them.
- **Projects**: `deleteProject` (database.dart:1615-1631) hard-deletes the project, its payments and their income records. UI (project_detail_page.dart:365-376) is confirm dialog only, **no undo at all**. Confirmed. This is the most dangerous path.
- **Project payments**: `deleteProjectPayment` hard-deletes payment + income; has a 5 s undo via `restoreProjectPayment` (database.dart:1713-1736), which silently does nothing if the project is gone. Confirmed.
- **Loan payments**: `deleteLoanPayment` (741-750) hard delete + re-open loan; 5 s undo via `restoreLoanPayment` stores prior returned flags. Confirmed.
- **Categories**: `deleteCategory` (814-821) nulls `categoryId` on records and projects, then deletes. Irreversible even in principle: the set of affected rows is not recorded. Confirmed.
- **Group expenses / settlements**: soft-deleted tombstones (`deletedAt`), but they sync to the server (`delete_expense` RPC, rpc.sql:474-491, idempotent: "if deleted_at is not null then return"). Server has no undelete RPC. Confirmed. Restoring locally would diverge from the server and other members.
- Existing tombstone columns are for sync, not a user bin. Their queries filter `deletedAt.isNull()` everywhere (database.dart:912-1014).
- **Schema**: Confirmed frozen at v8 (`schemaVersion => 8`, docs/decisions.md l.31, l.46). That is a project decision, not a technical limit. Any bin that adds a table or column needs v9 with an `if (from < 9)` block. Implications: (a) `restoreFromDrive` refuses backups with a newer schema (backup_repo.dart:109-113), so a v9 backup cannot be restored on a v8 install, and users cannot downgrade the app after upgrading; (b) all earlier backups restore fine (migrate up). An additive new table is the safest possible v9.

## 3. How popular apps handled it (sources)
Retention windows:
- Google Photos: "Photos and videos that you delete will stay in your trash for 30 days" (https://support.google.com/photos/answer/10100180). Press reports it was cut from 60 to 30 days in Sept 2026 (https://9to5google.com/2026/09/08/google-photos-trash-bin-now-deletes-media-after-30-days-down-from-60-days/); I found no user-complaint threads, only news coverage.
- Gmail / Drive: 30 days (consistent across secondary sources; I did not fetch Google's own page).
- Notion: "By default, pages stay in Trash for 30 days" (https://www.notion.com/help/duplicate-delete-and-restore-content).
- Samsung (Gallery, My Files, Notes): up to 30 days, bin still uses storage, no cap (https://www.sammobile.com/news/does-the-recycle-bin-still-use-phone-storage/). Notes duration conflicts across sources; unverified.
- Google Keep: 7 days (https://digitash.com/google/recover-deleted-notes-trash-bin-restore-timeframe-google-keep/; Google's own help page was only seen in search results).
- Finance apps: Fast Budget restore "up to 5 days later, or 14 days with the Ultra plan" (https://fastbudget.app/web-app). Goodbudget: deletion "cannot be undone, and deleted items cannot be restored" (https://goodbudget.com/help/q-i-deleted-a-transaction-what-should-i-do/). Quicken: deletes treated as permanent, only same-session revert (secondary source, quickadvisorshub.com). Monarch, YNAB, Money Manager: I could not confirm either way.
- Todoist: could not confirm a deleted-task bin; its docs point to backups and the activity log.

Why 3 days is short (honest limit: I found **no** user complaint specifically about a 3-day bin; no Reddit threads surfaced via search). What I did find: the shortest mainstream consumer windows are 7 days (Keep) and 5 days (Fast Budget free); Windows Storage Sense's shortest option is 1 day, opt-in. OneDrive's "3 days" appears only as a storage-full eviction. So 3 days is below every mainstream default. Reasoning (mine, not sourced): finance mistakes are found late, at month-end reconciliation or when a loan counterparty disputes a figure. A weekend away plus a Monday review already burns 3 days.
- Cost of a longer window here is tiny: rows are bytes, not photos, so Samsung's storage objection does not apply.

Sync-and-restore hazard (directly relevant): master-of-coin issue #115, "A reversible local action produced an unreversible remote one, and the UI reports success." (https://github.com/abhijeet-reddy/master-of-coin/issues/115). Same shape as our group expenses.

Dependency UX:
- Android AndroidX Preferences: a dependent preference "will be disabled" when its parent is off or unset (docs for `setDependency`, https://developer.android.com/reference/android/preference/Preference; the AndroidX customize page I fetched did not quote it). The platform default is disable with no reason.
- koolbot PR #983: greys out dependent toggles with a "requires X" hint, and refuses turning a parent off while a dependent is still on (https://github.com/lonix/koolbot/pull/983). Small project, but the pattern is clear.
- ValOvinnikov/blog#7210: locked toggles should stay focusable and announce why (https://github.com/ValOvinnikov/blog/issues/7210), also matches Material guidance to explain disabled controls (design-blog recommendation, not a Material rule).
- Notion "Customize sidebar" and Todoist Settings > Sidebar both let users hide sections without deleting data (notion.com/help/navigate-with-the-sidebar, todoist.com/help/articles/customize-the-sidebar-in-todoist-S9JLTYqZV).
- Not found: Telegram, Samsung Labs/Good Lock, Apple "modules" dependency UX. I did not locate sources and will not claim them.
- Reddit/Play reviews on bloated finance apps: search returned no threads. Only marketing pages and one vendor-hosted review ("too cluttered, too many functions", monee-app.com, self-promotional). Treat the bloat argument as the owner's own user feedback (group G), not external evidence.

## 4. Recommended solution

### G. Feature toggles (no schema change)
Model: one `FeatureFlags` value class (immutable, hand-written ==/hashCode per CLAUDE.md) with bools `groups, split, loans, projects, insights`, default all true. Persisted as separate SharedPreferences bools (`feature_groups`, ...), via `SettingsRepo` read/write, a `FeaturesNotifier` with a throwaway `build()`, and `featuresProvider.overrideWith(() => _PrefilledFeatures(...))` in main.dart. Add to the backup settings JSON (backup_repo.dart ~l.161) with default true when missing.

Effective availability lives in ONE derived provider (`featureAvailabilityProvider`) that returns, per feature, `enabled` plus `blockedReason`:
- Groups: needs Supabase configured. If signed out it can still be ON (the tab shows its sign-in prompt, as today). Do not force sign-in as a precondition of the toggle, only of using it. Pushing back on the brief's "Groups needs sign-in": making the toggle unavailable while signed out removes the only discovery path for Groups. I'd keep the toggle always usable and show "Needs sign-in" as a status line.
- Split: depends on Groups ON (hard dependency, disabled with "Turn on Groups first"). Turning Groups off sets effective Split off but keeps the stored Split value, so it restores on re-enable. Same for Settle: tie it to Groups, no separate toggle.
- Loans, Projects: independent. Both off removes the Money tab; one off shows Money with one half and no segment control.
- Insights: independent.
Settings UI: new "Features" GroupedSection with `AppListRow` + `Switch` (ink, not green, per design rules). A blocked row is disabled but keeps its detail text ("Needs Groups"), stays focusable with Semantics describing the reason (a11y skill). No SnackBar; island `showInfo` for "Groups hidden · your data is kept".

Files: settings_repo.dart, new lib/data/features.dart (or in settings_repo), main.dart, home_shell.dart (`shellTabsProvider`, `addTrayOptionsProvider`, `goToTab` already no-ops for missing tabs), money page (hide segment half), home tiles/up_next.dart (filter sections by flag), search (hide sections and quick filters), record form (loan types when Loans off: still allow existing loan edit), settings_page.dart, backup_repo.dart, onboarding unaffected. Guard against: a hidden Money tab while `moneySectionProvider` targets it, a deep link or pendingSearch aimed at a hidden tab, and `shellNavProvider.current` index going out of range when tabs shrink (clamp to Home on change). Confirmed risk: `ShellNavState.current` is an index into `shellTabsProvider`, so changing the list at runtime shifts what the index means.

Do not change accounting: balance and stats keep counting hidden features. State this in the toggle's footer.

### H. Recycle bin
Recommended design: a single new drift table `RecycleBin`, **snapshot rows, not soft-delete columns**.
Columns: `id` (uuid), `kind` (record | project | projectPayment | loanPayment | category), `label` (display name), `summary` (e.g. amount text), `payloadJson` (full snapshot of every row removed, in dependency order, incl. original ids/timestamps), `deletedAt`, `expiresAt`. Reason for snapshots over `deletedAt` columns on Records/Projects: every query (watchStats, search, insights, charts, Up next, people) would need an `isNull` filter and any miss silently leaks deleted money into the balance, which would break the project-payment↔income and group invariants. With snapshots the live tables never contain deleted rows, so every existing invariant and test stays valid.

Per kind, snapshot and restore:
- Record: row (+ its project payment if any, as today's `DeletedRecord`) (+ for a loan, its `LoanPayments`). Generalise `deleteRecordForUndo`/`restoreDeletedRecord` rather than adding parallel code. Restore re-inserts with original ids (reuses `insertOnConflictUpdate`). If the parent project no longer exists the record restores as plain income (existing behaviour).
- Project: project + payments + their income records. Restore all in one transaction, restoring both sides of the invariant.
- Project payment / loan payment: already have restore code; route them into the bin instead of the 5 s memory closure. Restore of a payment whose project/loan is itself in the bin: block with "Restore the project first" (or restore the parent implicitly; I prefer block, simpler to reason about). Note `deleteProject` delete cascades payments, so bin only the project entry, not each payment, to avoid double-restore.
- Category: snapshot the category plus ids of records/projects that referenced it; restore re-links only those rows whose `categoryId` is still null.
- **Group expenses/settlements: keep OUT of the bin.** They are shared and synced; the server has no undelete, so a local restore would lie to the other members (cf. master-of-coin #115). Keep today's behaviour and make the confirm dialog say "Delete for everyone, cannot be undone". Group mirrors stay locked (`GroupMirrorLockedException`), so they never reach the bin.
- Island undo stays: it becomes "Moved to bin · Undo", and Undo just restores from the new table entry (works across app kills now).

Purge: no background worker (offline-first, no new package). On app launch and resume, run `purgeExpiredBin()` in `home_shell.dart` beside the drain triggers; it deletes expired rows and, for loans, any orphan `LoanPayments` whose loan no longer exists. "Empty bin" = confirmDestructive + delete all. UI: Settings → "Recycle bin" row (count badge), a page using LargeTitleScaffold / AppListRow with "x days left", Restore (swipe or tap) and Empty bin; restored item feedback via island.

Retention: **recommend 30 days, configurable-free**, not 3. Floor at 14. Reasoning above (shortest mainstream defaults 5-7 days, no complaints found specific to 3 days, but cost of longer is bytes). Implement as one const `kBinRetention`, so changing is a one-line edit. If the owner insists on 3, store `expiresAt` per row (as proposed) so changing it later does not retroactively purge.

Packages: none needed (drift, uuid, rxdart, shared_preferences already in pubspec; drift ^2.18.0 declared, my notes did not verify the lockfile version). JSON via dart:convert; Drift `RecordRow.toJson/fromJson` already generated (serializer used in database.g.dart), so snapshots are cheap.

Schema: v9, additive table only: `await m.createTable(recycleBin)` in `if (from < 9)`, bump `schemaVersion`, regenerate with build_runner, add `migration_v9_test` modelled on `migration_v8_test`, update CLAUDE.md (schemaVersion text, data model table), docs/decisions.md (unfreeze v8, say why). Backup implication stated in section 2: v9 backups will not restore on a v8 app. Because the bin sits in the same SQLite file it rides along in backups and is restored too; expired rows are purged on next launch. Alternative without a migration: store snapshots in a JSON file or SharedPreferences. I would not: it escapes the Drive backup, the transaction, and the Clear-all/restore flows, and so reintroduces the stale-state bugs CLAUDE.md warns about around restore.

Also update: DevSeed.clear and "Clear all data" must clear the bin; `restoreFromDrive` invalidates databaseProvider, fine. `docs/privacy-policy.md` / `play-data-safety.md`: deleted data now persists on device and in the Drive backup for the retention period; mention it (Confirmed requirement per CLAUDE.md doc rules). CHANGELOG Added entries.

## 5. Solved when
G:
1. Settings shows Features rows for Groups, Split, Loans, Projects, Insights; each persists across restart and restores from a Drive backup; missing key means on.
2. Groups off: Groups dock tab, Up-next group rows, "+" Split/Settle and groups badge are gone; stored group data and balance unchanged (assert `watchStats` equal before/after).
3. Split row disabled with visible text "Turn on Groups first" while Groups is off; its stored value is restored when Groups is turned back on. Semantics label exposes the reason.
4. Loans and Projects both off: no Money tab; selected tab index stays valid (test with tabs shrinking while on Money). One off: Money shows only the other half without the segment control.
5. Unit test of `featureAvailabilityProvider` over all 2^5 combinations (no state where a dependent is effective without its parent).
6. Existing tests pass (shell_test, shell_boot_test, money_page_test, settings tests); widget tests in light/dark and 1.3x text.
H:
1. Deleting a record, loan, project, project payment, loan payment or category creates one bin row; none of them is hard-gone for the retention period.
2. Round-trip tests on in-memory DB: delete then restore yields identical rows (ids, createdAt, returned flags), for project with payments+income, loan with instalments, category with re-linked rows. Existing `undo_restore_test` still passes.
3. Project-payment↔income invariant holds after every restore (each payment has exactly one income record, and vice versa), including after the project was deleted and restored.
4. Restoring a payment whose parent is binned shows a clear blocked message; no orphan rows are created.
5. Group mirrors and group expenses never enter the bin; `group_mirror_test` unchanged.
6. Expired rows (clock pinned via `clockProvider`) are purged on launch; orphan loan instalments are purged; "Empty bin" empties; Clear-all-data empties.
7. Undo survives killing the app within the window.
8. migration_v9_test: v8 database upgrades with data intact; a v8 backup restores on v9.
9. Bin screen passes the 48dp, text-scaling and light/dark checks.

## 6. Work split
MANUAL (owner):
- Decide retention (recommend 30 days, the brief says 3) and whether to lift the v8 schema freeze.
- Decide the semantics: hidden features still count in balance (recommended) or not.
- Decide whether Groups toggle is available when signed out (recommend yes).
- Update Play Data safety form / privacy text publication if wording changes; device check of upgrade path from v2.0.0 with real data and a restored v8 backup; emulator tour on a real device.
- Bump version/versionCode and release (see release-infra memory: versionCode trap).
AUTONOMOUS (Claude):
- All Dart: settings repo/notifiers/main wiring, availability provider, settings UI, gating in shell/home/search/money/record form, backup settings keys, drift table + v9 migration + regenerate, bin snapshot/restore/purge, bin page, island wording, tests listed above, CLAUDE.md / decisions / CHANGELOG / privacy docs edits, ui_tour entries.

## 7. Effort and risks
- G: **M**. Logic is simple, but the gating surface is wide (tabs, tray, Home, search, Money, forms). Biggest risk is a missed surface leaving a hidden feature visible, and tab-index shift (see §4).
- H: **L**. The data work is straightforward, the care is in restore ordering and the two invariants. Risk: partial restores (parent missing), double-counting if a restore runs twice (use `insertOnConflictUpdate` and delete the bin row in the same transaction), and bin rows holding counterparties/amounts in backups (privacy wording).
- Pushbacks: (1) 3 days is below every mainstream default I found; recommend 30. (2) "Anything deletable" should exclude group expenses and settlements (server cannot undelete). (3) "Groups needs sign-in" should be a status, not a lock on the toggle. (4) Hiding is not disabling: balance must keep counting hidden features, or the headline number becomes inexplicable. (5) Unfreezing the schema is the real cost of H; if the owner refuses v9, the only honest alternative is a longer in-memory/file-backed undo for projects only (lowest-effort fix to the worst gap: project delete has no undo at all).
- Evidence gaps: no sourced user complaints about 3-day bins, nor Reddit threads on bloated finance apps, nor Telegram/Samsung Labs/Apple module dependency UX. I searched and did not find them.
