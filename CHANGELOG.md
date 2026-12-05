# Changelog

All notable changes to Xpense Tracker. Each version links to its GitHub release,
where the signed APKs are attached.

## Unreleased

### Changed
- **New look, step one.** A calmer palette: ink on neutral surfaces, with
  green only for money coming to you and red only for what you owe, overdue
  items and deletions. Ordinary expenses are no longer red. Light mode has a
  soft grey page under white cards, dark mode is a neutral near-black, and the
  decorative lines and gradients on the balance card and chart are gone
- The app now uses the Inter typeface, built in. It no longer downloads a font
  on first launch, so the first offline start no longer flickers between fonts
- Status text in Groups (such as "you are owed") uses a darker green in light
  mode so it passes contrast on white. Dark mode is unchanged

## [v1.1.0](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/tag/v1.1.0)

> Installs straight over v1.0.5 — no uninstall, nothing to back up first. Your
> records, loans, projects and balance are unchanged. Everything still works with
> no account.

### Added
- **Groups.** Split costs with friends, a trip or a household. Create a group,
  invite people with a code, a QR code or a share link, or add someone by name
  who hasn't installed the app. Everyone sees the same expenses and balances
- **Balances and settle up.** See who owes whom, record a payment between
  members, and optionally simplify debts so a group settles in fewer payments
- **Split an expense with a group.** The expense form has a "Split with group"
  switch: pick the group, who paid and how to divide it (equally, exact amounts,
  percentages or shares). Only your share counts in your spending. Editing a
  shared expense opens the same form, and "Delete for everyone" removes it for
  the whole group
- **Groups on Home and in the nav bar.** A new Groups tab, and a Home card
  showing what you are owed and what you owe
- **Optional sign-in** with Google or a 6-digit code sent to your email. It only
  unlocks Groups. It never turns on Drive backup, and Drive backup never signs
  you in
- **Delete account** under Settings → Account. Your sign-in and profile are
  removed and you show as "Former member" in your groups so everyone else's
  balances stay correct. Data on your phone is not touched
- Groups work offline: changes are saved on the phone and sync when you are back
  online

### Changed
- **Settings moved behind your avatar on Home.** The nav bar is now Home,
  Records, Groups, Loans, Projects. Without sign-in configured nothing else
  changes
- **Amounts accept decimals** in every amount field for currencies that have
  cents (for example 12.50). Currencies without minor units, such as PKR and
  JPY, still take whole numbers
- **Your balance now accounts for group money**: what a group owes you raises
  it and what you owe lowers it, so it stays a figure you can spend
- Larger tap targets and a smoother Home screen, with the same look across
  sheets, dialogs and lists

### Removed
- **Xpy**, the pixel cat on Home. It animated on every frame for as long as
  Home was open, and the space now holds the groups summary

### Fixed
- **New records now show up in Records straight away.** With a rolling date
  range (for example "last 30 days") a record added today could stay hidden
  until you changed the filter. This has been the case since v1.0
- The expanded Add button on a group's page no longer gets clipped
- Swiping a shared (group) expense in Records no longer risks deleting it from
  your side only; it now points you to the form
- Snackbars with an action, such as "Set up" after signing in, now dismiss
  themselves instead of staying on screen
- Pulling to refresh Records while a search is active now finishes when the
  searched list has reloaded, instead of waiting on the unfiltered list
- Dialogs for new categories and deletes no longer read colours from the page
  behind them, a known source of crashes when that page goes away first
- The code boxes in the sign-in sheet keep focus after you resend a code

## [v1.0.5](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/tag/v1.0.5)

> Installs straight over v1.0.4 — no uninstall, nothing to back up first.

### Added
- **Glass now refracts.** Content passing the edge of a bar or sheet bends the
  way it would through a real pane of glass, instead of only blurring. The
  centre stays undistorted, so anything scrolling under the middle of a bar is
  still readable

### Changed
- **Glass is always on**, and the **Reduce transparency** switch is gone. It
  mostly served to leave the effect turned off by accident. Bars and sheets
  still go solid automatically if you've asked Android for high contrast or an
  accessible navigation mode

### Fixed
- The summary board on Records and Projects, and the first row of Settings, no
  longer start underneath the app bar — Records and Settings were hidden behind
  it, Projects had a gap of empty space instead. They still scroll under the
  bar; they just no longer begin there
- **Glass now actually looks like glass in light mode.** The tint over the blur
  was opaque enough that only a little of what sits behind a bar came through,
  so bars read as flat white. Dark mode is unchanged

## [v1.0.4](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/tag/v1.0.4)

> Installs straight over v1.0.3 — no uninstall, nothing to back up first.

### Added
- **Loan instalments.** Lend someone 5,000 and get it back 2,000 at a time — each
  repayment is recorded against the loan, with the same payment-timeline screen
  projects use. Works in both directions: repayments you receive on money you
  lent, and repayments you make on money you borrowed
- Outstanding is now **what's still owed**, not the full principal, everywhere it
  appears — the loans list, the home summary and the balance
- Loans settle themselves once repayments cover the principal, and you can still
  settle one early if you forgave the rest
- Loan cards show what's left when a loan is partly repaid
- **Filter by several categories at once** on Records, Loans and Projects —
  tap as many as you like and "All" clears the selection. Totals follow the
  selection
- **Glass chrome.** App bars, the floating nav bar and bottom sheets are
  translucent, with your content visibly passing beneath them. Applied only to
  navigation — never over records, balances or anything you need to read
