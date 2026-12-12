# 2.1 notes: identity and data portability (stream R-A, R-B)

Branch `feat/2.1-identity`. Nothing in CHANGELOG.md, README.md or CLAUDE.md was edited; paste the text below.

## (a) CHANGELOG lines

### Added
- One sign-in for Groups and Drive. "Continue with Google" now has an "Also back up to Google Drive" box, ticked by default. One tap on Google signs in for Groups and asks Google once for Drive access. Untick it and Drive stays off.
- Backup file. Backup now has Export to a file, Share backup and Restore from a file. The file is JSON, opens in any version of the app from this one on, and uses the system file picker, so there is no storage permission.
- Restore a backup from any version. JSON files, v2.0.0 backups and v1.0.x (v7) backups all restore.
- Google Drive keeps the previous backup next to the newest one. The restore sheet offers "Use the previous one".
- A safety copy of your data is taken before every restore.
- Backup shows "Connected as <email>", or "Reconnect Google Drive" when Google no longer vouches for it.

### Changed
- Google no longer asks you to sign in when the app opens. The app remembers which Google account Drive runs as and only asks Google when you tap.
- Restoring a backup from a newer version is no longer refused. Unknown data is skipped and missing data gets defaults.
- Drive backup also keeps writing the old `xpense-backup.sqlite` file so v1.0.x and v2.0.0 can still restore it.

