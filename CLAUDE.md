# CLAUDE.md

Working guide for this repository. Read this before changing code.

## What this is

**Xpense Tracker** — an offline-first personal finance app for Android. Records
(expense / income / loan given / loan taken), loans, projects with payment
timelines, an optional Google Drive backup, and optional shared Groups.
Everything personal works with no account and no network. Signing in (Google
or a 6-digit email code, via Supabase) unlocks Groups. The Supabase session is
the app's only persisted identity. Drive backup is a separate permission the
user grants once, with the "Also back up to Google Drive" box on the Google
sign-in step or with Connect on the Backup page. Neither turns the other on
silently.

- Dart package name: `xpense_traker` (typo is intentional at this point — it is
  baked into the Android `applicationId` `com.example.xpense_traker`, which is
  the install identity of every shipped release and the package name registered
  on the OAuth clients. **Do not rename it.**)
- Version lives in `pubspec.yaml` (`version: 2.1.0+9`). The UI never hardcodes
  it — `appVersionProvider` reads it via `package_info_plus` at runtime.
- **Signing identity changed at v1.0.3.** The original release keystore was lost
  in a laptop migration, so v1.0.3 onward is signed with a new key and cannot
  install over v1.0.2 — users had to uninstall and restore from backup. Don't
  let it happen a third time: the keystore, its passwords and the OAuth
  fingerprints are the app's identity, not build artifacts. See
  [SETUP.md § 4](SETUP.md).
- Android is the only shipping platform. iOS/macOS/Linux/Windows/web scaffolding
  exists from `flutter create` but is unmaintained (launcher icons and native
  splash are generated for Android only).

## Commands

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # after ANY drift schema change
flutter run                                                # debug on a connected device
flutter analyze
flutter test
tool/ui_tour.sh <out-dir> [--seed] [--sign-in]   # screenshot tour on a running emulator (light, dark, 1.3x text);
                                                 # finds taps by visible label, logs and skips missing ones
tool/build_release.sh [env/prod.json]   # guarded release build: refuses if SUPABASE_URL, SUPABASE_ANON_KEY
                                         # or GOOGLE_SERVER_CLIENT_ID is empty, then runs flutter build apk
                                         # --release --split-per-abi --obfuscate --dart-define-from-file=...
```

Release signing, Google Cloud OAuth setup, and the release checklist live in
[SETUP.md](SETUP.md).

## Layout

```text
lib/
  main.dart          # reads persisted settings, then overrides providers with prefilled values
  app.dart           # MaterialApp + _RootGate (onboarding vs HomeShell); mounts IslandHost above the navigator
  shell/home_shell.dart   # dock (Home · Activity · + · Groups · Money), cross-fading lazily built tabs,
                          # "+" tray, island sync status, drain and auto-backup triggers
  core/              # cross-feature primitives, no feature imports
    theme.dart       # AppColors / AppRadii / AppSpacing / AppTextStyles / AppPalette + context extension
    motion.dart      # AppMotion tokens, AppSprings, SpringCurve, FadeIn, XSwitcher, PressScale
                     # (AnimatedMoney is still defined but unused: use RollingMoney)
    due_order.dart   # DueTier, dueTierOf, sortByDue (shared by Up next, Loans, Projects)
    report_model.dart · report_pdf.dart   # ReportModel (plain data, isolate-safe) and the pdf builder
    category_hues.dart    # category name → one of 8 hues (FNV-1a)
    glass.dart       # GlassTuning, GlassSurface, GlassAppBar, LiquidGlassProgram
    routes.dart · hero.dart · icons.dart · haptics.dart   # AppRoute, HeroScope, AppIconSize, haptics
    currency.dart    # CurrencyOption, kCurrencies (10), formatMoney, parseMoneyMinor
    money_input.dart # keyboard, formatters and validator for every amount field
    split.dart       # split-expense math
    balances.dart    # group balance / settle-up math
    date_range.dart  # sealed DateRangeFilter (rolling / calendar year / custom)
    formatters.dart  # shared DateFormat instances
    chart_data.dart  # ChartPeriod, ChartPoint
    search_text.dart · category_icons.dart · debounce.dart · env.dart
    widgets/         # RollingMoney, MoneyText, SlidingSegment + DirectionalSwitcher, HoldToConfirm,
                     # SwipeActionRow, ProgressRail, IconBadge, TapTarget
  data/
    database.dart    # drift tables, migrations, all queries  ← the single source of truth
    database.g.dart  # GENERATED — never edit by hand
    db_dump.dart     # generic table dump / replace over allTables (backup)
    recycle_bin.dart # Trash snapshots, restoreFromBin, purgeExpiredBin
    features.dart    # feature toggles (FeatureFlags, featuresProvider, featureAvailabilityProvider)
    filters.dart · filter_providers.dart   # per-tab filter models and pure apply functions
    providers.dart   # the core Riverpod providers that read the DB (records, loans, projects, stats, charts)
    insights.dart · up_next.dart · people.dart   # derived screen data: Insights, Home "Up next", Person page
    activity_filter.dart    # one-shot "open Activity pre-filtered" request
    screen_common.dart      # clockProvider, MoneyDirection, dayOf, personKey, combineAsync
    settings_repo.dart      # SharedPreferences-backed theme/currency/name/balance-hidden
    onboarding_repo.dart
    dev_seed.dart    # demo data behind Settings → Developer → Load demo data (debug builds only)
  features/          # about · account · backup · cat · groups · home · insights · loans · money
                     # · notifications · onboarding · people · projects · records · reports
                     # · search · settings · shared
  features/<feature>/ui/…   # one folder per feature; `data/` subfolder where it exists
                            # (account, backup, cat, groups, home, money, notifications, projects,
                            # records, reports, search)
  features/backup/data/     # backup_format · backup_service · sqlite_source · backup_local (file picker
                            # + share) · drive_client · google_auth · backup_prefs · backup_repo
  features/cat/             # data/ (CatBrain, emotion table, manifest, world + path planner, actor, prefs,
                            # assets) and ui/ (CatLayer, CatPerch, CatScrollGate, Settings row)
  features/money/           # the Money tab: Loans and Projects boards (from features/loans, features/projects)
  features/shared/          # widgets reused across features: LargeTitleScaffold, GroupedSection,
                            # AppListRow, CategoryGlyph, MonogramAvatar, StatTile, EmptyState, AppSheet,
                            # AppRollingMoney / AppMoneyText (money.dart), family_drawer.dart,
                            # filters/ (showFilterDrawer), receipt/ (statement card, data, text, capture, share)
  features/shared/island/   # DynamicIsland, IslandHost, IslandController (islandProvider), IslandState
supabase/            # migrations and the delete-account Edge Function
tool/                # build_release.sh · ui_tour.sh (+ ui_tour.py, its uiautomator driver)
                     # · cat/ (render_cat.js, cat_rig.js, cat_clips.js, cat_page.js)
