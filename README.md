<h1 align="center">Xpense Tracker</h1>

<p align="center">
  An offline-first personal finance app for Android — expenses, income, loans,
  project budgets and shared groups, with optional private Google&nbsp;Drive backup.
</p>

<p align="center">
  <a href="https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/saranzafar/expense-tracker-flutter-mobile-app?style=flat-square" /></a>
  <img alt="Platform" src="https://img.shields.io/badge/platform-Android-3ddc84?style=flat-square" />
  <img alt="Built with Flutter" src="https://img.shields.io/badge/Flutter-3.44-02569B?style=flat-square" />
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" /></a>
</p>

<p align="center">
  <img src="assets/app-images/v2/01-home.jpeg" width="200" />
  <img src="assets/app-images/v2/02-activity.jpeg" width="200" />
  <img src="assets/app-images/v2/03-money.jpeg" width="200" />
</p>

<p align="center">
  <img src="assets/app-images/v2/04-insights.jpeg" width="200" />
  <img src="assets/app-images/v2/05-add.jpeg" width="200" />
  <img src="assets/app-images/v2/06-home-dark.jpeg" width="200" />
</p>

## Install

Download the APK for your device from the
**[latest release](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/latest)**.
Most phones need `app-arm64-v8a-release.apk`; `armeabi-v7a` covers 32-bit devices and `x86_64`
covers emulators.

Enable **Install from unknown sources**, then open the file.

Signing in with Google (for Groups) or connecting Drive backup may show a one-time *"Google hasn't
verified this app"* screen. Tap **Advanced → Go to Xpense Tracker** to continue. It appears because
the app is distributed on GitHub rather than through Google's verification review, and it does not
change what the app can access.

> [!NOTE]
> **Coming from v1.0.3 or later?** v2.0.0 installs straight over the top — nothing to uninstall,
> nothing to back up first.
>
> **Coming from v1.0.2 or earlier?** v1.0.3 changed the signing key, so Android will refuse to
> install over it. Back up first (**Settings → Backup → Back up now**), then uninstall, install, and
> restore.

## Features

**Home** — a greeting, your available balance (cash after loans and groups; tap it to see how it is
worked out), four tiles for this month's income and spending, loans and groups, an **Up next** list of
overdue loans, people who owe you and unpaid projects, and your recent activity by day.

**Activity** — every record of four types (expense, income, money lent, money borrowed) over one
shared category pool. Filters for date range, type, category and sort open in place above the list,
so the active range is always visible. Days stay pinned as you scroll, each with its own total, and
the In / Out / Net strip is always for the whole filter rather than what has loaded. Swipe a record
left to delete it or right to duplicate it; both can be undone.

**Adding a record** — the "+" in the dock opens a drawer with a built-in number pad and category
chips. An expense can grow a second step that splits it with a group, with everyone's share visible
as you change it.

**Insights** — spending for the week, month or year, compared with the period before, as a daily
chart you can scrub and a ranked list by category. Only real spending counts: loans, repayments and
settlements never inflate it, and a group expense counts as your share.

**Money: loans and projects** — one tab, two halves. Loans track money lent and borrowed and settle
**in instalments**: lend someone 5,000 and get it back 2,000 at a time, and the outstanding figure is
always what is still owed. Swipe a loan to mark it returned or to record a repayment. Projects carry a
budget, a payment timeline and a delivered mark that is your decision, not a calculation: a project
can be delivered while money is owed, or fully paid while work continues. Payments post as income.

**People** — one page per person that adds up everything between you, across loans and every group,
into one net figure with a breakdown.

**Groups** — split costs with friends, a trip or a household. Create a group, invite people with a
code, QR code or link (or add someone by name before they install the app), and add expenses split
equally, by exact amounts, by percentage or by shares. The app keeps a running balance per member,
suggests the fewest payments to settle up, and records a settlement with a press-and-hold so a stray
tap never does. Only your own share of a group expense lands in your personal spending, so your ledger
and balance stay honest. Groups are local-first: you can add expenses offline and they sync when you
reconnect. They need an optional account, which is the only thing sign-in is used for, and you can
stay signed in to more than one account and switch between them.

**Search** — one global field across records, loans, projects and categories, with quick filters for
overdue loans, unpaid projects, large amounts and last week, and your recent searches. Category names
match too, so "groceries" finds everything filed under it even when the word appears in no
description.

