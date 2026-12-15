# Changelog

All notable changes to Xpense Tracker. Each version links to its GitHub release,
where the signed APKs are attached.

## [v2.1.0](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/tag/v2.1.0)

> Installs straight over v2.0.0. The database upgrades itself on first launch
> (schema 9, which adds the recycle bin). A Google Drive backup made by 2.1
> still restores on 2.0.x; a backup file exported from 2.1 needs 2.1 or newer,
> so update every device before you move files between them.

### Added
- **Mint colour.** Primary buttons, selected chips, toggles, progress and the "+" in the dock are mint. Category tiles carry a colour per category (eight hues, none of them green), the Home balance card has a faint mint tint, and charts use a mint ramp. The old lime is gone
- **Coloured Dynamic Island.** Messages now show a coloured icon on a soft tinted disc: mint for saved, green for income, soft violet for info, soft amber for offline and warnings, soft red for errors. The pill itself stays dark and calm
- **One sign-in for Groups and Drive.** "Continue with Google" has an "Also back up to Google Drive" box, ticked by default. Untick it and Drive stays off
- **Backup to a file.** Export to a file, Share backup and Restore from a file. The file is JSON, needs no storage permission, and is not encrypted. Backups from v2.0.0 and v1.0.x restore too
- **Drive keeps the previous backup** next to the newest one; the restore sheet offers "Use the previous one". A safety copy of your data is taken before every restore. Backup shows "Connected as <email>", or "Reconnect Google Drive" when Google no longer vouches for it
- **Recycle bin** (Settings > Recycle bin). Deleted records, loans, projects, payments, repayments and categories stay for 30 days and can be restored with the same dates. "Empty bin" removes them for good
- **Features** (Settings > Features). Switch Groups, Split, Loans, Projects and Insights on or off. Hiding one hides its tab, rows, tiles and search results. Your data is kept and still counts in your balance
- **One Filters drawer** on Activity, Loans, Projects, Groups and each group's feed, with an active-count badge and Reset. Filter Activity by amount range and loan type; sort by Smallest or Due date. Loans filter by direction, status, person, date and amount; Projects by status, still-to-receive, category and start date; Groups by name and balance
- **Reports and PDF.** Each of those tabs has a Report with totals, top categories, top people and (Activity) the change from the previous period. Export it as a PDF; Urdu and Arabic names render correctly
- **Statements to share.** Share a statement from a loan, a project or any single instalment as an image or text. It shows the direction, name, total, each instalment, paid, remaining and due date, with a short reference. Swipe an instalment right, or long-press it, to share the statement as of that instalment
- **Reminders.** A daily nudge at a time you choose (default 20:00), skipped on a day you already logged something. Loan alerts arrive 3 days before a loan is due, on the day, then daily while overdue (at most 7), and stop when the loan is settled or deleted. Notification buttons open the add form as Expense or Income. Set it up in Settings > Reminders. Android asks for notification permission only when you turn a reminder on
- **Home-screen widgets.** Quick add (Expense and Income buttons) and Balance (shows dots unless you turn the balance on, and never while Hide amounts is on)
- **Automatic error reports** (can be turned off in Settings > About > Send error reports). Errors and warnings are sent when you are online, with the app version and phone model but no amounts, names or emails. They are deleted from the phone once sent, or after 7 days
- **A cat on Home.** It walks to your balance, sits beside the digits, grooms, naps and reacts to what you log. Tap it and it often says no. Turn it off in Settings > Companion

### Changed
- Google no longer asks you to sign in when the app opens. The app remembers which Google account Drive runs as and only asks when you tap
- Restoring a backup from a newer version is no longer refused. Unknown data is skipped and missing data gets defaults
- Deleting shows "Moved to bin" with Undo, and Undo still works after the app is closed. Deleting a project now has an Undo too
- Loans and Projects are ordered by urgency: overdue, due within 14 days, later, undated, then settled and delivered. Activity's Category and Sort chips moved into the Filters drawer
- Home: Income and Spent are one card with a "+" or "−" on each amount. Up next shows 2 rows ("see all" for the rest)
- The cat shows only on Home and rests for 20 to 90 seconds between moves. It keeps clear of text, section headers, the eye button, the currency chip and the donut legend
- Main call-to-action buttons (reminder card, reconnect Drive, empty states, Groups) are mint

### Fixed
- Remembered accounts could be lost after reinstalling or restoring a phone
- The Google account chooser appearing on every launch
- A corrupt or truncated backup can no longer wipe local data, and a Drive upload can no longer overwrite the only good backup
- Deleting a loan no longer leaves its repayments behind. Deleting a category can now be undone
- Filtering Loans no longer flashes a skeleton

## [v2.0.0](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/tag/v2.0.0)

> Installs straight over v1.0.5 — no uninstall, nothing to back up first. The
> database upgrades itself on first launch, so your records, loans, projects
> and balance carry over as they are. Everything personal still works with no
> account. v1.1.0 was never released on its own; its changes (below) ship here
> for the first time.

Xpense 2.0 is a redesign of every screen. The features are the ones you know;
what changed is how they look, where they live and how the app tells you what
just happened.

### Added
- **A new dock: Home, Activity, Groups and Money, with a "+" in the middle.**
  Tap "+" for Expense, Income, Split (when you have a group in your currency)
  or Settle up (when you have groups). Tapping the tab you are on scrolls back
  to the top. Groups shows a small badge with the number of groups where
  someone owes or is owed. Without Groups set up the dock is Home, Activity and
  Money