assets/cat/          # manifest.json + light/ dark/ WebP atlases (generated by tool/cat)
shaders/             # liquid_glass.frag
```

Import direction: `features → data → core`. `core/` must not import from
`features/` or `data/`.

## State management

Riverpod 2, **hand-written providers only**. `riverpod_annotation` /
`riverpod_generator` / `custom_lint` are in `pubspec.yaml` but no `@riverpod`
annotation is used anywhere — the only generated file is `database.g.dart`
(drift). Don't introduce codegen for providers without converting the whole file.

- DB-backed reads are `StreamProvider` / `StreamProvider.family` over drift
  `.watch()` queries, so the UI updates the moment a row changes.
- Family arguments are value classes with hand-written `==`/`hashCode`
  (`RecordsQuery`, `RecordsTotalsQuery`, `LoansQuery`, `ChartDateRange`,
  `InsightsQuery`, `RecordSearchQuery`, `GroupExpensesQuery`).
  `InsightsQuery` snaps its anchor date to the period start in the
  constructor, so any day of the same week / month / year is one key.
  **If you add a field, update both operators** or the family will leak a new
  provider per rebuild.
- **Collection fields in a key need element-wise equality and a canonical
  order.** `categoryIds` is a `List<String>`, compared with `listEquals` and
  hashed with `Object.hashAll` — Dart's `List ==` is identity, so two equal
  selections built on different rebuilds would be unequal keys. The UI holds a
  `Set` and passes it through `categoryKey()`, which sorts: a `Set` iterates in
  insertion order, so Food-then-Fuel and Fuel-then-Food are the same filter but
  would otherwise be two keys, two cached streams and an `AsyncLoading` flash on
  reorder. Locked by `test/category_filter_test.dart`.
- Settings notifiers (`themeModeProvider`, `currencyProvider`,
  `displayNameProvider`, `balanceHiddenProvider`, `backupPrefsProvider`, `catEnabledProvider` with `catSeedProvider` / `catAbsenceHoursProvider`, the reminder prefs) declare
  a throwaway default in `build()` and are overridden in `main.dart` with values
  already read from disk — that's why there's no loading flash on launch. A new
  persisted setting must be wired in **three** places: the repo, the notifier,
  and the `overrides:` list in `main.dart`.
- **One-shot cross-screen requests** are small notifiers that a screen
  `ref.watch`es and consumes once: `pendingSearchProvider` (global search →
  Activity / Money), `activityFilterProvider` (Home tiles and Insights rows →
  Activity pre-filtered), `moneySectionProvider` (which half of Money shows,
  so `goToTab(ShellTab.loans / projects)` lands right), and
  `shellReselectProvider` (re-tap a dock tab → scroll to top). Switch tabs
  with `shellNavProvider.notifier.goToTab`.
- **Feature toggles (`lib/data/features.dart`).** `featuresProvider` (`FeatureFlags`: groups, split, loans, projects, insights; stored as `feature_<name>` bools, default on, wired in the repo, the notifier and `main.dart`, and in the backup settings JSON under `features`) is the user's choice. `featureAvailabilityProvider` is what the app reads: Groups also needs Supabase in the build; Split is effective only while Groups is (its stored choice survives). Toggles hide surfaces only: data is never deleted and `watchStats` / `availableBalance` keep counting hidden loans, projects and groups. Gated: dock tabs (`shellTabsProvider`; Money goes when both Loans and Projects are off), the "+" tray, the Groups badge, Up next, Home tiles and the donut, global search sections, Money (one half = no segment), the record form (no Lent/Borrowed for new records, no Split step), Settings → Features. `ShellNavController` keeps the user on the same tab when the list changes (Home when theirs is gone). The cat and the reminder prefs are separate settings, not `FeatureFlags`.
- Screen providers that need "today" read `clockProvider`
  (`data/screen_common.dart`), never `DateTime.now()`, so tests can pin the
  date.

## Data model (drift, `schemaVersion = 9`)

| Table | Notes |
| --- | --- |
| `Records` | The ledger. `type` ∈ `expense · income · loanGiven · loanTaken`. Money is `amountMinor` (**integer minor units — never doubles**). Loan rows carry `counterparty`, `expectedReturnAt`, `returned`, `returnedAt`. |
| `Categories` | One shared pool used by records *and* projects. Deleting a category nulls out references instead of cascading. |
| `Projects` | Name, description, category, `totalAmountMinor`, start/end dates, and `completedAt`. **Completion is an explicit user mark, never derived from payments** — a project can be delivered while money is owed, and fully paid while work continues. `null` = ongoing. |
| `ProjectPayments` | Timeline entries for a project. |
| `Groups` · `GroupMembers` · `GroupExpenses` · `ExpenseShares` · `Settlements` | Local copy of the Supabase group rows (`supabase/migrations`). Server ids/columns; `updatedAt` is the server stamp once synced. `Groups.myMemberId` is **local-only** (never overwritten by a pull) so the balance survives sign-out and account switches. Expenses/settlements are soft-deleted (`deletedAt` tombstones). Shares are always replaced as a whole set. |
| `PendingOps` | The outbox: one row per queued RPC (`kind`, `payloadJson` = the RPC's named params, `entityId`, `groupId`, `userId`, `attempts`, `lastError`). `lastError` is set **only** on a permanent rejection (the op is parked, not retried). |
| `SyncState` | `groupId → lastPulledAt` pull cursor. |
| `Trash` | The recycle bin (v9). One JSON snapshot per deleted thing: `id`, `kind` (`record · loan · project · projectPayment · loanPayment · category`), `title`, `amountMinor` (nullable), `deletedAt`, `payloadJson`. The live tables never hold a deleted row, so every balance, search, chart and invariant is unchanged. |
| `LoanPayments` | Instalments against a loan (`loanId` → `Records.id`). Works both directions: money coming back on what you lent, money you pay off on what you borrowed. |

**Loan instalments are NOT mirrored into `Records`** — the one place they
deliberately differ from project payments. A project payment is new income
entering your finances, so it needs a record. A loan repayment is your own money
returning: minting an income record would inflate lifetime income *and*
double-count against the balance, since the principal is already carried in
`outstanding*`. Instalments move the outstanding number instead.

**Outstanding is `principal − repaid`, clamped at zero**, computed in
`watchStats`. `returned` is still a real flag, not a derivation: `addLoanPayment`
auto-settles a loan when repayments cover it and `deleteLoanPayment` re-opens it,
but `markLoanReturned` can settle early (you forgave the rest) and that is never
overridden. A settled loan is not outstanding at any amount.

`watchStats` therefore combines **three** streams (records + repaid totals + group positions). A
records-only watch leaves the dashboard stale after an instalment.

**`availableBalance` adds borrowed money and subtracts lent money** (and, since v8, subtracts the net group position, see below). Cash you
borrowed is in your pocket; the debt is real but it is not a reduction in
spendable cash. It used to subtract borrowed money, which double-counted it —
harmless while the number could only move once, obviously wrong the moment
repayments could move it downward.

**The group expense ↔ share record invariant (v8).** Every non-deleted
`GroupExpenses` row with a share for **my** member id where `owedMinor > 0` has
exactly one `Records` row of type `expense` whose `groupExpenseId` points back
at it. Its amount is my share; `occurredAt` and `description` are the
expense's; the category is resolved from `categoryName` by case-insensitive name
against local `Categories` (the category is local-only: an existing mirror keeps
its category, and `saveGroupExpense(localCategoryId:)` overrides). Paths, all in
`database.dart` and all one transaction: `applyGroupExpense` (local saves *and*
sync pulls), `applyGroupExpenseDeleted`, `saveGroupExpense`,
`deleteGroupExpense`. Unlike project payments this is **one-directional**:
`deleteRecord` on a mirror and `upsertRecord` changing its amount/date/type/
description throw `GroupMirrorLockedException` (UI: "Open in group" / "Edit in
group"); category-only edits pass. Leaving a group keeps the mirrors. "Me" is
`Groups.myMemberId`, set from `GroupMembers.userId == currentUserId` on
create/join/pull. Locked by `test/group_mirror_test.dart`.

**The mirror is single-currency.** The ledger has one currency, so a group whose
`currency` differs from the app currency gets **no** mirror (and loses an
existing one on the next apply): its amounts would otherwise be summed into a
ledger in another currency. `applyGroupExpense` / `saveGroupExpense` take
`appCurrencyCode`; `GroupSyncService` is given an `appCurrency` callback (from
`currencyProvider`, read at call time) for pulls, and the form passes the code
for local saves. `null` skips the check (tests only). The split form therefore
offers only groups in the app currency. Switching the app currency does not
re-evaluate existing mirrors until the expense is next applied.

**The outbox is per-user.** `PendingOps.userId` is stamped at enqueue time
(`AppDatabase.opUserId`, bound by `GroupSyncService`'s constructor;
`createGroupLocal` uses its `ownerUserId`). `drain` sends only
`sendableOpsFor(signedInUser)`; another account's ops, and ops with no user,
stay parked and are never sent under the wrong identity. Locked by
`test/group_currency_and_user_test.dart`.

**Amounts are parsed by `parseMoneyMinor`, never `int.parse * 100`.** Every
amount field uses `core/money_input.dart` (`moneyKeyboard`,
`moneyInputFormatters`, `moneyValidator`, `minorToInputText`). Fraction digits
are limited by `CurrencyOption.decimals` (PKR and JPY: none).

**Splitting an expense.** Add and edit go through `openRecordForm`
(`features/records/ui/record_form_page.dart`), a two-step `FamilyDrawer`:
step 1 is type, keypad amount (`amount_keypad.dart`, `applyKeypadKey` →
`parseMoneyMinor`), category and loan fields; "Split…" grows it to step 2
(`split_section.dart`), offered for new expenses when signed in with at
least one group in the app currency. Step 2 embeds `SplitEditor` from
`features/groups/ui/split_editor_sheet.dart`. It saves through
`saveGroupExpense` and then drains. A mirrored record opens the same drawer
in group mode (whole-bill amount in the group's currency, payer, split,
"Delete for everyone"); a personal record cannot be converted into a split.
The "+" tray's Split starts on step 2 (`startWithSplit`). The split math is
`core/split.dart`. Group expenses I am not part of have no mirror, so they
are edited from the group's expense drawer (`openGroupExpenseEditor` in
`features/groups/ui/expense_drawer.dart`), which builds the same form from
the expense id.

**Settling up** is `showSettleUpDrawer` (`features/groups/ui/settle_up_sheet.dart`):
who pays whom from the suggested transfers, then the amount and a
`HoldToConfirm`, then `recordSettlement`. **No payment method is stored.**
Settlements have no note or method column, locally or on the server, and
there is nowhere to store it, so the drawer shows no method chips rather than
imply something was recorded (see `docs/decisions.md`).

**Statements and sharing (`features/shared/receipt/`).** Loan detail, project detail and each instalment row open `showReceiptPreview`, a FamilyDrawer with the statement card, a note that real amounts are shown even when "Hide amounts" is on, and Share image / Share text. `ReceiptData.loan` / `ReceiptData.project` (pure, `receipt_data.dart`) own all the arithmetic; `receiptText` and `ReceiptCard` only render it, so image and text cannot disagree. Passing `focusPaymentId` cuts the statement at that instalment. Remaining uses `loanOutstanding`. The card is always `AppPalette.of(Brightness.light)` at a fixed `kReceiptWidth` (360) and ignores the user's text scale; the accent rule and mark read `palette.brand`. The image is rendered offscreen in the root overlay (`captureReceiptPng`) at pixelRatio 3, written to the temp dir as `statement-<ref>.png`, and shared with `receiptText` as the caption. **Wording rule: never "successful", never a transaction id** (fake payment slips are a known fraud tool). The reference is 8 characters of the row's uuid. The loan's description is included; instalment notes never are. Names take their own direction via `Bidi.detectRtlDirectionality`; amounts sit under an LTR `Directionality`. Locked by `test/receipt_test.dart` and `test/receipt_card_test.dart`.

**Group money is not in the ledger twice.** Settlements are *not* `Records`
(same reason as loan instalments). `watchStats` has a third stream, the group
position per group (`watchGroupPositions`): `Σ expenses I paid − Σ my shares +
Σ settlements I paid − Σ settlements paid to me`, only for groups whose currency
equals the app currency (no FX; other-currency groups are left out). The
dashboard stat is `availableBalance = income − expense − loanGiven +
loanTaken − (groupOwedToYou − groupYouOwe)`. Locked by
`test/group_balance_test.dart`. Note the mirror itself is still an app-currency
expense even for a foreign-currency group.

**Sync (`features/groups/data/group_sync.dart`).** Writes are local-first:
`createGroupLocal`, `addPlaceholder`, `claimPlaceholder`, `saveGroupExpense`,
`deleteGroupExpense`, `recordSettlement`, `deleteSettlement`, `leaveGroup` each
apply locally and enqueue a `PendingOps` row in the same transaction;
`home_shell.dart` drains when the pending count grows, on launch, resume,
reconnect and sign-in. `joinGroup`/`regenerateJoinCode` are online-only and live
on `GroupSyncService`. Rules:

- `drain` sends in `id` order. **Transient** failure (network, 5xx, `PT429`,
  `28000`): stop, `attempts++`, exponential backoff (forced triggers ignore it).
  **Permanent** (`22023`, `42501`, `23505`, `23503`, `PT409`, bare 4xx): park
  with `lastError`, keep the local row, continue with later ops. A refused
  `leaveGroup`/`claimPlaceholder` triggers a full re-pull to undo the optimistic
  local change.
- `pull` fetches rows with `updated_at > cursor − 5s` (`clock_timestamp()`
  commits can land behind a cursor), applies them server-wins, **skips any
  entity that still has a queued op**, then advances the cursor. Tombstones are
  stored, never resurrected. Pulls are idempotent.
- Realtime (`openGroup` / `groupRealtimeProvider`) only triggers a debounced
  pull; the payload is ignored.
- Everything is a no-op when signed out or Supabase is not configured; cached
  groups stay readable. Ops queued under one account replay under whichever is
  signed in, and fail permanently (`42501`) if it is the wrong one.
- Every RPC is idempotent by client id, so a restored backup replaying stale
  `PendingOps` is safe. A v8 backup carries the group cache and re-syncs
  (server wins); a v7 backup migrates up with no groups.
- `test/integration/group_sync_integration_test.dart` runs two real users
  against the local stack when `SUPABASE_URL`/`SUPABASE_ANON_KEY` are passed
  as `--dart-define`s; otherwise it is skipped.

**Account deletion (`features/account/`).** Settings → Delete account (its
own last section, shown while signed in; also in the drawer that opens from
the active account row) calls `AccountRepo.deleteAccount`, which invokes the
`delete-account` Edge Function (`supabase/functions/delete-account`): it
verifies the JWT, runs `delete_my_account()` as the caller, then deletes the
`auth.users` row with the service role. The app then signs out locally,
forgets that remembered account, and **leaves all local data alone** (records,
backup, cached groups stay readable, nothing syncs). The function must be
deployed by hand (`supabase functions deploy delete-account`); local
`config.toml` keeps the edge runtime off. Policy docs: `docs/privacy-policy.md`,
`docs/play-data-safety.md`. Release builds go through `tool/build_release.sh`.

**Multiple accounts (`features/account/data/accounts_repo.dart`).** "Attach
multiple accounts" means switching between the user's own remembered
sign-ins on one Supabase client. `AccountsRepo` keeps each account's id,
email, name, sign-in method and **refresh token** in `flutter_secure_storage`
(Android Keystore) under `accounts.v1`, never in SharedPreferences or the
Drive backup. Switching is `auth.setSession(refreshToken)`. Secure-storage files are excluded from Auto Backup and device transfer (`res/xml/backup_rules.xml`, `data_extraction_rules.xml`; locked by `backup_rules_test`): Keystore keys never travel, so a restored copy could never be decrypted. If `accounts.v1` still cannot be read or parsed, the repo treats it as empty, deletes the key, and the live session re-adds itself on the next auth event. Supabase rotates
refresh tokens, so `onAuthEvent` must see every auth event (it is fed from
`authSessionProvider`): a stale token replayed later is rejected and can
revoke the session family. A rejected token marks the account
`needsReauth` ("Sign in again"). Sign out and delete remove the current
account (`signOutCurrent`); long-press forgets a signed-out one. The shell
re-syncs when the user id changes, and the per-user outbox keeps other
accounts' ops parked. Locked by `test/accounts_store_test.dart` and
`test/integration/account_switch_integration_test.dart` (local stack only).

**The project-payment ↔ income invariant.** Every `ProjectPayments` row has a
mirrored `Records` row of type `income` whose `projectPaymentId` points back at
it. That's what makes project money show up in the balance, the chart and Recent
Activity. All the paths that maintain it are in `database.dart`:
`addProjectPayment`, `deleteProjectPayment`, `deleteRecord` (deletes the payment
when its income record goes), `deleteProject`, and
`syncProjectPaymentFromRecord` (edit from Activity). Activity's undo
(`restoreDeletedRecord` in `features/records/data/activity_data.dart`)
re-inserts both sides with their original ids. Touch one side, check the other.

**Recycle bin (`lib/data/recycle_bin.dart`).** `deleteRecord`, `deleteProject`, `deleteProjectPayment`, `deleteLoanPayment` and `deleteCategory` write one `Trash` snapshot in the same transaction and return its id (null when nothing was deleted). Pass `bin: false` only when undoing an add (a duplicate, a fresh payment). A loan's `LoanPayments` are deleted and snapshotted with it (no orphans). A project snapshot holds the project, its payments and their income records. `restoreFromBin(id)` puts back identical rows (ids, createdAt, occurredAt, flags) in one transaction and removes the entry. A child whose parent is still in the bin is **blocked** with a message; a payment whose project is gone for good restores as plain income, a repayment of a vanished loan is refused. Category restore re-links only rows that are still uncategorised. Group expenses, settlements and mirrors never enter the bin (the server has no undelete; mirrors throw `GroupMirrorLockedException` as before). Retention is `kBinRetention` (30 days); `purgeExpiredBin(now)` runs on launch and resume from `home_shell.dart` via `clockProvider`, with no transaction (it must not hold the connection beside the first queries), and also drops instalments whose loan no longer exists. The island's undo is "Moved to bin" + Undo and calls `restoreFromBin`, so it survives closing the app. `deleteRecordForUndo` / `restoreDeletedRecord` / `deleteProjectPaymentForUndo` / `restoreProjectPayment` remain as the in-memory path (tests) and do not write the bin. `AppDatabase.binClock` pins the stamp in tests. Locked by `recycle_bin_test`, `migration_v9_test`, `recycle_bin_page_test`.

Migration rules (v9 added `Trash`; the v8 freeze was lifted by the owner): bump `schemaVersion`, add a `if (from < N)` block, regenerate
(`build.yaml` disables the unused riverpod codegen builder, which otherwise
fails the whole run on modern Dart syntax).
The v5 step backfills income records for pre-existing project payments — new
migrations should be similarly data-safe, because users restore old backups and
restore must keep working across versions: the JSON backup is tolerant of
unknown and missing fields, and the old-style SQLite mirror is only honest while
schema changes are additive (`backup_drive_test` guards that). A 2.0.x app still
refuses a v9 SQLite file.

`watchStats()` loads all records and folds them in Dart rather than doing SQL
aggregates. Fine at personal-ledger scale; revisit if that ever changes.

**Derived screen data (`lib/data/`, no schema change).** The 2.0 screens read
providers built on the existing queries, each with a pure function behind it
for tests:

- `insights.dart` — `insightsProvider` (`InsightsQuery` = week / month /
  year + anchor) and `monthSoFarProvider`. **Expense records only**: income,
  loans, instalments and settlements never count. Group mirrors do count,
  because a mirror is my share, which is money I spent.
- `up_next.dart` — `upNextProvider`: overdue loans, loans due within 14
  days, group members who owe me (app-currency groups only), then unpaid
  projects, most urgent first. Home shows 2 (`kUpNextHomeLimit`), then "see all". Home is: hero, one Income/Spent card, Loans + Groups tiles, Up next, then the donut and recent activity below the fold.
- `people.dart` — `peopleLedgerProvider`, `personSummaryProvider`,
  `peopleIndexProvider`, `groupsBadgeCountProvider`. **A person is a name.**
  A loan counterparty and a group member are the same person when
  `personKey` matches: trimmed, inner whitespace collapsed, lower-cased,
  then exact. No fuzzy matching and no person table: two different "Ali"s
  merge, and "Ali K" never matches "Ali Khan". Money totals use loans plus
  app-currency groups only; other-currency groups show per group but stay
  out of the sum.
- `features/records/data/activity_data.dart` — `restoreDeletedRecord`
  (undo) and `recordMirrorsProvider`; `features/home/data/home_providers.dart`
  — the Home tiles.

## Backup

`features/backup/data/` — three layers:

- `google_auth.dart` — `GoogleIdentity`, one `google_sign_in` **v7** layer. **Nothing Google runs at launch.** `attemptLightweightAuthentication` is not used anywhere: on Android it is not silent (it falls through to the account chooser), which put a Google prompt on every cold start. `test/no_launch_auth_test.dart` fails the build if it comes back or if main/app/shell call any interactive Google method. The account Drive runs as is remembered in `BackupPrefs.googleEmail` (SharedPreferences, three-place wired like every setting). `googleAuthProvider` is a `GoogleLink?` built from prefs alone; it never touches Google. `driveStatusProvider` is `off / connected / needsReconnect`. Drive tokens come from `authorizationClient.authorizationForScopes` at backup time with `promptIfNecessary: false`; with no usable grant the call flags "Reconnect" (`driveReconnectFlagProvider`) and throws `DriveAuthRequired`, never UI. Every Google call catches `GoogleSignInException` and `PlatformException`, logs, and turns cancel into null. `AccountRepo.signInWithGoogle(alsoDrive:)` does authenticate, then `authorizeScopes`, then `signInWithIdToken`; a refused or failed Drive grant never fails the Groups sign-in. `GoogleAuthNotifier` rebuilds when prefs change, so read every `ref` you need before awaiting a prefs write (see `link()`).
- **v7 on Android requires `serverClientId`** (`GOOGLE_SERVER_CLIENT_ID` dart-define). A build without it cannot connect Drive backup at all — v6 did not need it. Every release build must pass `--dart-define-from-file`; see [SETUP.md § 5](SETUP.md).
- `drive_client.dart` — three files in the Drive **appDataFolder**: `xpense-backup.json` (latest), `xpense-backup.prev.json` (previous) and the legacy `xpense-backup.sqlite` mirror. `shouldRotate` moves latest to previous when it is a day old or was written by a different app or schema version (rotating on every upload would make "previous" a two-minute-old copy). The first upload after v2.0.0 copies the old SQLite file to the previous slot before overwriting it. The mirror's metadata says `schemaVersion: 7` (`kLegacySchemaTag`) so v1.0.x and v2.0.0 accept it. That is honest only while schema changes are additive; `test/backup_drive_test.dart` fails if a migration drops or renames a column that exists in the v7 or v8 fixtures. Metadata (schema version, timestamp, record count, app version, **and app settings**, now including `features` and `reminders`) rides in the file's `description` field as JSON.
- `backup_service.dart` / `db_dump.dart` / `backup_format.dart` — the portable format. **`formatVersion`, `minReaderVersion`, rows keyed by column name, dates and bools as the integers SQLite stores.** The dump is generic over `allTables`, so a new table (`Trash` was one) is carried with no code change; `sync_state` is the one exclusion (a stale pull cursor would hide changes, and dropping it makes the next pull a full one). Import accepts JSON, v8/v9 `.sqlite` and v7 `.sqlite` (sniffed by the `SQLite format 3` header, read by column intersection). It refuses a file **only** when `minReaderVersion` is above `kReaderFormatVersion`; schema version is never compared. Order: parse, validate every row, write the safety copy (`xpense-pre-restore.sqlite` in the documents directory), then one transaction deletes and inserts. Any failure before or inside leaves the data as it was. Unknown tables and columns are ignored, absent nullable columns default, an absent required column with no default refuses the whole file. Restore is in place (no DB file swap) and ends with `markTablesUpdated` and `ref.invalidate(databaseProvider)`. Nothing in the app points at the safety copy yet.
- Local file: `backup_local.dart` uses `file_picker` (`saveFile`, `pickFiles`; Android's Storage Access Framework, **no storage permission**) and `share_plus`. The Backup page has Export, Share and Restore from a file, with `confirmDestructive` before a restore. The file is **unencrypted** and holds the whole ledger, group member names and the outbox.
- A backup carries every table automatically; if a table must not travel, add it to `kDumpExcludedTables` and say why.
- Auto-backup is triggered from `home_shell.dart` in four places: post-first-frame, when the Drive link appears (`googleAuthProvider` listener), on reconnect, and debounced 2 min after any data change (`dataChangeProvider`), plus on app pause. It runs only when `backupPrefs.enabled`. `autoBackupIfDue` throttles by `minInterval` and **refuses to overwrite a cloud copy newer than this device's last upload** (`remoteNewer`), prompting a restore instead.

## Search

`lib/features/search/` — global search (a full-screen route from the Home
header) with quick filters (overdue loans, unpaid projects, large amounts, last
week), per-section count and total, and recent searches (SharedPreferences,
`recentSearchesProvider`); plus the scoped search on Activity (in the app bar)
and on Money (a field under the segment, filtering the visible half).

- **Text matching uses SQLite `instr()`, never `LIKE`.** `LIKE '%q%'` would
  treat `%` and `_` *in user input* as wildcards — the demo data contains
  "Advance — 30%", so searching `30%` would match every row — and drift 2.21's
  `like()` exposes no ESCAPE clause. `instr` has no pattern language, so there
  is nothing to escape. Locked by `test/record_search_test.dart`; don't "fix"
  it back to LIKE.
- Category *names* can't be matched in one WHERE (no joins anywhere in this
  codebase). Providers resolve matching ids via `matchingCategoryIds(ref, q)`
  and pass `categoryIdsIn` to `watchRecords`.
- `projectPayments.note` is deliberately **not** searched — that text is already
  mirrored into the income record, so searching it would show every payment
  twice.
- Search-keyed families are `autoDispose` (free text = unbounded key space).
  The cost is that a new key starts in `AsyncLoading`, so Activity keeps the
  last good value and dims to 55% instead of flashing a spinner.
- Queries are normalised with `normalizeQuery` and debounced 220ms in the
  widget, so `' gro '` and `'gro'` share one provider entry.
- Deep-links from global search use `pendingSearchProvider` with **`ref.watch`,
  not `ref.listen`** — the shell builds a tab on its first visit, so a page
  that has never been built would miss a `listen`-only change.
  `activityFilterProvider` follows the same rule.
- `ExpandReveal` (`search_expand.dart`) clips a child laid out at its final
  size rather than scaling it — that's why text doesn't squash mid-transition.
  Both the full-screen route (`SearchExpandRoute`, pushed from Home) and the
  Activity app-bar field use it, which is what makes them read as one gesture.

## Filters and reports (2.1)

Every filterable tab has one value class holding its whole filter (`ActivityFilters`, `LoansFilter`, `ProjectsFilter`, `GroupsFilter`, `GroupFeedFilter`, in `data/filters.dart`) with `==`/`hashCode` over every field. Collection fields are stored sorted (`categoryKey`). The drawer is `showFilterDrawer` (`features/shared/filters`): it edits a draft and the list only reacts on Apply. Loans, Projects and Groups keep their filter in a `StateProvider` (session lifetime, not persisted: a filter that survives a restart reads as missing data); Activity keeps it in page state. Amount, date and direction filter in SQL (`watchRecords`); loan status and person filter in Dart (`splitLoans`) because `personKey` is Dart-side. The Loans amount filter is on principal. The Projects date filter is on `startDate`.

**Due order** is `core/due_order.dart`: overdue, due within `kDueSoonDays` (14) soonest first, later, undated, done last; stable. Up next, Loans and Projects share it. Activity stays chronological unless "Due date" is picked.

**Reports** are `ReportModel` (strings and ints only, so it crosses an isolate) built by pure functions in `features/reports/data/report_builders.dart` from the same rows and totals the screen uses, so the numbers equal the on-screen totals. A report is a one-shot snapshot, not live. The PDF is built in `core/report_pdf.dart` inside `Isolate.run`; fonts are read on the main isolate (`loadReportFonts`) and passed in. Urdu: a pure-Arabic string is one RTL paragraph in bundled Noto Naskh Arabic with Inter as fallback; a mixed string is split into script runs laid out in a Row (dart_pdf does not shape mixed runs). Never use Naskh as a fallback font for Latin text, it corrupts shaping. The PDF's layout constants are points, not dp, which is why it lives in `core/`. Row count in the PDF is the filter total, not the page size. Locked by `filters_test`, `due_order_test`, `reports_test`.

## Reminders, loan alerts and widgets

`features/notifications/`. Local only: **no Firebase, no push, no account**. `flutter_local_notifications` 22.x (23.x needs AGP 9; this repo is on AGP 8.11.1), `timezone`, `flutter_timezone`, `home_widget`.

- **Inexact alarms only.** `zonedSchedule` with `AndroidScheduleMode.inexactAllowWhileIdle`. The manifest declares no exact-alarm permission of either kind and must not: a finance app is not an alarm or calendar app, and Play rejects the declaration. Delivery can lag a few minutes. The manifest does declare `POST_NOTIFICATIONS` and `RECEIVE_BOOT_COMPLETED`.
- **POST_NOTIFICATIONS is requested in context**, by `ReminderActions` (Home card "Turn on", or a Settings switch), never at launch. Prefs say what the user wants; the OS permission is checked at schedule time (`notificationsAllowed`), so a restored backup with reminders "on" stays silent until this device allows it.
- **Planning is pure** (`reminder_plan.dart`): `planDailyReminders` (rolling 14 days, skips today when a record was created today), `loanAlertPlan(loan, now)` (-3 days, due day, then daily overdue capped at 7, 09:00 local), `planLoanAlerts` (text; no amount when `balanceHiddenProvider`, but the name is still shown). Copy is `reminder_copy.dart`: 30 lines, picked by `epochDay * 7 % 30`, so consecutive days always differ. Time comes from `clockProvider`.
- **The schedule is rebuilt, not patched.** `ReminderCoordinator.reschedule` replaces everything in our id ranges (daily 1000..1014, loans 2000000+). `reminderAutoSyncProvider` (watched by `HomeShell`) triggers it on start, resume, prefs / currency / Hide amounts change and, debounced 3s, on any data change. That is how settling a loan or logging an entry cancels its notification without a background task.
- **`ReminderScheduler` / `WidgetBridge` are the seams.** Only `LocalNotificationScheduler` and `HomeWidgetBridge` touch plugins, and both are no-ops off Android. Tests use fakes.
- **Taps** become a `NotificationRoute` (`addExpense`, `addIncome`, `loans`) in `pendingNotificationRouteProvider`, a one-shot consumed by `HomeShell` with `ref.watch` (a cold start sets it before the shell exists). Notification buttons use `showsUserInterface: true`, so there is no background isolate and no second database connection. Widget buttons deep-link `xpense://add/expense|income`.
- **Widgets are native XML** (`android/app/src/main/res/layout/widget_*.xml`, providers `QuickAddWidgetProvider`, `BalanceWidgetProvider`), coloured from `res/values/widget_colors.xml`. The balance widget shows whatever string Dart last wrote under `balance_text`: a mask unless the user opted in (`widgetBalance`, off by default) and Hide amounts is off.
- **R8**: `res/raw/keep.xml` keeps `ic_stat_xpense`. The plugin looks the icon up by name, so without it release builds silently show no notifications. Core library desugaring is on (plugin requirement).
- Prefs (`ReminderPrefs`) follow the three-place rule and ride in the backup settings block under `reminders`. Locked by `reminders_test` and `reminders_ui_test`.

