# 2.1 notes: feature toggles and recycle bin

## (a) CHANGELOG lines

Added
- Settings > Features: switches for Groups, Split, Loans, Projects and Insights. Hiding a feature hides its tab, rows, tiles and search results. Your data is kept and still counts in your balance. Split needs Groups ("Turn on Groups first").
- Recycle bin (Settings > Recycle bin). Deleted records, loans, projects, payments, repayments and categories stay for 30 days and can be restored, with the same ids and dates. "Empty bin" removes them for good.

Changed
- Deleting now shows "Moved to bin" with Undo. Undo restores from the bin, so it still works after the app is closed.
- Deleting a project now says it goes to the bin (it used to have no undo at all).
- Data format: schema version 9. Backups made by 2.1 cannot be restored on 2.0.x.

Fixed
- Deleting a loan no longer leaves its repayments behind as orphan rows.
- Deleting a category can now be undone (the records it was on are re-linked).

## (b) CLAUDE.md paragraphs

Replace "## Data model (drift, `schemaVersion = 8`)" with `schemaVersion = 9`, and add this row to the table:

| `Trash` | The recycle bin (v9). One JSON snapshot per deleted thing: `id`, `kind` (`record · loan · project · projectPayment · loanPayment · category`), `title`, `amountMinor` (nullable), `deletedAt`, `payloadJson`. The live tables never hold a deleted row, so every balance, search, chart and invariant is unchanged. |

Add after the "project-payment ↔ income invariant" paragraph:

**Recycle bin (`lib/data/recycle_bin.dart`).** `deleteRecord`, `deleteProject`, `deleteProjectPayment`, `deleteLoanPayment` and `deleteCategory` write one `Trash` snapshot in the same transaction and return its id (null when nothing was deleted). Pass `bin: false` only when undoing an add (a duplicate, a fresh payment). A loan's `LoanPayments` are deleted with it and snapshotted with it (no orphans). A project snapshot holds the project, its payments and their income records. `restoreFromBin(id)` puts back identical rows (ids, createdAt, occurredAt, flags) in one transaction and removes the entry. A child whose parent is still in the bin (payment of a binned project, repayment of a binned loan) is **blocked** with a message; a payment whose project is gone for good restores as plain income, a repayment of a vanished loan is refused. Category restore re-links only rows that are still uncategorised. Group expenses, settlements and mirrors never enter the bin (the server has no undelete; mirrors throw `GroupMirrorLockedException` as before). Retention is `kBinRetention` (30 days); `purgeExpiredBin(now)` runs on launch and resume from `home_shell.dart` via `clockProvider`, with no transaction (it must not hold the connection beside the first queries), and also drops instalments whose loan no longer exists. The island's undo is "Moved to bin" + Undo and calls `restoreFromBin`. `deleteRecordForUndo`/`restoreDeletedRecord`/`deleteProjectPaymentForUndo`/`restoreProjectPayment` remain as the in-memory path (tests) and do not write the bin. `AppDatabase.binClock` pins the stamp in tests. Locked by `recycle_bin_test`, `migration_v9_test`, `recycle_bin_page_test`.

Add under "State management":

**Feature toggles (`lib/data/features.dart`).** `featuresProvider` (`FeatureFlags`: groups, split, loans, projects, insights; stored as `feature_<name>` bools, default on, wired in the repo, the notifier and `main.dart`, and in the backup settings JSON under `features`) is the user's choice. `featureAvailabilityProvider` is what the app reads: Groups also needs Supabase in the build; Split is effective only while Groups is (its stored choice survives). Toggles hide surfaces only: data is never deleted and `watchStats`/`availableBalance` keep counting hidden loans, projects and groups. Gated: dock tabs (`shellTabsProvider`; Money is removed when both Loans and Projects are off), "+" tray (Split by Split, Settle by Groups), Groups badge, Up next (`showLoans/showGroups/showProjects`), Home tiles and "so far" donut, global search sections and quick filters, Money (one half = no segment), the record form (no Lent/Borrowed for new records, no Split step), Settings > Features. `ShellNavController` listens to the tab list and keeps the user on the same tab (Home when theirs is gone). **Slot for the Reminders and Cat rows:** `AppFeature` and `FeaturesSection` carry a marked comment; those engineers add their own enum value, prefs key and row.

Add to the Testing list: `features_test` (all 2^5 x supabase availability combinations, tab-index remap, tray, Money with one half, Settings rows), `recycle_bin_test`, `recycle_bin_page_test`, `migration_v9_test`.

## (c) docs/decisions.md rows

- Schema v9 (recycle bin): the v8 freeze is lifted by the owner. One additive table, snapshots not soft-delete columns, so no query needs an `isNull` filter and no deleted money can leak into the balance.
- Bin retention 30 days (PRD §3b), not 3: every mainstream bin keeps 7-30 days and rows cost bytes.
- Group expenses and settlements are not binnable: they sync and the server has no undelete.
- Feature toggles hide, never disable: the balance keeps counting hidden loans, projects and groups.

## (d) Privacy / data safety

Deleted items now persist on the device, and in the Drive backup, for up to 30 days after deletion (counterparty names, amounts, notes). Update `docs/privacy-policy.md` and `docs/play-data-safety.md`: "Items you delete are kept in an on-device recycle bin for 30 days and are included in your optional Drive backup until they expire or you empty the bin." Nothing new is sent to any server.

## (e) Manual steps for the owner

- Device check of the upgrade from a real 2.0.0 install (v8 -> v9) and of restoring an old v8 backup on 2.1.
- A 2.1 backup cannot be restored by a 2.0.x app (schema newer than installed). Mention it in the release notes.
- Look at Settings > Features and the Recycle bin page on a device in light and dark, and with all of Loans, Projects and Groups switched off.
- Update the two policy docs (above).

## (f) Not done, and why

- No Reminders or Cat row: owned by other engineers, slot is marked in `features.dart` and `features_section.dart`.
- No per-item "delete forever" in the bin (only Empty bin), not in the brief.
- Hidden Loans/Projects do not hide the Person page or the Activity rows of existing loans: the data is still real money in the ledger.
- Groups hidden does not stop sync or the account section; only surfaces are hidden.
- The Insights toggle hides the Home donut and makes the Spent tile non-tappable. The Insights page itself is only reachable from those.
- Existing tests changed: `migration_v8_test` now expects `user_version` 9 (a v7 file migrates all the way up). Nothing else.
- Docs for ui_tour (new screens) not added.
