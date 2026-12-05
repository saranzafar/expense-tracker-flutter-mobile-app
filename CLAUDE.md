# CLAUDE.md

Working guide for this repository. Read this before changing code.

## What this is

**Xpense Tracker** — an offline-first personal finance app for Android. Records
(expense / income / loan given / loan taken), loans, projects with payment
timelines, an optional Google Drive backup, and optional shared Groups.
Everything personal works with no account and no network. Signing in (Google
or a 6-digit email code, via Supabase) only unlocks Groups; Drive backup has
its own opt-in. Neither ever turns the other on.

- Dart package name: `xpense_traker` (typo is intentional at this point — it is
  baked into the Android `applicationId` `com.example.xpense_traker`, which is
  the install identity of every shipped release and the package name registered
  on the OAuth clients. **Do not rename it.**)
- Version lives in `pubspec.yaml` (`version: 1.1.0+7`). The UI never hardcodes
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
  app.dart           # MaterialApp + _RootGate (onboarding vs HomeShell)
  shell/home_shell.dart   # dock (Home · Activity · + · Groups · Money), cross-fading tabs, "+" tray, island sync status, auto-backup triggers
  core/              # cross-feature primitives, no feature imports
    theme.dart       # AppColors / AppRadii / AppSpacing / AppTextStyles / AppPalette + context extension
    motion.dart      # AppMotion tokens, FadeIn, XSwitcher, AnimatedMoney, PressScale
    glass.dart       # GlassTuning, GlassSurface, GlassAppBar, LiquidGlassProgram
    routes.dart · hero.dart · icons.dart · haptics.dart   # AppRoute, HeroScope, AppIconSize, haptics
    currency.dart    # CurrencyOption, kCurrencies (10), formatMoney, parseMoneyMinor
    money_input.dart # keyboard, formatters and validator for every amount field
    split.dart       # split-expense math
    balances.dart    # group balance / settle-up math
    date_range.dart  # sealed DateRangeFilter (rolling / calendar year / custom)
    formatters.dart  # shared DateFormat instances
    chart_data.dart  # ChartPeriod, ChartPoint
    search_text.dart · category_icons.dart · debounce.dart · env.dart · widgets/
  data/
    database.dart    # drift tables, migrations, all queries  ← the single source of truth
    database.g.dart  # GENERATED — never edit by hand
    providers.dart   # every Riverpod provider that reads the DB
    settings_repo.dart      # SharedPreferences-backed theme/currency/name/balance-hidden
    onboarding_repo.dart
    dev_seed.dart    # demo data behind Settings → Developer → Load demo data
  features/          # about · account · backup · groups · home · loans · onboarding
                     # · projects · records · search · settings · shared
  features/<feature>/ui/…   # one folder per feature; `data/` subfolder where it exists
                            # (account, backup, groups, search)
  features/shared/          # widgets reused across features (DateRangeBar, SummaryBoard, SectionHeader)
supabase/            # migrations and the delete-account Edge Function
tool/                # build_release.sh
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
  (`RecordsQuery`, `RecordsTotalsQuery`, `LoansQuery`, `ChartDateRange`).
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
  `displayNameProvider`, `balanceHiddenProvider`, `backupPrefsProvider`) declare
  a throwaway default in `build()` and are overridden in `main.dart` with values
  already read from disk — that's why there's no loading flash on launch. A new
  persisted setting must be wired in **three** places: the repo, the notifier,
  and the `overrides:` list in `main.dart`.

## Data model (drift, `schemaVersion = 8`)

