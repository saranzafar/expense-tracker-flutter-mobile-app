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
  <img src="assets/app-images/xpense-tracker-1.jpeg" width="200" />
  <img src="assets/app-images/xpense-tracker-2.jpeg" width="200" />
  <img src="assets/app-images/xpense-tracker-3.jpeg" width="200" />
  <img src="assets/app-images/xpense-tracker-4.jpeg" width="200" />
</p>

## Install

Download the APK for your device from the
**[latest release](https://github.com/saranzafar/expense-tracker-flutter-mobile-app/releases/latest)**.
Most phones need `app-arm64-v8a-release.apk`; `armeabi-v7a` covers 32-bit devices and `x86_64`
covers emulators.

Enable **Install from unknown sources**, then open the file.

> [!NOTE]
> **Coming from v1.0.3 or later?** v1.1.0 installs straight over the top — nothing to uninstall,
> nothing to back up first.
>
> **Coming from v1.0.2 or earlier?** v1.0.3 changed the signing key, so Android will refuse to
> install over it. Back up first (**Settings → Backup → Back up now**), then uninstall, install, and
> restore.

## Features

**Records** — four types (expense, income, loan given, loan taken) over one shared category pool,
with swipe-to-delete, paginated history and live income / expense / net totals for whatever filter
is active.

**Loans** — track money lent and borrowed, and settle it **in instalments**. Lend someone 5,000 and
get it back 2,000 at a time; each repayment goes on a timeline and the outstanding figure is always
what's still owed, not the original amount. Works the same on money you've borrowed. Every
outstanding loan is visible by default, so a debt from six months ago can't quietly scroll off the
screen.

**Projects** — budget, timeline and payment tracking for client work. Payments post as income, so
they raise your balance and appear in Recent Activity. Completion is an explicit decision rather
than a calculation: a project can be delivered while money is owed, or fully paid while work
continues.

**Groups** — split costs with friends, a trip or a household. Create a group, invite people with a
code, QR code or link (or add someone by name before they install the app), and add expenses split
equally, by exact amounts, by percentage or by shares. The app keeps a running balance per member,
suggests the fewest payments to settle up, and can simplify debts across the group. Only your own
share of a group expense lands in your personal spending, so your ledger and balance stay honest.
Groups are local-first: you can add expenses offline and they sync when you reconnect. They need an
optional account, which is the only thing sign-in is used for.

**Search** — one global field across records, loans, projects and categories, plus a scoped search
on each list that stacks with the active filters and keeps the totals in agreement. Category names
match too, so "groceries" finds everything filed under it even when the word appears in no
description.

**Backup** — optional Google Drive backup into a private app-data folder that stays invisible in
the Drive UI. It carries your settings as well as your data, refuses to overwrite a newer copy made
on another device, and restores in place without an app restart.

**Design** — Material 3 in light and dark, with the dark theme built on a cool-tinted near-black
rather than flat grey. App bars, the nav bar and sheets are **glass**: your content blurs through
them as it scrolls past, and bends at their edges the way it would through a real pane, drawn by a
fragment shader. Deliberately limited to navigation — nothing you need to read ever sits on a
translucent surface, and the effect turns itself off if you've asked Android for high contrast or an
accessible navigation mode. Plus iOS-style navigation, haptics, and category glyphs derived from
category names.

## Privacy

Everything personal is local by default. Records live in a SQLite database on the device and
settings in `SharedPreferences`; the app is fully usable with no account and no network. There is
no analytics or advertising.

Two optional features move data off the device, and they are independent of each other. **Drive
backup** uploads a single file to a folder scoped to this app in your own Google Drive, which no
other application can read. **Groups** require signing in (Google or a 6-digit email code) and store
the group's name, members, expenses and settlements on a Supabase server so other members can see
them; your personal records are never uploaded. Signing in does not turn on backup, and connecting
backup does not sign you in. You can delete your account in the app under Settings → Account. See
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
  shell/         # 5-tab PageView, floating nav bar, auto-backup and sync triggers
  core/          # theme, glass, motion, currency, date-range and formatting
  data/          # drift database (schema v8), providers, settings repos
  features/      # home · records · loans · projects · groups · account · search
                 # settings · backup · about · onboarding · shared widgets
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