**Backup** — optional Google Drive backup into a private app-data folder that stays invisible in
the Drive UI. It carries your settings as well as your data, refuses to overwrite a newer copy made
on another device, and restores in place without an app restart.

**Design** — calm and monochrome: ink on neutral surfaces in light and dark, with colour kept for
meaning. Green is money coming to you, red is what you owe, overdue or about to be deleted, and an
ordinary expense is simply ink with a minus sign. Feedback lives in one place, a small **Dynamic
Island** at the top of the screen that confirms a save, offers Undo after a delete and shows sync
status. Multi-step flows happen in one floating drawer that resizes to each step instead of stacking
sheets. The dock, app bars and sheets are **glass**: content blurs through them and bends at their
edges, drawn by a fragment shader, and nothing you need to read ever sits on a translucent surface.
Motion uses springs, numbers on the balance cards roll digit by digit, and the app follows
Android's reduced-motion and high-contrast settings. The Inter typeface is built in.

## Privacy

Everything personal is local by default. Records live in a SQLite database on the device and
settings in `SharedPreferences`; the app is fully usable with no account and no network. There is
no analytics or advertising.

Two optional features move data off the device, and they are independent of each other. **Drive
backup** uploads a single file to a folder scoped to this app in your own Google Drive, which no
other application can read. **Groups** require signing in (Google or a 6-digit email code) and store
the group's name, members, expenses and settlements on a Supabase server so other members can see
them; your personal records are never uploaded. If you stay signed in to more than one account, their
sign-in tokens are kept in Android's encrypted storage on the phone and left out of the Drive backup. Signing in does not turn on backup, and connecting
backup does not sign you in. You can delete your account in the app under Settings → Delete account. See
the [privacy policy](docs/privacy-policy.md).

## Architecture

Flutter · Riverpod 2 · Drift (SQLite) · fl_chart · Supabase (auth, Postgres, Edge Function) ·
`google_sign_in` · `googleapis` · Material 3

The app is offline-first. Drift is the source of truth for the UI. Group writes are applied locally
and queued in an outbox that drains to Supabase RPCs; pulls and realtime nudges bring other members'
changes back. Row-level security and RPCs on the server enforce who can see and change what, and
are covered by pgTAP tests.

```text
lib/
  main.dart      # loads persisted settings before the first frame
  app.dart       # MaterialApp + onboarding gate
  shell/         # dock (Home · Activity · + · Groups · Money), "+" tray, backup and sync triggers
  core/          # theme, glass, motion, currency, date-range, formatting, money controls
  data/          # drift database (schema v8), providers, settings repos
  features/      # home · insights · records · money · loans · projects · people · groups
                 # account · search · settings · backup · about · onboarding
                 # shared (widgets, Dynamic Island, resizing drawer)
supabase/        # migrations, RPCs, pgTAP tests, delete-account Edge Function
```

## Build from source

```bash
git clone https://github.com/saranzafar/expense-tracker-flutter-mobile-app.git
cd expense-tracker-flutter-mobile-app
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
```

Requires the Flutter SDK (Dart `^3.11.5`) and an Android device or emulator. Android is the only
maintained platform.

That build runs fully offline. Groups and sign-in stay hidden until you pass a Supabase URL, anon key
and Google server client id with `--dart-define-from-file=env/dev.json` (copy `env/example.json`).
Release builds go through `tool/build_release.sh`, which refuses to build without them. See
[SETUP.md](SETUP.md).

## Documentation

| | |
|---|---|
| [CHANGELOG.md](CHANGELOG.md) | Release history |
| [SETUP.md](SETUP.md) | Drive backup, Supabase and Google sign-in setup, release signing, keystore recovery |
| [docs/privacy-policy.md](docs/privacy-policy.md) | What leaves the device, and how to delete it |
| [docs/play-data-safety.md](docs/play-data-safety.md) | Answers for the Play Data safety form |
| [CLAUDE.md](CLAUDE.md) | Architecture, invariants and conventions for contributors |

## License

MIT — see [LICENSE](LICENSE).

**Author:** Saran Zafar — [saranzafar.com](https://saranzafar.com) · [GitHub](https://github.com/saranzafar) · [LinkedIn](https://www.linkedin.com/in/saranzafar)