- **Money tab.** Loans and Projects now share one tab behind a switch at the
  top. Swipe a loan right to mark it returned, or left to record a repayment.
  Long-press a loan to open that person's page
- **Insights.** Open it from Home to see what you spent this week, month or
  year, how that compares with the period before, a daily bar chart you can
  scrub through, and a ranked list by category. Tap a category to see its
  records in Activity
- **Person page.** One page per person showing everything between you across
  loans and groups, with a single net figure and a breakdown. Open it from
  Home's "Up next", a loan row or a group member. People are matched by name,
  ignoring capitals and extra spaces
- **Up next on Home.** Overdue and soon-due loans, people who owe you in groups
  and unpaid projects, most urgent first
- **Dynamic Island feedback.** A small black pill at the top of the screen
  confirms what you just did ("Saved", "Split with Flat 4B"), offers Undo for a
  few seconds after a delete, and shows when changes are syncing, synced or
  waiting for a connection. It replaces the bars that used to pop up at the
  bottom
- **Undo almost everywhere.** Deleting or duplicating a record, marking a loan
  returned, marking a project delivered and removing a payment can all be
  undone from the island
- **Settle up with a hold.** Settling a debt in a group is a short two-step
  drawer: pick who pays whom, adjust the amount, then press and hold to
  confirm, so a stray tap never records a payment
- **Multiple accounts.** Stay signed in to more than one Groups account and
  switch between them under Settings → Accounts. Changes made under one account
  are only ever sent as that account. Sign-in tokens are kept in Android's
  encrypted storage on the phone and are not part of the Drive backup
- **Search quick filters.** Global search offers one-tap filters for overdue
  loans, unpaid projects, large amounts and last week, shows a count and total
  per section, and remembers your recent searches
- **Remind** people in a group who owe you, through your phone's share sheet
- Group expenses open a detail drawer with each person's share, who added it,
  Edit and Delete for everyone
- A list of changes the server refused, with Retry and Discard, instead of a
  banner that never went away

### Changed
- **A calm, monochrome look.** Ink on neutral surfaces, with green only for
  money coming to you and red only for what you owe, overdue items and
  deletions. Ordinary expenses are no longer red. Light mode has a soft grey
  page under white cards; dark mode is a neutral near-black. The lime green is
  now only on the "+" button
- **Sheets resize instead of stacking.** Adding a record, signing in, creating
  or joining a group and settling up happen in one floating drawer that grows
  or shrinks to fit each step, and can be dragged away
- **Adding a record** uses a built-in number pad, category chips and, for
  expenses, a Split step with everyone's share visible at once and a bar
  showing the proportions
- **Home** is rebuilt: a greeting, your available balance (tap it for how it is
  worked out), four tiles for income, spending, loans and groups, Up next, a
  "this month so far" chart and recent activity by day
- **Records is now Activity.** Filters open in place above the list, days stay
  pinned at the top as you scroll with that day's total, and you can swipe a
  record left to delete it or right to duplicate it
- **Groups** shows what you are owed and what you owe across all groups at the
  top. A group's page leads with your balance and a strip of members, then
  Activity, Balances and Members behind a switch. Invites are a ticket with a
  QR code and a copyable code
- **Settings** opens from your avatar on Home and is one grouped list, with the
  theme switch inline. Developer tools are gone from release builds
- **Onboarding** is a few short steps on one screen: what the app does, your
  name and currency, and (where Groups is available) an optional sign-in you
  can skip
- Numbers on the balance cards roll digit by digit when they change
- Tabs cross-fade instead of sliding, so swiping a row no longer flips to the
  next tab by accident
- The app uses the Inter typeface, built in. It no longer downloads a font on
  first launch, so the first offline start no longer flickers between fonts

### Removed
- The "Settings moved here" banner on Home

### Fixed
- **Restoring after going back to 1.0.x and up again failed** with SqliteException(1)
- **Activity no longer says "No records yet" when you have records.** It used
  to filter to the current month without saying so. The active range is now
  always shown, and an empty month says "Nothing in December" with a "Show all
  time" button
- **Loans totals agree with Home.** The Loans board used to add up the
  original amounts; it now shows what is still outstanding, the same figure as
  Home
- **Money you borrowed shows as money in.** A borrowed-money record used to
  carry a minus sign
- **Hide amounts hides every amount**, including loans, groups, member
  balances and the settle-up drawer, not only the balance on Home
- A day's total in Activity now matches the records under it, loans included
- Group expenses show their category icon instead of a generic receipt
- An expense in a group that you are not part of can now be opened and edited
- The Save button no longer sits under the gesture bar at the bottom of the
  screen
- Green text that was hard to read on white in light mode is gone, and the
  "Mark returned" label has proper contrast
- A group no longer flashes "Group not found" while it loads, and errors give
  a plain message with Retry instead of a raw error
- Finishing onboarding no longer briefly starts the app twice, which could run
  backup and sync twice
- Groups stay readable while signed out when they are already on the phone
- Undo on a project payment, a settled loan or a delivered project puts back
  the original dates

## v1.1.0 (unreleased — shipped in v2.0.0)

> Never released or tagged on its own. These changes shipped for the first time
> in v2.0.0, which installs straight over v1.0.5. Everything still works with no
> account.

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
