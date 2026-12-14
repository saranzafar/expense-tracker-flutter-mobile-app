# Decisions and deferred work

The v1.1.0 groups work was planned in ten phases. All ten shipped, and the
phase plans were removed (git history keeps them). This file keeps what the
code does not explain by itself. Design detail for groups is in
[the group splitting spec](superpowers/specs/2026-11-08-group-splitting-design.md).
The 2026-12 rows record the 2.0 redesign and the 2.1 release.

## Decision log

| Date | Decision | Why |
| --- | --- | --- |
| 2026-11-08 | Your ledger records **your share only** of a group expense | Charts show what you actually consumed. What others owe you is a group balance, not spending. |
| 2026-11-08 | **Placeholder members** are allowed and can be claimed later | Friends who haven't installed the app can still be split with. This is how Splid and Tricount work. |
| 2026-11-08 | Sign-in **only unlocks Groups** (Drive's one-time permission can now ride on the Google sign-in, see 2026-12) | The app stays offline-first. Existing users are never forced to make an account. |
| 2026-11-08 | Email sign-in uses a **6-digit code**, not a magic link or a password | No deep-link plumbing, and no password-reset flow. |
| 2026-11-08 | **Hand-built outbox sync**, not PowerSync or Brick | Group data is small and mostly appended. There is one drift schema already. PowerSync's Drift adapter was beta and Brick looked stale. |
| 2026-11-08 | One `google_sign_in` v7 integration serves both Supabase and Drive backup | v7 is required for Supabase's native flow and changes the backup sign-in API anyway. |
| 2026-11-08 | Shares are **stored as amounts**, not as a rule | Changing a rule must never rewrite history. |
| 2026-11-08 | Group settlements are **not** ledger records | Same reasoning as loan instalments: it is your own money moving, not income or spending. |
| 2026-11-08 | Cash balance subtracts the net group position | Without it, paying a 1000 bill would only drop the balance by your share. |
| 2026-11-08 | Rounding: floor, then the remainder goes to members in sorted id order | Deterministic across devices. Letting the payer absorb it, or random, is not. |
| 2026-11-08 | Simplify debts is opt-in, per group | It can create payments between people who never dealt with each other. |
| 2026-11-08 | Nav bar is Home, Records, Groups, Loans, Projects. Settings moved to the avatar | Keeps the frosted nav bar at five items. Superseded in 2.0 by the four-tab dock below. |
| 2026-11-09 | `set_simplify_debts` added as its own migration | Simplify is stored on the group and synced like other group writes. |
| 2026-12 | The planned v1.0.6 cleanup release was never cut. Phases 1-3 (audit fixes, design-system pass, mascot removal) shipped inside v1.1.0 | They merged to the same branch before the groups work was ready. |
| 2026-12 | **2.0 colour (r3): monochrome plus two meanings.** Ink on neutral surfaces. Green (`positive`) only for money coming to you, red (`negative`) only for what you owe, overdue and destructive. Ordinary expenses are ink with a "−". Sync, toggles, links and selection are ink. The brand lime is only the dock "+" and the onboarding mark | A colour that decorates can no longer warn. Red on every expense made spending read as an alarm, and the old lime accent was ~1.4:1 as text on white and competed with "money in". `palette_contrast_test` locks the targets; `design_guard_test` keeps the lime, gradients and raw colours out of feature code. |
| 2026-12 | **2.1 colour (r4) reverses r3's monochrome: Graphite + mint (palette #10).** Neutrals, `positive` and `negative` are unchanged. A mint accent (`primary` #41DFAD / #49E4B3, `accentText` #006C50 / #41DFAD) now fills primary buttons, selected chips, toggles, progress and the dock "+", replacing the lime. Category glyphs get one of 8 hues from a stable hash of the name (no schema change; none is green), charts use a 5-step mint ramp, the hero card carries a faint mint tint. The Dynamic Island gets tones (mint saved, green income, soft violet info, soft amber offline, soft red error) on a tinted glyph disc; the pill stays dark. | The owner found r3 too grey and wanted colour that feels calm. Colour is no longer reserved for money, so the old "colour = meaning" rule is replaced by two rules that keep the alarm value: red is only owing, overdue and destructive, and the mint is only ever a fill or an `accentText` mark, never beside an amount without a "+" and an arrow (mint is 15° from the income green). Category hues are 25°+ from the red. `palette_contrast_test` locks every new pair in both themes; the island test locks each tone glyph at 3:1 or better on the pill. |
| 2026-12 | **The Dynamic Island is the only transient feedback.** Undo, saved, info and sync status all go to one pill at the top (`islandProvider`). No SnackBars. Errors the user must act on stay dialogs | Feedback was split between bottom SnackBars, which compete with the floating dock and the "+" tray, and an 8px sync dot that only Groups showed (offline showed nothing). One surface with priorities means a "Saved" never hides the offline state, and a lower-priority message is dropped rather than shown late as if it were new. |
| 2026-12 | **Four-tab dock: Home · Activity · (+) · Groups · Money.** Loans and Projects share Money behind a segment. Settings is pushed from Home's avatar. Tabs cross-fade; there is no tab swipe | The "+" needs the centre slot, which leaves room for four tabs. Loans and projects are both money still owed between you and someone, so they share a tab. Settings sits behind a visible avatar, which made the "Settings moved" banner unnecessary. Horizontal tab swipes fought row swipe actions and chart scrubs, and rebuilt the glass bar every scroll frame. `ShellTab.loans` / `projects` remain as deep-link destinations. |
| 2026-12 | **A person is a name.** The Person page joins loan counterparties and group members whose names match after trimming, collapsing inner spaces and lower-casing (`personKey`). Exact after that, no fuzzy matching, no person table | No schema change was allowed (v8 was frozen then) and there is no shared id between a typed counterparty and a group member. Fuzzy matching would silently merge different people's money. The cost: two different "Ali"s merge, and "Ali K" never matches "Ali Khan". |
| 2026-12 | **Settlements record no payment method.** The settle drawer has no Cash / Bank / Easypaisa / JazzCash chips | The brief put the method in the settlement note, but settlements have no note column locally or on the server, and there is still no column for it. Showing chips that are thrown away would imply something was recorded. See Deferred below. |
| 2026-12 | **The Supabase session is the only persisted sign-in; Google is a one-time Drive permission.** Supersedes "Sign-in only unlocks Groups, Drive separate". The Google sign-in step has an "Also back up to Google Drive" box, ticked by default | Two sign-ins read as "login not remembered", and `attemptLightweightAuthentication` is not silent on Android: it put the account chooser on every launch. The box is still an opt-in in the one place the user is already consenting. |
| 2026-12 | **Backup is a versioned JSON file, generic over `allTables`.** A file is refused only when `minReaderVersion` is above the reader's. `sync_state` is not backed up; `pending_ops` is | The SQLite file is the drift schema version, an internal detail, and a newer file used to be refused by older apps for a policy reason. "Update the app" strands someone going backwards. A stale cursor hides server changes; ops are idempotent by client id and guarded per user. |
| 2026-12 | **Drive rotates latest to previous only at 24 h age or when the app/schema version changed. The legacy `.sqlite` mirror stays, tagged schema 7** | Uploads follow every edit, so rotating each time would keep a two-minute-old "previous". The cross-version case is what cost a user their v7 backup. The mirror is the only way a downgraded v1.0.x or v2.0.0 can restore, and is honest only while schema changes are additive; a test guards that. |
| 2026-12 | **Schema v9 (recycle bin): the v8 freeze is lifted.** One additive table of snapshots, not soft-delete columns. Retention is 30 days. Group expenses and settlements are not binnable | No query needs an `isNull` filter and no deleted money can leak into the balance. Every mainstream bin keeps 7 to 30 days and rows cost bytes. Groups sync and the server has no undelete. |
| 2026-12 | **Feature toggles hide, never disable** | The balance keeps counting hidden loans, projects and groups, so hiding a feature cannot change a number the user relies on. |
| 2026-12 | **Filter state lives in `StateProvider`s and is not persisted. Loan status and person filter in Dart. Reports are one-shot snapshots. Report bars are ink** | A filter that survives a restart reads as missing data. `personKey` is Dart-side and the ledger is small. A report is a snapshot you export. No category colour token existed when reports were built. |
| 2026-12 | **The PDF is built in `core/` and splits mixed Urdu/English into script runs** | Layout constants are points, not dp, and would trip `design_guard_test`. dart_pdf shapes Arabic only in an RTL paragraph with the Arabic font first; Latin in that paragraph reverses. |
| 2026-12 | **A statement, not a receipt:** no "successful", no transaction id, always a light fixed-width card that ignores text scale; instalment notes are left out; captured offscreen in the root overlay | Fake payment-slip generators are a known fraud tool in Pakistan. A shared image must look the same on the recipient's phone. Notes are often private. The preview is scaled to fit the drawer, so capturing it would change the size with the screen. |
| 2026-12 | **Reminders are local notifications with inexact alarms; no Firebase, no `SCHEDULE_EXACT_ALARM` / `USE_EXACT_ALARM`.** `flutter_local_notifications` is pinned to 22.x. One daily reminder with 30 rotating lines. A rolling 14-day one-shot schedule, rebuilt on open, resume and data change. Notification buttons open the app rather than saving inline. The balance widget is opt-in and masked by Hide amounts | Nothing here needs a server, and Play limits exact alarms to alarm and calendar apps. 23.x needs AGP 9 (we are on 8.11.1). Repeated copy fades and many types get muted. A repeating alarm cannot skip a day you already logged. Inline save needs a background isolate and a second DB connection. A home screen is visible without unlocking. |
| 2026-12 | **The cat is pre-rendered frames, not real-time 3D.** 256 px atlas cells, 8 columns, at most 64 frames; 60 emotions are table rows over 11 clips plus modifiers. `CatPerch` uses a shared registry, not a provider. It is mounted in the shell, not `MaterialApp.builder`. Default on for installs, off in tests | `flutter_scene` needs a newer Flutter and is pre-1.0; a WebView or engine embed costs size and battery. Atlases cost one `drawAtlas` and stay inside 2048 px textures. 60 renders would be wasteful. Tiles built without a `ProviderScope` must keep working. Sheets and the island then cover it for free. Tests must not decode assets. |

## Deferred / not done

Each item was checked against the code on 2026-12-05.

- **Android App Links for invites.** Not built. `AndroidManifest.xml` has no
  `autoVerify` intent filter and there is no `assetlinks.json`. Invites work by
  code, QR and share text only.
- **Multi-currency conversion.** Not built. A group whose currency differs from
  the app currency gets no ledger mirror and is left out of the balance.
- **Photo receipts, recurring group expenses, comments, server push
  notifications.** None exist. (2.1 added shareable statements and local
  reminders, which are neither.)
- **Settlement payment method.** The 2.0 brief puts Cash / Bank / Easypaisa /
  JazzCash in the settlement note, but settlements have no note column (local
  or server) and there is still no column for it. The settle drawer offers no method
  chips until there is somewhere to store the choice, so the UI never implies a
  method was recorded.
- **iOS and other platforms.** Still unmaintained scaffolding.
- **Release rollout steps.** A week of Play internal testing and a Supabase log
  review were planned. Nothing in the repo shows they happened. There is no
  `v1.1.0` git tag yet (the latest is `v1.0.5`).
- **Custom SMTP, OAuth consent screen, Play Data safety form.** Documented in
  `SETUP.md` and `docs/play-data-safety.md`, but they are settings outside the
  repo. Confirm them before a public release.
- **Manual device checks** listed in the old plans (airplane-mode outbox replay,
  two-device QR join, upgrade from v1.0.5 with real data) cannot be verified from
  the repo. Treat them as unconfirmed.

## Secure storage is excluded from Auto Backup

A real phone (Android 11) logged "Could not decrypt key" from flutter_secure_storage on every launch. Cause (strong hypothesis): the app allows backup, so Auto Backup restored `FlutterSecureStorage.xml` after a reinstall, but the Keystore key that encrypted it was not restored. The backup rules now exclude `FlutterSecureStorage`, `FlutterSecureKeyStorage` and the configuration files, and `AccountsRepo` clears an unreadable `accounts.v1` instead of failing, so the remembered list rebuilds from the live session. The user loses at most the other remembered accounts, who must sign in again.