| Table | Notes |
| --- | --- |
| `Records` | The ledger. `type` ∈ `expense · income · loanGiven · loanTaken`. Money is `amountMinor` (**integer minor units — never doubles**). Loan rows carry `counterparty`, `expectedReturnAt`, `returned`, `returnedAt`. |
| `Categories` | One shared pool used by records *and* projects. Deleting a category nulls out references instead of cascading. |
| `Projects` | Name, description, category, `totalAmountMinor`, start/end dates, and `completedAt`. **Completion is an explicit user mark, never derived from payments** — a project can be delivered while money is owed, and fully paid while work continues. `null` = ongoing. |
| `ProjectPayments` | Timeline entries for a project. |
| `Groups` · `GroupMembers` · `GroupExpenses` · `ExpenseShares` · `Settlements` | Local copy of the Supabase group rows (`supabase/migrations`). Server ids/columns; `updatedAt` is the server stamp once synced. `Groups.myMemberId` is **local-only** (never overwritten by a pull) so the balance survives sign-out and account switches. Expenses/settlements are soft-deleted (`deletedAt` tombstones). Shares are always replaced as a whole set. |
| `PendingOps` | The outbox: one row per queued RPC (`kind`, `payloadJson` = the RPC's named params, `entityId`, `groupId`, `userId`, `attempts`, `lastError`). `lastError` is set **only** on a permanent rejection (the op is parked, not retried). |
| `SyncState` | `groupId → lastPulledAt` pull cursor. |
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

**Splitting an expense.** The record form (`features/records/ui/`) has a "Split
with group" block for new expenses (signed in, at least one group in the app
currency). It saves through `saveGroupExpense` and then drains. A mirrored
record opens the same form in group mode (whole-bill amount, payer, split,
"Delete for everyone"); a personal record cannot be converted into a split.
The split math is `core/split.dart`; the editor is
`features/groups/ui/split_editor_sheet.dart`.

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

**Account deletion (`features/account/`).** Settings → Account → Delete account
calls `AccountRepo.deleteAccount`, which invokes the `delete-account` Edge
Function (`supabase/functions/delete-account`): it verifies the JWT, runs
`delete_my_account()` as the caller, then deletes the `auth.users` row with the
service role. The app then signs out locally and **leaves all local data alone**
(records, backup, cached groups stay readable, nothing syncs). The function must
be deployed by hand (`supabase functions deploy delete-account`); local
`config.toml` keeps the edge runtime off. Policy docs: `docs/privacy-policy.md`,
`docs/play-data-safety.md`. Release builds go through `tool/build_release.sh`.

**The project-payment ↔ income invariant.** Every `ProjectPayments` row has a
mirrored `Records` row of type `income` whose `projectPaymentId` points back at
it. That's what makes project money show up in the balance, the chart and Recent
Activity. All the paths that maintain it are in `database.dart`:
`addProjectPayment`, `deleteProjectPayment`, `deleteRecord` (deletes the payment
when its income record goes), `deleteProject`, and
`syncProjectPaymentFromRecord` (edit from the Records screen). Activity's undo
(`restoreDeletedRecord` in `features/records/data/activity_data.dart`)
re-inserts both sides with their original ids. Touch one side, check the other.

Migration rules: bump `schemaVersion`, add a `if (from < N)` block, regenerate
(`build.yaml` disables the unused riverpod codegen builder, which otherwise
fails the whole run on modern Dart syntax).
The v5 step backfills income records for pre-existing project payments — new
migrations should be similarly data-safe, because users restore old backups and
`restoreFromDrive` refuses any backup whose `schemaVersion` is *newer* than the
installed app.

`watchStats()` loads all records and folds them in Dart rather than doing SQL
aggregates. Fine at personal-ledger scale; revisit if that ever changes.

## Backup

`features/backup/data/` — three layers:

- `google_auth.dart` — `GoogleIdentity`, one `google_sign_in` **v7** layer for
  both Drive backup and Supabase. v7 splits identity (`authenticate()` → ID
  token) from authorization (`authorizationClient` → Drive scope headers), so
  `DriveClient` takes a header provider, not an account. Silent sign-in
  (`attemptLightweightAuthentication`) is only ever called when the user has
  opted in (`backupPrefs.enabled`). Keep it that way; the app must stay usable
  with no Google account.
- **v7 on Android requires `serverClientId`** (`GOOGLE_SERVER_CLIENT_ID`
  dart-define). A build without it cannot connect Drive backup at all — v6 did
  not need it. Every release build must pass `--dart-define-from-file`; see
  [SETUP.md § 5](SETUP.md).
