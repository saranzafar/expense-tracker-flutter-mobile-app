# Feedback group B: Data portability (backup on any version, export/import)

## 1. Feedback items covered
1. A user tried to go back to the previous version. Restoring his Drive backup said he must update the app. Owner wants backup to work on any version, no version forcing.
2. Owner wants a future-proof format, with export to a local file and Google Drive, and import/restore from either, for every version.

## 2. Root cause in THIS codebase

- **Confirmed (lib/features/backup/data/backup_repo.dart:109-114).** `restoreFromDrive` reads `schemaVersion` from the Drive file's description and returns `RestoreOutcome.schemaTooNew` if it is greater than `db.schemaVersion`. The UI maps it to "Backup is from a newer version. Update the app first" (backup_page.dart:242). This is a policy check, not a technical failure.
- **Confirmed (git show v1.0.5:lib/features/backup/data/backup_repo.dart:104-107).** v1.0.5 has the identical check, with schemaVersion 7. v2.0.0 is schemaVersion 8 (database.dart:362). So a v8 backup is refused by every v1.0.x app that carries this check. I only read v1.0.5; v1.0.0-1.0.4 are Guess (probably the same).
- **Confirmed (drive_client.dart:112-126, backup_repo.dart:189-243).** Drive holds ONE file, overwritten in place. Auto-backup runs on launch, so the first v2.0.0 launch after upgrading almost certainly overwrote the user's v7 backup with a v8 one. That is how a downgrader ends up locked out. Strong hypothesis (not checked against his account): his Drive file is now v8.
- **Strong hypothesis (drift-2.21.0 migration.dart:7-32).** Drift's docs say `onUpgrade` runs for both upgrades and downgrades, passing from > to. The v8 migration only adds tables and one nullable column (database.dart:416-427). A v7 build opening a v8 file would skip every `from < N` block and ignore the extra tables and column. So the gate is probably unnecessary for v7 vs v8. Needs a device test with a v1.0.5 build. Differs from Android's SQLiteOpenHelper, which throws on downgrade.
- **Confirmed (backup_repo.dart:116-146).** Restore has no safety copy and no integrity check. It closes the DB, deletes the live file, renames the download into place. A truncated or corrupt download destroys local data. A failing migration after the swap has no rollback.
- **Confirmed (backup_repo.dart:57-77, drive_client.dart:21-62).** The format is a raw SQLite file, and the metadata lives in the Drive `description` string. Settings ride in that string. Neither is readable outside the app, and the format version is the drift schema version, which is an internal detail.
- **Confirmed (grep of lib/ and pubspec.yaml).** No local file export or import exists. `share_plus` is used only for group invites and person pages. No `file_picker` or SAF package.
- **Confirmed (git tags).** Old APKs cannot change. v1.0.x will always apply its own check to whatever it finds in Drive.

### What is possible for old versions vs future ones
- **Already-shipped v1.0.x and v2.0.0:** their restore code is frozen. They accept a Drive file only if its description says `schemaVersion <= 7` (v1.0.5) or `<= 8` (v2.0.0) and the file is a SQLite file. Nothing can be pushed to them.
- **The only lever is what the NEW app writes to Drive.** A new build can write a legacy-shaped file: the same SQLite format, with metadata `schemaVersion: 7`. That is only honest if the schema changes since v7 are additive. Today they are (v8 only added tables and a column), but it is a hack with a shelf life. Strong hypothesis that v1.0.5 then restores it cleanly; it must be tested with a v1.0.5 APK built from the tag.
- **Android will not install an APK with a lower versionCode over a higher one.** The user has to uninstall first (local data gone), install v1.0.5, then restore from Drive. So the Drive file must already be v7-compatible BEFORE he uninstalls. I did not fetch a source for this; it is standard Android package-manager behaviour.
- **Possible rescue for his current backup:** Drive keeps old revisions of binary files, typically 30 days (developers.google.com/drive/api/guides/manage-revisions). That page does not say whether this works inside `appDataFolder`. Guess: it does for the owning app. A new "restore older backup" would be able to list revisions.
- **Future versions:** can be made tolerant of any newer file (section 4).