## Error reports

`lib/features/diagnostics/`. Errors and warnings go to a local file and, when the phone is online, to Supabase. Hand-written, no Crashlytics or Sentry.

- **Capture.** `installDiagnosticsHooks` (first thing in `main()`, before Supabase and the database) wraps `FlutterError.onError`, `PlatformDispatcher.onError` (returns true) and the global `debugPrint`. A `[tag] ...` line counts only when its text says failed, error, exception, unexpected, could not, refused or rejected; it is stored as a warning with source = tag. `AppLogger.record` never throws and ignores anything logged while it is already running, so it cannot recurse. A disabled logger is the default in tests.
- **Scrubbing** (`log_scrubber.dart`) runs before storage: emails to `<email>`, JWTs and 32+ char letter-and-digit runs to `<token>`, any 4+ digit run in the message to `<n>`. Stacks only lose emails and JWTs (line numbers are the point; release builds are obfuscated, symbols are archived per release). Message is cut at 2000, stack at 8000.
- **Store** (`LogStore`): JSONL at `<app support>/logs/app-log.jsonl`, 300 entries, oldest dropped, identical level + source + message bumps `count` and keeps the first time. Entries older than `kLogRetention` (7 days) are dropped on start, on append and before upload, whether or not they were sent. Operations run on one future chain and swallow every error. Sent entries are deleted at once; one bumped during the upload keeps only the extra count.
- **Upload** (`DiagnosticsService`, seam `DiagnosticsUploader`): batches of 50 into `public.app_logs`, which is insert-only for anon and authenticated (no select, so no `.select()`). Triggers: launch, resume, back online, and 10 s after a new entry when online. A failure keeps the entries and backs off 30 s doubling to 1 h, silently; launch, resume and back-online ignore the backoff. It does nothing when Supabase is not configured, so entries just age out. The server purges after 90 days with `public.purge_app_logs()`.
- **Install id**: random 16 bytes as hex in SharedPreferences `diag_install_id`, not tied to the account, not in the Drive backup.
- **Switch**: Settings > About > "Send error reports", default on, `errorReportsProvider` (three-place rule). Off deletes the file and capture stops. Not in the backup settings. Locked by `test/diagnostics_test.dart`. Keep `docs/privacy-policy.md` and `docs/play-data-safety.md` in step with what is captured.