- **Reduce transparency** setting under Appearance, for solid bars and sheets

### Changed
- **Borrowed money now raises your balance instead of lowering it.** Cash you
  borrowed is in your pocket — the debt is real, but it isn't a reduction in what
  you can spend. The old formula subtracted it, which double-counted: the cash
  was never credited on the way in, then the liability was deducted on top.
  **Your balance will change when you update**, by twice the total you have
  outstanding on borrowed loans
- Tapping a loan opens the loan instead of the edit form; edit is on its app bar
- Bottom sheets share one chrome. Five screens had drifted to their own corner
  radius and their own drag handle
- **The dark theme is deeper and no longer grey.** Rebuilt on a cool-tinted
  near-black (`#090C12`) with surfaces stepping 5-8% at a time. Contrast is
  unchanged at ~14:1, so it reads richer without becoming harsh
- Database schema 6 → 7. Existing loans are untouched and simply start with no
  instalments recorded

### Fixed
- Opening a project from global search flashed the page and bounced straight
  back to the results

## [v1.0.3](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/tag/v1.0.3)

> **Breaking for existing installs.** This release is signed with a new release key, so Android
> will not install it over v1.0.2 — the old keystore was lost in a laptop migration and cannot be
> recovered. Back up to Drive from the old version first, then uninstall, install v1.0.3 and
> restore. Fresh installs are unaffected.

### Added
- **Global search** from the Home header across records, loans, projects and categories, plus
  per-page search on Records, Loans and Projects that narrows the current list and keeps the
  totals in agreement with it
- **Projects: mark complete / re-open.** Completion is an explicit decision, not "you've been paid
  in full" — a project can be delivered while money is still owed, or fully paid while work continues
- **Projects: All / Ongoing / Completed filter**, defaulting to Ongoing
- Project cards show the **remaining** amount
- Haptic feedback and press states throughout

### Changed
- **Dark theme rebuilt on Apple's elevation ramp.** The previous theme paired near-black with pure
  white — 19.7:1 measured, beyond even the AAA ceiling, which is what makes a dark screen tiring
  after a few minutes. Text now sits at 14.4:1 and the accent desaturates in dark mode
- **iOS-style navigation** — consistent slide transitions, predictive back, and a record's icon
  flying into its detail page
- **One icon family throughout**; categories derive their own glyph from their name
- Unified empty states and skeleton loading in place of spinner flashes
- **Loans and Projects default to "All" dates.** Loans previously showed only the last 30 days, so
  an unpaid loan from three months ago was invisible on the screen whose whole job is tracking it
- Database schema 5 → 6. Older backups restore fine on this version; a backup made *by* this
  version can't be restored onto an older build until it updates

### Fixed
- Unreadable text on soft-green panels (measured 2.11:1)
- A danger red that already failed WCAG AA at 4.23:1
- List rows had no pressed state at all — the ink splash was disabled app-wide
- A text field inside a dialog builder that lost cursor position on every rebuild
- Project detail showed a stale snapshot after an edit until you navigated away and back

## [v1.0.2](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/tag/v1.0.2)

### Added
- **Xpy**, a code-drawn pixel-cat companion on the home screen. Its mood follows your month's net
  (saving = happy, overspending = worried, quiet = sleepy); it breathes, blinks, looks around,
  twitches its ears, yawns, wags, hops and takes little walks on its own; reacts when your balance
  moves; and cycles expressions each time you tap it
- Home chart: tap the **Income / Expense legend** to hide a line — the chart rescales to the remainder
- **Loans**: filter sheet (type · category · date range) + a Lent / Borrowed / Net summary board
- **Projects**: Budget / Received / Remaining summary board that reacts to the active filter
- **Pull-to-refresh** on Home, Records, Loans and Projects
- Backup now includes app settings (currency, theme, display name, balance visibility)

### Changed
- Project advance and timeline payments post as income — they raise your available balance and show
  in Recent Activity, and editing or deleting either side stays in sync with the other
- Restore is instant, with no app restart
- **UI polish**: tabular figures so numbers don't jitter while animating, softer card depth,
  uppercase overline section labels, staggered home entrance, redesigned record tiles and day-group
  headers with daily net totals

### Fixed
- Auto-backup launch race — it now fires when Google sign-in lands, plus a debounced backup after
  any edit
- Restore clears stale `-wal`/`-shm` files, so a replayed write-ahead log can't corrupt restored data
- Auto-backup conflict guard: skips and warns instead of overwriting a cloud backup newer than this
  device's last upload
- Failed auto-backups are surfaced on the Backup page (network errors treated as transient)

## [v1.0.1](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/tag/v1.0.1)

### Added
- Custom date-range picker on the home chart (daily/monthly buckets auto-selected)
- Income / expense / net totals on both the home chart card and the Records page
- **Projects** — budget tracking with a vertical payment timeline and category + date filters
- **Loan taken** record type with its own section in the Loans tab
- Shared categories across all record types, managed from Settings → Categories
- Infinite-scroll pagination on the Records page (50 records per page)

### Fixed
- Dark mode: chip text, category badge and card surface colours
- Balance card no longer inverts to white in dark mode
- Nav bar pill travels directly from source to target tab (400ms `easeInOutCubic`) instead of
  lighting up every tab in between; swipe tracks the finger frame-perfectly

## [v1.0.0](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/tag/v1.0.0)

Initial release — expense, income and loan-given records, Google Drive backup, 10 currencies, and
light/dark themes.