### Fixed
- The Google account chooser appearing on every launch.
- A crash path around the account chooser: every Google call now catches platform errors, cancel returns cleanly, and failures are logged.
- A corrupt or truncated backup can no longer wipe local data.
- A Drive upload can no longer overwrite the only good backup (the v2.0.0 launch overwrote users' v7 backups).

## (b) CLAUDE.md edits

**Intro, replace** "Signing in (Google or a 6-digit email code, via Supabase) only unlocks Groups; Drive backup has its own opt-in. Neither ever turns the other on." **with:**

> Signing in (Google or a 6-digit email code, via Supabase) unlocks Groups. The Supabase session is the app's only persisted identity. Drive backup is a separate permission the user grants once, either with the "Also back up to Google Drive" box on the Google sign-in step or with Connect on the Backup page. Neither turns the other on silently.

**Layout, add under `data/`:** `db_dump.dart  # generic table dump / replace over allTables (backup)`. **Under `features/backup/`:** `data/` now holds `backup_format.dart` (JSON codec), `backup_service.dart` (export/import, safety copy), `sqlite_source.dart` (legacy file reader), `backup_local.dart` (file picker + share), `drive_client.dart`, `google_auth.dart`, `backup_prefs.dart`, `backup_repo.dart`.

**Backup section, replace the `google_auth.dart` bullet and the "v7 on Android requires serverClientId" bullet text about silent sign-in with:**

> - `google_auth.dart` — `GoogleIdentity`, one `google_sign_in` **v7** layer. **Nothing Google runs at launch.** `attemptLightweightAuthentication` is not used anywhere: on Android it is not silent (it falls through to the account chooser), which put a Google prompt on every cold start. `test/no_launch_auth_test.dart` fails the build if it comes back or if main/app/shell call any interactive Google method. The account Drive runs as is remembered in `BackupPrefs.googleEmail` (SharedPreferences, three-place wired like every setting). `googleAuthProvider` is a `GoogleLink?` built from prefs alone; it never touches Google. `driveStatusProvider` is `off / connected / needsReconnect`. Drive tokens come from `authorizationClient.authorizationForScopes` at backup time with `promptIfNecessary: false`; when there is no usable grant the call flags "Reconnect" (`driveReconnectFlagProvider`) and throws `DriveAuthRequired`, never UI. Every Google call catches `GoogleSignInException` and `PlatformException`, logs, and turns cancel into null. `AccountRepo.signInWithGoogle(alsoDrive:)` does authenticate, then `authorizeScopes`, then `signInWithIdToken`; a refused or failed Drive grant never fails the Groups sign-in. A rebuild of `GoogleAuthNotifier` happens when prefs change, so read every `ref` you need before awaiting a prefs write (see `link()`).

**Backup section, replace the `drive_client.dart` and `backup_repo.dart` bullets with:**

> - `drive_client.dart` — three files in the Drive **appDataFolder**: `xpense-backup.json` (latest), `xpense-backup.prev.json` (previous) and the legacy `xpense-backup.sqlite` mirror. `shouldRotate` moves latest to previous when it is a day old or was written by a different app or schema version (rotating on every upload would make "previous" a two-minute-old copy). The first upload after v2.0.0 copies the old SQLite file to the previous slot before overwriting it. The mirror's metadata says `schemaVersion: 7` (`kLegacySchemaTag`) so v1.0.x and v2.0.0 accept it. That is honest only while schema changes are additive; `test/backup_drive_test.dart` fails if a migration drops or renames a column that exists in the v7 or v8 fixtures.
> - `backup_service.dart` / `db_dump.dart` / `backup_format.dart` — the portable format. **`formatVersion`, `minReaderVersion`, rows keyed by column name, dates and bools as the integers SQLite stores.** The dump is generic over `allTables`, so a new table (the 2.4 recycle bin) is carried with no code change; `sync_state` is the one exclusion (a stale pull cursor would hide changes, and dropping it makes the next pull a full one). Import accepts JSON, v8 `.sqlite` and v7 `.sqlite` (sniffed by the `SQLite format 3` header, read by column intersection). It refuses a file **only** when `minReaderVersion` is above `kReaderFormatVersion`; schema version is never compared. Order: parse, validate every row, write the safety copy (`xpense-pre-restore.sqlite` in the documents directory), then one transaction deletes and inserts. Any failure before or inside leaves the data as it was. Unknown tables and columns are ignored, absent nullable columns default, an absent required column with no default refuses the whole file. Restore is in place (no DB file swap) and ends with `markTablesUpdated` and `ref.invalidate(databaseProvider)`.
> - Local file: `backup_local.dart` uses `file_picker` (`saveFile`, `pickFiles`; Android's Storage Access Framework, **no storage permission**) and `share_plus`. The Backup page has Export, Share and Restore from a file, with `confirmDestructive` before a restore.

**Testing section, add:** `backup_portability_test` (round trip, tolerance, corrupt input, safety copy, v7/v8/newer SQLite, golden v1 JSON in `test/fixtures`), `backup_drive_test` (rotation against a fake Drive v3, legacy mirror tag, additive-schema guard), `google_identity_test` (fake `GoogleSignInPlatform`: cancel, PlatformException, silent vs interactive, zero lightweight calls at launch), `account_google_signin_test`, `no_launch_auth_test` (source scan), `backup_page_test`. Fakes live in `test/support/`.

**Conventions, add:** a backup carries every table automatically; if a table must not travel, add it to `kDumpExcludedTables` and say why.

## (c) docs/decisions.md rows

| Date | Decision | Why |
| --- | --- | --- |
| 2026-12-12 | The Supabase session is the only persisted sign-in. Google is a one-time Drive permission. Supersedes "Sign-in only unlocks Groups, Drive separate". | Two sign-ins read as "login not remembered". `attemptLightweightAuthentication` is not silent on Android and put the chooser on every launch. |
| 2026-12-12 | "Also back up to Google Drive" is ticked by default on Google sign-in. | The owner wants one sign-in to unlock both. It is still an opt-in box in the one place the user is already consenting, and never done without the box. |
| 2026-12-12 | Backup is a versioned JSON file, generic over `allTables`. | The SQLite file is the drift schema version, an internal detail, and a newer file was refused by older apps for a policy reason. JSON with unknown-field tolerance restores across versions. |
| 2026-12-12 | Refuse a file only when `minReaderVersion` is above the reader's. | "Update the app" strands someone who is going backwards. |
| 2026-12-12 | `sync_state` is not backed up; `pending_ops` is. | A stale cursor hides server changes. Ops are idempotent by client id and guarded per user. |
| 2026-12-12 | Rotate Drive's latest to previous only at 24 h age or when the app/schema version changed. | Uploads follow every edit; rotating each time would keep a two-minute-old "previous". The cross-version case is what cost a user his v7 backup. |
| 2026-12-12 | Keep the legacy `.sqlite` mirror, tagged schema 7. | The only way a downgraded v1.0.x or v2.0.0 can restore. Honest only while schema changes are additive; a test guards that. |

## (d) Privacy and Play data safety

- Nothing new is collected or sent. The Drive scope is the same appData scope as before. The only change is that it can now be requested at Google sign-in.
- `docs/privacy-policy.md`: add one sentence that Drive backup may be offered during Google sign-in and is optional, and that the app remembers the email address of the Google account used for Drive on the device (SharedPreferences, not sent anywhere).
- A user-chosen export file (or Share) leaves the device only where the user sends it. The file is **unencrypted** and contains the whole ledger, group member names and the outbox. Say so in the policy or in the share text. Encryption can come later through `minReaderVersion` and a new `encryption` field.
- `docs/play-data-safety.md`: no change to categories. Optional: note "user-initiated file export".
- `file_picker` adds only a `<queries>` intent to the merged manifest (checked in its `AndroidManifest.xml`). No storage permission. Confirm in the built APK's merged manifest.

## (e) Manual steps for the owner

1. Google Cloud: set the OAuth consent screen to **In production**. In Testing mode, consent expires after 7 days and looks exactly like "login does not persist" for Drive.
2. Get the crash stack trace for the account-chooser crash (adb logcat or Play vitals), with the device model, Android version and number of Google accounts. I could not reproduce it from the code and have not claimed a fix; this change only makes the Dart side unable to crash on it and removes the launch-time call.
3. Device test (not done here, no emulator): release APK, obfuscated, on a phone with two or more Google accounts, Android 13, 14, 15: kill and reopen with Drive connected, expect no Google UI; sign in with Google with the box ticked and expect Groups and Drive both on after one flow (two Google sheets, not one: identity, then Drive consent); revoke the app in the Google account page and expect "Reconnect Google Drive" after the next backup attempt.
4. **Spike to confirm on a multi-account phone:** `authorizationForScopes` is called on the plugin instance, so it carries no account. The research flagged that it may pick or ask for the wrong account. If it does, the fallback is to keep the account from the interactive sign-in in memory, or use Play services `silentSignIn` with the stored email. The stored `googleEmail` is ready for either.
5. Build v1.0.5 and v2.0.0 from their tags, install, and restore a Drive file written by this build, to prove the legacy mirror (the one solved-when item that needs a device). Android will not install an older versionCode over a newer one, so uninstall first. The backup must already exist in Drive from this build before uninstalling.
6. Check `flutter build apk --release` still builds with `file_picker` 11.0.3 (Gradle and AGP were not touched; I only ran analyze and tests). The latest published file_picker (13.x) needs a newer Dart than the pinned toolchain resolves, so `^11.0.3` is what resolved.
7. Tell affected v1.0.x users: they must wait for a release with this build, and the Drive file must be written by it before they uninstall.

## (f) Not done, and why

- No UI for "undo last restore". The safety copy is written to `<documents>/xpense-pre-restore.sqlite` and is a normal SQLite backup this app can import, but nothing in the app points at it. Worth a row in Backup if wanted.
- The onboarding Google button does not offer the Drive box (it has no room for a consent step); Drive is one tap on the Backup page.
- Groups sign-out does not disconnect Drive. Unchanged: they are separate, and disconnect lives on the Backup page.
- Item 3 root cause is not proven. See manual step 2.
- Rescuing a user's already-overwritten v7 Drive backup through Drive revisions was not built (unverified inside appDataFolder).
- CSV export, encryption and zip bundles: pushed back by the research, not built.
- No `googleEmail` migration for users who had Drive on before 2.1: they see "Reconnect Google Drive" once, one tap, by design.
- The legacy mirror doubles the upload size. Still small at ledger scale.
- Existing tests changed: `test/sign_in_drawer_test.dart` and `test/visual/render_screens_test.dart` fakes gained the new optional parameters of `signInWithGoogle` (a fake that implements `AccountRepo` must match the signature); the onSignedIn callback and island subtitle ("Groups unlocked · Drive connected") are new, the default subtitle is unchanged. No design-guard or contrast test was touched.

## Merge notes (shared files touched)

`pubspec.yaml` and `pubspec.lock` (file_picker, sqlite3, dev: google_sign_in_platform_interface); `lib/shell/home_shell.dart` (one listener type, one import removed); `lib/features/settings/ui/settings_page.dart` (`_BackupSection` only); `lib/core/icons.dart` (three icons); `lib/main.dart`, `database.dart` and the manifest are untouched. The Trash table in schema v9 needs nothing from this stream, but `test/backup_portability_test.dart` has "every table of the schema is in the dump automatically" and the golden v1 file should still import after v9 (the recycle bin comes back empty).