- `drive_client.dart` — single file `xpense-backup.sqlite` in the Drive
  **appDataFolder** (invisible in the user's Drive UI). Metadata (schema
  version, timestamp, record count, app version, **and app settings**) rides in
  the file's `description` field as JSON.
- `backup_repo.dart` — orchestration. Snapshots via `VACUUM INTO` (consistent
  copy without closing the live DB), and on restore deletes the stale
  `-wal`/`-shm` siblings before swapping the file in — skipping that lets SQLite
  replay a stale write-ahead log over restored data and corrupt it. Restore ends
  with `ref.invalidate(databaseProvider)` so no app restart is needed.
- Auto-backup is triggered from `home_shell.dart` in four places: post-first-frame,
  when silent sign-in lands (`googleAuthProvider` listener — this one fixes the
  original launch race), on reconnect, and debounced 2 min after any data change
  (`dataChangeProvider`), plus on app pause. `autoBackupIfDue` throttles by
  `minInterval` and **refuses to overwrite a cloud copy newer than this device's
  last upload** (`remoteNewer`), prompting a restore instead.

## Search

`lib/features/search/` — global search (a full-screen route from the Home
header) and the scoped in-AppBar search on Records, Loans and Projects.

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
  The cost is that a new key starts in `AsyncLoading`, so pages keep the last
  good value and dim to 55% instead of flashing a spinner.
- Queries are normalised with `normalizeQuery` and debounced 220ms in the
  widget, so `' gro '` and `'gro'` share one provider entry.
- Deep-links from global search use `pendingSearchProvider` with **`ref.watch`,
  not `ref.listen`** — the shell's `PageView` builds pages lazily, so a page
  that has never been built would miss a `listen`-only change.
- `ExpandReveal` (`search_expand.dart`) clips a child laid out at its final
  size rather than scaling it — that's why text doesn't squash mid-transition.
  Both the full-screen route and the in-AppBar field use it, which is what makes
  them read as one gesture.

## Design system

Everything visual is token-driven. Adding a raw colour, duration or icon
outside these files is a regression — `design_guard_test` (a source scan of
`lib/` outside `core/`) and the palette, glass, icon and hero tests exist to
catch it. The scan also fails on `Color(0x…)` literals, on any
`Linear/Radial/SweepGradient`, and on `AppBrand.` / `AppColors.green` in
feature code.

**Colour — `lib/core/theme.dart` (r3: monochrome plus two meanings).** The
app is ink on neutral surfaces. Colour appears only when it means something,
because a colour that decorates can no longer warn. `DarkTuning` /
`LightTuning` hold the r3 table as plain constants, `AppPalette.of(brightness)`
reads them, and `AppColorsX` (`context.ink`, `context.hairline`, …) is a
facade over it so older call sites keep working. New code should prefer
`context.palette`.

- Surfaces: `canvas` (page) → `card` (grouped sections, hero, tiles) →
  `raised` (sheets, drawers); `fill` for chips, icon tiles, segmented tracks
  and secondary buttons; `avatarFill` for monograms (no colour per person or
  per category).
- Text: `label` / `labelSecondary` / `labelTertiary`. `label` is also the
  primary button fill (`onLabel` = card colour on it), the selected state, the
  toggle and the chart emphasis. `labelTertiary` is for hints, chevrons and
  disabled; it is below AA by design, so text that carries information uses
  `labelSecondary` (`context.inkMuted`), not `context.inkSubtle`.
- Meanings: `positive` is money coming **to** the user (income, you're owed,
  you lent, returned). `negative` is you owe, overdue, destructive. Ordinary
  expenses are **ink with a "−"**, never red: spending is the normal case, and
  red has to keep its alarm value. Sync status, links and selection are ink,
  never green, because green already means money.
- `brand` (the lime `#A4F133`, glyph `onBrand` `#1B2600`) is the dock "+"
  and the onboarding mark only. As text on white it is ~1.4:1, and as a UI
  colour it competes with `positive`.