## The cat

`lib/features/cat/`. A pre-rendered 3D black cat on Home. Pure Dart brain and actor, one overlay widget.

- **Assets are generated, not drawn.** `node tool/cat/render_cat.js` lifts three.js out of `docs/superpowers/specs/2026-12-12-cat-concept.html`, builds the model in `cat_rig.js`, animates the 11 clips in `cat_clips.js` and renders each frame in headless Chrome (SwiftShader) at 256 px into `assets/cat/{light,dark}/<clip>.webp` plus `assets/cat/manifest.json` (frame counts, fps, hub poses, per-frame tight bounds, anchor). Needs Google Chrome and `cwebp` (`brew install webp`). Change the look by editing the rig and re-running; commit the atlases.
- **Clips face right**; Flutter mirrors for left. Each clip is an optional intro (plays once, backwards to leave) plus a loop. Two hub poses, standing and sitting, chain the clips.
- **CatBrain** (`data/cat_brain.dart`): five moods (affection, energy, curiosity, annoyance, trust) drifting to a per-install baseline; a softmax over the 62 emotions in `cat_emotions.dart`; a refusal gate on taps (more refusals the more it is poked; the first touch after a long absence is always welcome); never the same emotion three times in a row; its own Mulberry32 RNG so a seed replays exactly. It never shows text. Decay reads `clockProvider` time, never `DateTime.now()`. `classifyStatsChange` turns a rise in this month's income or expense (from `dashboardStatsProvider`) into income, recordSaved or bigExpense.
- **Emotions are composed.** An emotion is a clip plus modifiers (playback rate, hold time, preferred perch, back turned, `CatFx`). Adding a mood is a table row, not a render.
- **Keep-outs and perches.** Every `AppRollingMoney` / `AppMoneyText` and every `StatTile` value registers its rect with `PerchRegistry.shared` through `CatPerch.keepOut` (a shared registry, not a provider, so widgets built without a `ProviderScope` still work). The cat's footprint never overlaps one, at a perch or on the way: `CatNav` is A* on a grid over grown obstacles, then string-pulled. Row titles and details, section headers and their actions, `StatTile` labels and notes, the hero's eye button and currency chip, and the donut legend register too, so the cat never covers text or a control. Rects inside an offstage tab, or on a page that is no longer the current route, are ignored. Whole Home cards (reminder, reconnect Drive), `EmptyState` text and buttons, and the large title, subtitle and header buttons are keep-outs too. The painter's `hitTest` returns false inside any keep-out (a control always gets its tap) and under reduced motion. When the layout changes under a resting cat (metrics, scroll extent, a keep-out registering; debounced 300 ms) `_revalidate` moves it, and `settle` returning false keeps it hidden. The brain survives the on/off toggle and the launch absence is spent once. Locked by `test/cat_actor_test.dart` and `test/cat_layer_guard_test.dart`.
- **Cost model.** One `drawAtlas` per frame inside a `RepaintBoundary`. The cat appears, paints and hit-tests only while Home is the showing tab, and leaving Home hides it instantly. Between performances it rests 20 to 90 s (`restSeconds`) on a held seated frame, and loops are short bursts of at most 5 s. One `Ticker` runs only while something changes: it stops when the cat holds a pose, is hidden (not Home, a drawer or page above, the keyboard, scrolling, app paused) or under reduced motion, and does not exist when the toggle is off. `test/cat_layer_test.dart` pins ticker duty under 25% over 10 minutes. Up to five atlases are decoded at once (`CatLayerState._atlasCap`) and evicted least recently used, never one the current pose or a pending exit needs (`CatActor.activeClips`).
- **Layering.** `CatLayer` is in `HomeShell`'s body stack above the tabs and below the "+" tray; sheets, drawers and the island sit above the whole shell. Hit-testing is the sprite's current-frame bounds only; everything else taps through. Excluded from semantics: it is decorative.
- **Settings.** `catEnabledProvider` (repo, notifier, `main.dart` override; default on in a real install, off in tests). The three prefs keys (`cat_enabled`, `cat_seed`, `cat_last_seen_ms`) are not in the Drive backup, so a restored backup starts a new cat. Locked by `cat_brain_test`, `cat_actor_test`, `cat_layer_test`.