## 3. How popular apps handled the same complaint

- **Signal Android.** Local backups embed the DB version. Restore throws when the backup is newer. Issue #9590: "Cannot restore backup from a newer version of Signal", log `DatabaseDowngradeException: Tried to import a backup with version 61 into a database with version 55` (https://github.com/signalapp/Signal-Android/issues/9590). Maintainer answer: staged rollouts gave different builds, and the workaround was installing the newer build. Issue #12810 repeats it in 2023, and a 2025 comment says downgrading from beta to stable "hits the same error" and no import path exists (https://github.com/signalapp/Signal-Android/issues/12810). This is the same dead end as ours. Signal's answer is "get the newer APK", which doesn't help someone who wants to go back.
- **Cashew (open-source Flutter + drift, jameskokoska).** Issue #1312: "runMigrationSteps was asked to downgrade from versions 49 to 48. Migration steps can only upgrade." The maintainer said to run the same app version on every platform (https://github.com/jameskokoska/Cashew/issues/1312). In #725 he said an older client "should be backwards compatible since the schema only has additions and no deletions", and later that sync "is no longer backwards compatible as of 6.2.2" (https://github.com/jameskokoska/Cashew/issues/725). Takeaway: additive-only schema is a real strategy, and it still broke. Cashew's README mentions Drive backup and CSV import but I found no documented SQLite or CSV export there.
- **Money Manager (Realbyte).** Help center describes device backup into /MoneyManager (or /Download from 4.6.0) and Drive backup (https://help.realbyteapps.com/hc/en-us/articles/360042747934-How-to-backup-and-restore-data). I saw this only as a search snippet; the page returned HTTP 403. I found no Reddit thread or review about "newer version" restore failures.
- **Monefy.** A blog post says restore works only from Monefy's own backup file, not from the CSV export (https://www.jibbyjames.com/post/lost-data-and-the-power-of-reverse-engineering/, search snippet only). So CSV export there is not a backup.
- **Wallet by BudgetBakers.** Export is CSV/XLS, a premium feature, and import has mandatory-field rules (https://support.budgetbakers.com/hc/en-us/articles/7151606064018-How-to-export-transactions-from-Wallet). I found no complaint about restoring across versions.
- **Bitwarden.** Offers .json, .csv, encrypted .json and .zip (https://bitwarden.com/help/export-your-data/). The page does not say the format is versioned. Third-party GitHub research claims newer clients emit a "V2" encrypted format, which I could not verify.
- **WhatsApp.** Only community guides (no official source) say old backups may not restore on newer apps and suggest installing an older APK first. Not a reliable reference.
- **Obsidian.** No official statement on format versioning found. The general point (notes are plain .md files, settings in a separate folder) is from third-party summaries only.
- **Not found:** 1Money and any Reddit or Play Store review text on this exact complaint. I will not invent them.

### Format comparison
| Format | Restores across versions | Human-readable | Fits this app |
|---|---|---|---|
| SQLite file (today) | Only if reader >= writer schema. Couples the backup to drift internals. | No | Fragile. Keep as legacy read and write path. |
| Versioned JSON | Yes, if the reader ignores unknown fields and defaults missing ones | Yes | Best canonical format. Ledger size is tiny. |
| CSV | Lossy (loan instalments, project payments, group splits don't flatten) | Yes | Offer as export only, not restore. |
| Zip bundle | Same as JSON, plus extra dependency | Partly | Not needed until attachments exist. |

## 4. Recommended solution

**Canonical format: one JSON file**, e.g. `xpense-backup-2026-12-12.json`, MIME `application/json`:
```json
{ "format": "xpense-backup", "formatVersion": 1, "minReaderVersion": 1,
  "createdAt": "…Z", "appVersion": "2.0.1", "schemaVersion": 8,
  "settings": {"currencyCode":"PKR","themeMode":"dark","displayName":"…","balanceHidden":false},
  "tables": { "categories":[{…}], "records":[{…}], "projects":[…], "project_payments":[…],
              "loan_payments":[…], "groups":[…], … } }
```
Rules:
- Rows are keyed by column NAME, never position. Money stays `int` minor units, dates are ISO-8601 UTC.
- Reader ignores unknown tables and unknown columns, and defaults missing columns (nullable or drift default). Never throw on those.
- Refuse ONLY if `minReaderVersion` > what the app supports. Bump that only for a truly breaking change, which should be about never. The message then offers "export a compatible file" instead of "update the app".
- Add `PendingOps` and `SyncState` handling as an owner decision. Recommendation: include the group cache tables (so the mirror invariant holds, plus `myMemberId`), include `PendingOps` (ops are idempotent and per-user guarded), drop `SyncState` so the next pull is a full pull.
- Import is a single drift transaction that replaces the contents. Before any replace, copy the live DB to `xpense-pre-restore.sqlite` and restore it on failure. Do NOT swap the live file.

**Legacy SQLite files** (from Drive today, or from v1.0.x/2.0.0): sniff the header `SQLite format 3\0`. Open the file read-only with the `sqlite3` package, read each table through `PRAGMA table_info` intersected with the current columns, and feed rows into the same import path. That makes even a newer SQLite file readable (extra columns ignored).

**Local export/import (SAF, no storage permission needed):** Android's `ACTION_CREATE_DOCUMENT` and `ACTION_OPEN_DOCUMENT` need no system permission (https://developer.android.com/training/data-storage/shared/documents-files).
- `file_picker` 13.6.1 (pub.dev, published 2026-12-09, Dart >=3.11, project is ^3.11.5): `saveFile(bytes: …)` for export and `pickFiles` for import. Version 13 moved `androidSafOptions` to `androidOptions`. Simplest option. I would use this.
- Alternatives seen: `saf_util` 3.3.0 / `saf_stream` 4.1.0 (need Dart ^3.12, so not usable on this SDK today), `saf` 2.1.2, `flutter_file_dialog` 3.3.6 (^3.12 too, so not usable).
- `share_plus` is already in; add a "Share" path so a user can send the file to Drive, email or chat. Note the repo pins ^12.0.2; 13.3.1 exists but no need to bump.
- No zip package needed. `dart:io` has gzip if size ever matters.
- Also add "Export CSV" of records for spreadsheets (one-way, labelled "not a backup").

**Drive:**
- Upload the JSON as `xpense-backup.json` in appDataFolder. Keep the previous one as `xpense-backup.prev.json` (rotate), so a single overwrite can never destroy the only good copy again. This is the direct fix for how the user lost his v7 backup.
- Put a minimal description (`formatVersion`, `createdAt`, `appVersion`, `recordCount`). Settings go inside the file, not in the description string.
- **Legacy mirror (decision for owner):** keep writing the old `xpense-backup.sqlite` with metadata `schemaVersion: 7`, for two or three releases. This is the only way a downgraded 1.0.x install can restore. It is honest only while schema changes are additive. Add a test that fails if a migration drops or renames a column. Tell me if you would rather not carry this.
- Restore lists both files and prefers JSON. Add "Restore previous backup".

**Schema discipline going forward:** additive-only drift migrations (matches the Cashew lesson), and any change that isn't additive bumps `minReaderVersion`.

**Files to change:**
- `lib/features/backup/data/backup_repo.dart`: remove the schemaTooNew gate (lines 109-114), add `exportToBytes()` and `importFromBytes()`, add the pre-restore safety copy.
- New `lib/features/backup/data/backup_format.dart` (pure encode/decode plus `BackupFormatException`), and `backup_local.dart` for pickers.
- `lib/data/database.dart`: generic `dumpTables()` and `replaceAllFromDump()` using `allTables`. No schema change, so schemaVersion stays 8.
- `drive_client.dart`: second file name, rotation, minimal metadata.
- `backup_page.dart`: Export, Import, Share, "Restore previous"; change messages. Use the island, no SnackBars, `confirmDestructive` before replace, tokens only.
- `pubspec.yaml`: add `file_picker`.
- Docs: CLAUDE.md Backup section, CHANGELOG, `docs/decisions.md` (why JSON), `docs/privacy-policy.md` and `docs/play-data-safety.md` (a user-chosen file export is local, probably no change, but confirm).

## 5. "Solved when"
1. Restoring a backup whose `schemaVersion` is greater than the installed app no longer returns an error. Unknown tables and columns are ignored, and a test proves it.
2. Round trip: export, wipe, import gives an identical dataset (records, loans plus instalments, projects plus payments, groups, settings), and the project-payment, group-mirror invariants still hold.
3. Import accepts: a JSON file, a v2.0.0 Drive `.sqlite`, and a v7 `.sqlite` (fixtures in test/).
4. A JSON with an extra table, an extra column and a missing nullable column imports without error.
5. A corrupt or truncated file leaves the existing data untouched (safety copy test).
6. A file with `minReaderVersion` above the app's shows an actionable message, not "update the app" alone.
7. Local export writes via the system picker with no storage permission in the manifest; import reads from it; share sheet works.
8. Drive keeps the previous backup after a new upload.
9. On a device: with the legacy mirror, a v1.0.5 APK built from tag `v1.0.5` restores a file written by the new build.
10. `flutter analyze` and `flutter test` pass, and `migration_v8_test` is unchanged.

## 6. Work split
**MANUAL (owner):**
- Decide: legacy SQLite mirror in Drive or not; whether to include PendingOps; JSON vs a password-encrypted option.
- Tell the affected user (and anyone else on 1.0.x) the real situation: he must wait for the fix release, and old APKs cannot be patched.
- Device tests: build/install v1.0.5 from the tag on a spare phone or emulator, run the downgrade restore, check Drive revisions on his own account if you want to rescue the v7 copy.
- Play Console: ship the new version, update the Data safety form if you decide export counts as a change.
- No Google Cloud, Supabase or dashboard change is needed (Drive scope is already appData).

**AUTONOMOUS (Claude, repo/CLI):**
- Format codec, DB dump/replace, Drive rotation, UI, file_picker wiring, tests and fixtures (generate a v7 and a v8 SQLite fixture), docs and changelog.
- Build v1.0.5 from the tag on the emulator for the downgrade test.

## 7. Effort, risks, pushback
**Effort: M** (about 2-3 days). Codec and import path are the bulk. Local file UI is S. Legacy mirror plus the v1.0.5 test is S-M.

**Risks:**
- Generic import must preserve drift types: DateTime stored as epoch seconds and bool as 0/1. Round-trip tests catch this.
- Replacing data via a transaction on a live DB fires every stream. Invalidate providers as today.
- The legacy mirror lies about `schemaVersion`. It is safe only for additive schemas.
- Restoring `PendingOps` from an old backup can re-send stale ops (idempotent, per-user guarded per CLAUDE.md).
- file_picker 13 is a recent major version. Re-check its Android `saveFile` behaviour on the real device.

**Pushback:**
- "Works on ANY version" cannot be literally true. Shipped APKs can't change. I'd promise: any version from this release onward restores any file from any other, and downgrade to 1.0.x works only through the legacy mirror.
- Don't build CSV import, zip, or encryption now. They add surface without fixing the complaint. Encryption can come later via `minReaderVersion` and a new `encryption` field.
- The user's current v8 Drive file may be fine to restore into v1.0.5 even today if it just skipped the check, but it can't skip it. Nothing helps him before the new release except Drive revisions (unverified).