- Dark text is `#ECECEF`, **not** pure white — white on near-black is ~19.7:1
  and physically uncomfortable for sustained use. Depth in dark comes from the
  surface step (canvas `#0B0B0D` → card `#1A1A1D`), not shadows, which barely
  read. Light mode is a grey canvas (`#F2F2F4`) under white cards, so card
  and page separate by tone rather than by a border; cards get a 0.5px
  `hairline` ring and, in light only, one 1px soft shadow (`softShadow`).
- No gradients in content. Depth is a card on the canvas plus a hairline; the
  glass rim in `core/glass.dart` is the only gradient in the app.
- `test/palette_contrast_test.dart` asserts the r3 targets in both themes:
  label ≥ 7:1 on canvas, card and fill; labelSecondary ≥ 4.5:1 on canvas and
  card; positive and negative ≥ 4.5:1 on card and fill; onBrand ≥ 7:1 on brand.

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
`RecordTile` renders in Home, Records *and* search, and Home/Records are
adjacent `PageView` children of one route. A missing scope yields a null tag
and no animation, never a crash.

**Icons — `lib/core/icons.dart`.** Everything is `Icons.*_rounded`; `_outlined`
only for the unselected half of a pair (the nav bar). `AppIconSize` is the only
size scale. `iconForCategory(name)` derives a category glyph from its name — no
schema change, works on restored backups. `test/icon_convention_test.dart`
enforces the family.

**Shared UI — `lib/features/shared/`.** `EmptyState` (one component, was seven),
`AppSheet` (one chrome, was two), `promptForText`/`confirmDestructive` (was six
near-identical dialogs), and `DelayedVisible`/`SkeletonRows` — local SQLite
reads return in single-digit ms, so a spinner is a flash, not information.

**Haptics — `lib/core/haptics.dart`.** `selection/light/success/warning`, named
by meaning. At most one per user intent; never on scroll, swipe frames or in
`build()`.

**Glass — `lib/core/glass.dart`.** Translucent chrome, retuned from
`GlassTuning` alone. Three rules, none of them stylistic:

- **Navigation layer only.** App bars, the nav bar, sheets. Apple: *"Don't use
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
  `formatMoney` / `AnimatedMoney`. Never store or arithmetic on doubles.
- Use the tokens: `AppSpacing`, `AppRadii`, `AppColors`, `AppTextStyles`,
  `AppMotion`. Colors that must flip with the theme come from the
  `BuildContext` extension (`context.ink`, `context.inkMuted`,
  `context.cardSurface`, `context.hairline`, `context.softShadow`) — not from
  `Theme.of(context).colorScheme` ad hoc.
- Every text style carries `FontFeature.tabularFigures()` so animated numbers
  don't jitter. Keep that if you add a style.
- Both themes, always. Check any new surface in light *and* dark.
- Each main tab is its own `Scaffold` with a `RefreshIndicator`; tab pages that
  hold filter state use `AutomaticKeepAliveClientMixin`.
- Records list paginates by raising the `limit` on the family query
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

`flutter test` runs everything under `test/`:

- `widget_test.dart` — smoke test (fresh install → onboarding appears). Run it
  if you change boot, onboarding, or provider overrides.
- Data logic, against `AppDatabase.forTesting(NativeDatabase.memory())`:
  `loan_payments_test`, `project_completion_test`, `record_search_test`,
  `category_filter_test` (also locks family-key equality), `activity_test`,
  `person_test`, `group_mirror_test`,
  `group_balance_test`, `group_currency_and_user_test`, `group_sync_test`,
  `migration_v8_test` (v7 → v8 upgrade), `split_form_test`.
- Pure logic, no database: `date_range_test`, `money_parse_test`, `split_test`,
  `balances_test`.
- Account and Groups UI: `account_repo_test` (fake Supabase client),
  `code_boxes_test` (6-digit code field), `groups_ui_test`.
- Design-system guards: `design_guard_test` (source scan for raw spacing, radii,
  durations outside `core/`), `palette_contrast_test`, `glass_contrast_test`,
  `icon_convention_test`, `hero_tag_test`.
- `integration/group_sync_integration_test.dart` — two real users against the
  local Supabase stack; skipped unless the `--dart-define`s are passed.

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