## Design system

Everything visual is token-driven. Adding a raw colour, duration or icon
outside these files is a regression — `design_guard_test` (a source scan of
`lib/` outside `core/`) and the palette, glass, icon and hero tests exist to
catch it. The scan also fails on `Color(0x…)` literals, on any
`Linear/Radial/SweepGradient`, and on `AppBrand.` / `AppColors.green` in
feature code.

**Colour — `lib/core/theme.dart` (r4: graphite plus mint).** Graphite neutrals, one mint accent, two money meanings. `DarkTuning` / `LightTuning` hold the table, `AppPalette.of(brightness)` reads it, and `AppColorsX` (`context.ink`, `context.hairline`, …) is a facade over it so older call sites keep working. New code should prefer `context.palette`.

- Surfaces and text are as in r3: `canvas` (page) → `card` (grouped sections, hero, tiles) → `raised` (sheets, drawers); `fill` for chips, icon tiles, segmented tracks and secondary buttons; `avatarFill` for monograms. `label` / `labelSecondary` / `labelTertiary` for text. `labelTertiary` is for hints, chevrons and disabled, below AA by design; text that carries information uses `labelSecondary` (`context.inkMuted`).
- Accent: `primary` (#41DFAD light / #49E4B3 dark) is a FILL: primary buttons, selected chips, toggles, FAB, the dock "+" (`brand`). `onPrimary` (#002116) is the text on it. `accentText` (#006C50 / #41DFAD) is the accent as text, an icon or a thin mark (progress, focus ring, selection ring). Never use `primary` as text on a card: it is ~1.6:1 on white. `primaryContainer` / `onPrimaryContainer` is the quiet accent surface (done chips). `heroTint` is the Home hero card.
- Controls that stay ink by design: the dock's selected tab, segmented-control selection, the date range chip, `HoldToConfirm` fill, unread badges.
- Meanings: `positive` is money coming **to** the user (income, you're owed, you lent, returned). `negative` is you owe, overdue, destructive. Ordinary expenses are **ink with a "−"**, never red, so red keeps its alarm value. Income always carries a "+" and an arrow. The mint is 15° from the income green, so no mint control sits beside an amount without the sign and arrow.
- Categories: `core/category_hues.dart` maps a name to one of `palette.categoryHues` (8, none green) with FNV-1a over the normalised name; the same name always gets the same hue, with no schema change. `CategoryGlyph` draws the glyph in the hue on `palette.categoryTint(hue)`. Loans, groups and any `icon:` / `color:` use stay on the neutral tile. Two names can share a hue; the glyph shape still differs.
- Charts: `palette.chartRamp` (5 steps; index 0 is the emphasis in both themes). `info` (soft violet) and `warning` (soft amber) are the island's tones, also AA as text on card and fill.
- The lime `#A4F133` is gone. `AppBrand` (mint) is still off-limits in feature code (`design_guard_test`); read `palette.brand` / `palette.primary`. `assets/branding/*.png` (launcher icon, splash) may still be the lime artwork until regenerated; those are images, not tokens.
- Dark text is `#ECECEF`, **not** pure white. Depth in dark comes from the surface step (canvas `#0B0B0D` → card `#1A1A1D`), not shadows. Light mode is a grey canvas (`#F2F2F4`) under white cards, with a 0.5px `hairline` ring and, in light only, one 1px soft shadow (`softShadow`).
- No gradients in content. Depth is a card on the canvas plus a hairline; the glass rim in `core/glass.dart` is the only gradient in the app.
- The android widgets (`res/values/widget_colors.xml`) duplicate mint and graphite as constants because RemoteViews cannot read Flutter's theme; `design_guard_test` does not scan them.
- `test/palette_contrast_test.dart` asserts every pair above in both themes (label ≥ 7:1 on canvas, card and fill; labelSecondary ≥ 4.5:1; positive, negative, accentText, info and warning ≥ 4.5:1 on card and fill; onPrimary on primary), plus accent and category hues staying 25°+ from `negative`.

**Type — Inter, bundled.** Inter 4.1 static 400/500/600/700 TTFs live in
`assets/fonts/inter` with their OFL licence, declared in `pubspec.yaml` and set
as the `ThemeData` font family. It is bundled rather than fetched because
this is an offline-first app: the old `google_fonts` setup rendered the first
offline launch in the fallback face and then reflowed. The ramp is in
`AppTextStyles`: `largeTitle` 32/700 · `heroMoney` 40/700 · `title` 20 ·
`sectionHeader` 13/600 · `rowTitle` 15/600 · `rowDetail` 12.5/500 · `amount`
15 · `caption` 11.5/500 · `button` 15/600 · `navLabel` 10.5/600. The brief's
650 weight maps to w600, since the engine resolves 650 to the 700 file and
that makes every list amount shout. Hierarchy comes from size, weight and grey
level, not colour. Older names (`body`, `headline`, `overline`, `micro`,
`small`, `metric`, `display`/`heroAmount` → `heroMoney`) still exist.

**Motion — `lib/core/motion.dart`.** `AppMotion.fast/med/slow/expand/page`,
press scales, and `staggerDelay(i)` (30ms, capped at 8 — uncapped, row 40
waits 1.2s and reads as broken). `enter` is `Cubic(.23,1,.32,1)` over 220ms
and `exit` is `Cubic(.4,0,1,1)` over 160ms: exits are a third shorter because
nobody needs to watch something leave. `height` + `heightCurve` (270ms,
`Cubic(.25,1,.5,1)`) are for surfaces that resize; `contentLag` (120ms) is
"shell leads, content follows".

`AppSprings` (`island`, `sheet`, `bubble`, `toggle`, `surface`, `number`,
`pop`) are `SpringDescription`s for anything a finger can interrupt. A spring
carries the current velocity into a new target, so a re-targeted sheet bends
instead of snapping onto a new timeline. Each is named by what it moves so the
same kind of thing always has the same weight; `pop` is the one bouncy spring
and is for success ticks only. Under reduced motion
(`MediaQuery.disableAnimations`) springs collapse to a fade of at most 100ms:
`AppMotion.reduced(context)` tells you, `AppMotion.resolve(context, d)`
bounds the duration.

**Routes — `lib/core/routes.dart`.** All pushes go through `AppRoute`. Every
platform uses `CupertinoPageTransitionsBuilder`. Note the Cupertino edge-swipe
does *not* fire on Android — gesture navigation owns the edges — so interactive
back comes from predictive back, enabled in the manifest.

**Hero — `lib/core/hero.dart`.** Tags are namespaced by `HeroScope` because
`RecordTile` renders in Home, Activity *and* search, and every dock tab lives
in one route: the shell keeps visited tabs mounted (offstage when hidden), so
the same record can be in the tree twice. A missing scope yields a null tag
and no animation, never a crash.

**Icons — `lib/core/icons.dart`.** Everything is `Icons.*_rounded`; `_outlined`
only for the unselected half of a pair (the dock). `AppIconSize` is the only
size scale. `iconForCategory(name)` derives a category glyph from its name — no
schema change, works on restored backups. `CategoryGlyph` draws it in ink on a
neutral `fill` tile; there is no colour per category. `test/icon_convention_test.dart`
enforces the family.

**Shell — `lib/shell/home_shell.dart`.** The dock is Home · Activity · (+) ·
Groups · Money (`shellTabsProvider`; Groups is left out when Supabase is not
configured or the Groups toggle is off, Money when Loans and Projects are both off). `ShellTab` also keeps `loans` / `projects` as destinations that
land on the matching half of Money. Tabs are **not** a `PageView` any more:
each is built on first visit, then kept in a stack and cross-faded
(`_TabLayer`: offstage, no tickers, no semantics when hidden). Horizontal tab
swipes fought row swipe actions and chart scrubs. The "+" opens a tray
(Expense, Income, Split, Settle; `addTrayOptionsProvider` decides which
show). The Groups badge is `shellGroupsBadgeCountProvider` (groups where my
net ≠ 0, any currency). Settings is not a tab: it is pushed from the avatar on
Home's header.

**Dynamic Island — `features/shared/island/`.** The only place transient
feedback goes. `IslandHost` is mounted once in `MaterialApp.builder`, above
the navigator, and `islandProvider` (`IslandController`) drives it:
`showUndo` (5s, draining ring), `showSaved`, `showInfo`, and the ambient
sync status (`setSyncing` / `setSynced` / `setOffline`) that the shell
feeds from drain and connectivity. Transient and ambient are separate slots
and the higher priority shows, so a "Saved" never erases the offline state
under it. Every message has an `IslandTone` (neutral, success, income, info, warning, error) that colours a glyph on a 20% tinted disc; the pill stays dark. `showSaved` defaults to success (income when `subtitlePositive` or `tone: income`), `showInfo` to info; use `showError`, `showWarning`, `showNeutral` for the others. Offline is warning, a sync problem is error, undo is a neutral glyph in a mint ring. `island_test` locks each tone glyph at ≥ 3:1 on the pill. A lower-priority message is dropped, not queued, and a replaced
undo is gone. Tapping the status when ops are parked goes to Groups, where
`showSyncProblemsDrawer` lists them with Retry and Discard. **No
`SnackBar`s** in feature code. An error the user must read and act on is a
dialog.

**FamilyDrawer — `features/shared/family_drawer.dart`.** Multi-step flows
(add/edit record, sign-in, create/join group, invite, settle up, expense
detail, loan and project payments) use `showFamilyDrawer` instead of stacked
bottom sheets: an inset card (8dp margin, radius 34, `raised`) whose height
animates to the measured step on `AppMotion.height`, with drag and fling to
dismiss. Each `FamilyDrawerStep` has a body and an optional pinned
`actions` row that stays above the keyboard and the gesture bar, which is
what keeps Save reachable. Move with `FamilyDrawerController`
(`next`, `back`, `close(result)`).

**Shared UI — `lib/features/shared/` and `lib/core/widgets/`.** Screens are
built from one kit: `LargeTitleScaffold` (large title that hands off to a
compact glass bar; `CircleIconButton` for trailing actions),
`GroupedSection` / `SliverGroupedSection`, `AppListRow`, `CategoryGlyph`,
`MonogramAvatar` (`avatarFill`, initials only), `StatTile`, `EmptyState`,
`AppSheet`, `promptForText` / `confirmDestructive`, and
`DelayedVisible` / `SkeletonRows` (local SQLite reads return in
single-digit ms, so a spinner is a flash, not information). Controls in
`core/widgets/`: `RollingMoney` (per-digit roll for hero numbers),
`MoneyText` (static amount with a semantic sign and tone),
`SlidingSegment` + `DirectionalSwitcher`, `HoldToConfirm` (1.2s hold; a
screen reader gets a confirm dialog instead), `SwipeActionRow` (90px
threshold; the caller shows island undo), `ProgressRail`. Feature code uses
the provider-aware `AppRollingMoney` / `AppMoneyText`
(`features/shared/money.dart`), which read `balanceHiddenProvider`, so
"Hide amounts" reaches every figure.

**Haptics — `lib/core/haptics.dart`.** `selection/light/success/warning`, named
by meaning. At most one per user intent; never on scroll, swipe frames or in
`build()`.

**Glass — `lib/core/glass.dart`.** Translucent chrome, retuned from
`GlassTuning` alone. Three rules, none of them stylistic:

- **Navigation layer only.** App bars, the dock, sheets. Apple: *"Don't use
  Liquid Glass in the content layer… can result in a confusing visual
  hierarchy."* A record row, a balance, a totals strip or any card holding a
  number is content. The hero card looks like a candidate and isn't — it's a
  list child that scrolls with content, so there is nothing behind it to
  refract and "glass" there would be a painted-on gradient.
- **Regular, never clear.** The see-through look is Apple's *clear* variant,
  prescribed *"only"* for surfaces over photo and video. Everything here is
  text-heavy, which is what regular exists for.
- **The fill must stay opaque enough to bound its own contrast.** This is the
  whole reason `glassExtremes()` exists: a free-floating translucent surface
  inherits its background, so its contrast becomes a function of scroll
  position and cannot be asserted — the failure that produced 2.11:1 text
  here once, and ~1.5:1 in shipped iOS 26. `glass_contrast_test.dart` asserts
  every foreground against the fill composited over **both** black and white,
  and fails if the fill gets transparent enough for the backdrop to dominate.

Implementation notes worth keeping: blur and saturation are **one composed
`ImageFilter`** (nesting two `BackdropFilter`s buys a second full-screen
save-layer and nothing else); saturation is restored ~18% because blur averages
colour toward grey; the rim inverts between themes (white bright-at-top in
dark; black strongest-at-bottom in light, where a white rim on a near-white
fill is invisible); and `rim: false` wherever a surface's edges run off-screen.

A glass app bar needs `extendBodyBehindAppBar: true` **and** the top inset
moved out of `SafeArea` into the scroll view's padding — with `SafeArea(top:
true)` rows stop below the bar instead of passing under it, and glass with
nothing behind it is an expensive flat fill.

**Glass is always on. There is no in-app switch**, and don't reintroduce one —
it existed, and the only thing it reliably did was leave the effect switched off
on a device by accident. The opaque path is now reached solely through the OS
high-contrast / accessible-navigation flags, which are an accommodation rather
than taste: someone who asked the system for high contrast asked every app on
it. `glassDisabled(context)` reads those and nothing else.

**Refraction — `shaders/liquid_glass.frag`.** The blur alone reads as frosted,
not as a solid pane; what sells the solid is light bending at the edge. The
shader treats the surface as a rounded-rect SDF, takes the normal from its
gradient, and displaces the backdrop lookup along that normal with a weight that
is zero in the centre and peaks just inside the rim. It also draws the specular
highlight, so `_GlassPainter` skips its own rim whenever refraction is active.

Order is blur → bend, composed into one `ImageFilter`: refracting a *sharp*
backdrop shows the displacement as a seam instead of as thickness. Keep the
distortion in the edge band — warping the whole surface is Apple's `clear`
variant, and over a screen of numbers it fights the text.

`ImageFilter.shader` requires Impeller, so `LiquidGlassProgram.ensureLoaded()`
runs before the first frame in `main()` and a failure leaves the program null,
which drops every surface back to the plain blur plus painted rim. `GlassSurface`
is stateful purely to own one `FragmentShader` for its lifetime —
`fragmentShader()` allocates GPU-side memory and the widget rebuilds while the
list behind it scrolls.

## Conventions

- **Money is always `int` minor units.** Format only at the render edge via
  `formatMoney`, `AppMoneyText` (rows) or `AppRollingMoney` (hero and summary
  numbers). Never store or arithmetic on doubles. Sign and colour follow cash
  direction: money coming to you is `positive`, what you owe is `negative`,
  an ordinary expense is ink with a "−", and borrowed money is "+" in ink.
- Use the tokens: `AppSpacing`, `AppRadii`, `AppColors`, `AppTextStyles`,
  `AppMotion`. Colors that must flip with the theme come from the
  `BuildContext` extension (`context.ink`, `context.inkMuted`,
  `context.cardSurface`, `context.hairline`, `context.softShadow`) — not from
  `Theme.of(context).colorScheme` ad hoc.
- Every text style carries `FontFeature.tabularFigures()` so animated numbers
  don't jitter. Keep that if you add a style.
- Both themes, always. Check any new surface in light *and* dark.
- Pages use `LargeTitleScaffold` (pass `onRefresh` for pull-to-refresh;
  every dock tab does). Tab pages that hold filter state (Activity, Groups,
  Money) use `AutomaticKeepAliveClientMixin`.
- Transient feedback goes to the island, never a `SnackBar`. Anything
  undoable (delete, duplicate, mark returned, delivered, payment removed)
  shows `showUndo` and restores the original rows and timestamps.
- Activity (`records_list_page.dart`) paginates by raising the `limit` on the family query
  (`_pageSize = 50`); totals come from a separate **unlimited** provider
  (`filteredTotalsProvider`) so they stay correct regardless of how much has
  been scrolled.
- Known crash class in this codebase: reading `context`-dependent values inside
  `fl_chart` builders or inside dialogs created after the widget is disposed
  (see the `_dependents crash` fixes in git history). Extract colors *before*
  building the chart. Don't dispose a `TextEditingController` when the dialog
  *future* completes: the field stays on screen for ~200ms more. `promptForText`
  (`features/shared/app_dialogs.dart`) owns its controller in a `State` and
  disposes it in `State.dispose`; use it instead of a hand-rolled dialog.

## Testing

`flutter test` runs everything under `test/` (`--concurrency=2` when other
heavy work is running):

- `widget_test.dart` — smoke test (fresh install → onboarding appears). Run it
  if you change boot, onboarding, or provider overrides. `shell_boot_test`
  boots the shell on Home and reaches Activity and Money.
- Data logic, against `AppDatabase.forTesting(NativeDatabase.memory())`:
  `loan_payments_test`, `project_completion_test`, `record_search_test`,
  `category_filter_test` (also locks family-key equality), `group_mirror_test`,
  `group_balance_test`, `group_currency_and_user_test`, `group_sync_test`,
  `migration_v8_test` (v7 → v8 upgrade, now expecting `user_version` 9), `migration_v9_test`, `recycle_bin_test`,
  `features_test` (every toggle × Supabase availability combination, tab remap, tray, Money with one half),
  `filters_test`, `due_order_test`, `reports_test`, `money_filters_test`, `receipt_test`, `reminders_test`,
  `cat_brain_test`, `cat_actor_test`,
  `backup_portability_test` (round trip, tolerance, corrupt input, safety copy, v7/v8/newer SQLite, golden v1 JSON in `test/fixtures`),
  `backup_drive_test` (rotation against a fake Drive, legacy mirror tag, additive-schema guard),
  `google_identity_test`, `no_launch_auth_test` (source scan; fakes live in `test/support/`), `screen_data_test` (Insights, month
  so far, Up next, Activity filter), `person_test` (name matching and the
  Person net), `undo_restore_test` (loan / project undo puts back the original
  rows and timestamps).
- Pure logic, no database: `date_range_test`, `money_parse_test`, `split_test`,
  `balances_test`.
- Accounts: `account_repo_test` (fake Supabase client), `accounts_store_test`
  (remembered accounts, token rotation, switching, against a fake GoTrue),
  `sign_in_drawer_test`, `code_boxes_test` (6-digit code field).
- Screens: `recycle_bin_page_test`, `receipt_card_test`, `reminders_ui_test`, `cat_layer_test`, `backup_page_test`,
  `account_google_signin_test`, `shell_test` (dock, "+" tray, re-tap to top, badge),
  `home_insights_test`, `activity_test`, `add_drawer_test` and
  `split_form_test` (the record drawer and its split step),
  `money_page_test`, `groups_ui_test`, `group_screens_test`,
  `settings_onboarding_search_test`.
- Shared components: `island_test`, `family_drawer_test`, `money_controls_test`
  (RollingMoney, MoneyText, SlidingSegment, HoldToConfirm, SwipeActionRow,
  ProgressRail), `layout_kit_test` (large title, grouped lists, 1.3x text,
  48dp targets).
- Design-system guards: `design_guard_test` (source scan outside `core/` for
  raw spacing, radii, durations, `MaterialPageRoute`, `Color(0x…)` literals,
  gradients and the brand mint), `palette_contrast_test` (r4), `glass_contrast_test`,
  `icon_convention_test`, `hero_tag_test`.
- `integration/group_sync_integration_test.dart` (two real users) and
  `integration/account_switch_integration_test.dart` (switching between two
  real accounts) run against the local Supabase stack; both are skipped unless
  the `--dart-define`s are passed.

On-device checks: `tool/ui_tour.sh <out-dir>` screenshots every tab, the
"+" tray, pushed pages and Settings in light, dark and 1.3x text on a running
emulator (`--seed` loads demo data first, `--sign-in` signs in with a code
read from local Mailpit). It complements the tests; it asserts nothing.

New data logic gets a test against the in-memory database, not a widget test.

## Skills

Detailed working rules live in `.claude/skills/` and load on demand, so they cost
nothing until relevant:

| Skill | Covers |
| --- | --- |
| `flutter-ui` | Design tokens, theming, light/dark parity, widget vocabulary |
| `flutter-motion` | Animation choice, controller lifecycle, transitions, stagger |
| `flutter-performance` | Frame budget, rebuild scoping, lists, paint costs |
| `flutter-accessibility` | Tap targets, semantics, text scaling, contrast |
| `flutter-riverpod` | Provider patterns, family key equality, autoDispose |
| `/ui-check` | Pre-ship checklist for UI work (invoke by name) |

## Docs to keep in sync

- `README.md` — the shop window: what the app is, how to install it, how it's
  built. Prose over bullet dumps, and **no changelog** — that moved to its own
  file precisely because release notes were crowding out the description.
- `CHANGELOG.md` — one section per release tag, grouped Added / Changed / Fixed.
  Add an entry for every user-visible change; the GitHub release notes are
  written from it.
- `SETUP.md` — Google Cloud / OAuth, keystore, release build steps, and the
  machine-migration recovery playbook (§ 4).
- `docs/superpowers/specs/` — design docs written before larger features. Keep
  the pattern for anything non-trivial.
- `docs/decisions.md` — why the non-obvious choices were made.
- `docs/privacy-policy.md` and `docs/play-data-safety.md` — update both when
  what the app collects or sends changes (accounts, Groups, backup).
