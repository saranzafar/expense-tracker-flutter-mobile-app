# 07 · Groups UI

**Goal:** you can create a group, invite people with a code or QR, join one, and
see its expenses, balances and members. Every screen uses the existing design
system: tokens, `AppSheet`, `EmptyState`, `AppRoute`, and glass only on the
navigation layer.

**Branch:** `phase/07-groups-ui`. Load the `flutter-ui`, `flutter-motion` and
`flutter-accessibility` skills first.

## Navigation

The nav bar has 5 tabs today: Home, Records, Loans, Projects, Settings. Groups
needs a tab, and a sixth tab would crowd the frosted bar.

**The new tab order is Home · Records · Groups · Loans · Projects.** Settings
moves to the Home header avatar, the existing `profile_chip.dart`. That chip
already opens account/backup UI, so moving Settings there is a short hop. Users
open Settings rarely and log expenses many times a day.

**Risk:** existing users will look for Settings in the nav bar. Mitigation: the
first launch after the update shows a one-time coach mark on the avatar
("Settings moved here"), stored in `onboarding_repo.dart`.

## Screens (`lib/features/groups/ui/`)

| Screen | Content | Empty / signed-out state |
| --- | --- | --- |
| `groups_page.dart` (tab) | Groups list. Each tile shows the name, member avatars, and "you're owed ₹800" or "you owe ₹200" or "settled". Two buttons: Create and Join. A pending-sync dot when `pendingOpsCount > 0`. | Signed out: an `EmptyState` titled "Split expenses with friends" with a sign-in button that opens the Phase 4 sheet. Signed in with no groups: an `EmptyState` with Create and Join buttons. |
| `group_detail_page.dart` | A header with the name and your net position. A segmented control: **Expenses · Balances · Members**. A FAB for "Add expense", which opens `RecordFormPage` preset to this group. | No expenses: "Add the first expense". |
| `create_group_sheet.dart` (`AppSheet`) | Step 1: name and currency (defaults to the app currency). Step 2, optional: "Add people who aren't on the app yet", a list of name chips. Then Create, which opens the invite screen. | — |
| `invite_page.dart` | The 9-character code, spaced in 3×3 groups, with copy. A QR code (`qr_flutter`) of `https://<host>/j/<code>`, or just the code until an App Link exists. A share button (`share_plus`) with the text "Join my group on Xpense: <code>". | — |
| `join_group_sheet.dart` | A code field (auto-uppercase, ignores spaces and dashes) **or** "Scan QR" (`mobile_scanner`). On success, if the group has unclaimed placeholders, it asks "Are you one of these?": pick one or choose "I'm new". | Error text inline: "No group with that code", or "Too many attempts, try in a few minutes". |
| `members_tab.dart` | Members with a "not on app yet" tag on placeholders, "Add person", leave group (blocked while your balance ≠ 0), and regenerate code (owner only). | — |

The Expenses tab is a `SliverList.builder` of `GroupExpenseTile`s showing the
description, "Ali paid ₹1000", and your share. It is paginated like Records
(`_pageSize = 50`).

## Packages (verify current versions on pub.dev at implementation time)

- `qr_flutter`: renders the QR code. Pure Dart.
- `mobile_scanner`: scans QR codes. It needs `CAMERA` permission in the manifest
  and a runtime permission request. If permission is denied, fall back to
  typing the code.
- `share_plus`: the share sheet.

Before adding each one, check that its license, maintenance and minSdk fit the
app.

## QR code content

Phase 7 encodes only the plain code, `XPENSE:<code>`, so a QR works with no
domain and no App Link. The scanner accepts the plain code, the prefixed form,
and a future `https://…/j/<code>` link. Android App Links (one domain plus
`assetlinks.json`) are **out of scope** for v1.1.0. Record them as a follow-up.

## Motion and glass

- Group detail uses `AppRoute`, plus a `Hero` on the group avatar from the list
  tile, namespaced with `HeroScope`.
- The segmented control switch uses `XSwitcher`.
- The new list uses `AppMotion.staggerDelay(i)`, capped by the existing helper.
- Glass appears only on the detail page's app bar. Expense tiles and the balance
  header are content, so no glass.

## Accessibility

- Every avatar stack gets a `Semantics(label: "Ali, Sara and 3 others")`.
- The code text is selectable and is read out character by character
  (`Semantics(label: code.split('').join(' '))`).
- The QR always has the code shown under it as text. Never QR only.

## Tests

- Widget: `groups_page` in signed-out, empty and populated states, using provider overrides.
- Widget: join-sheet code normalisation (`" abc-def ghj "` → `ABCDEFGHJ`).
- Widget: the "which one are you?" step appears only when there are unclaimed placeholders.

## Exit criteria

- [ ] Two emulators, A creates and B joins by **QR scan**. B claims a placeholder,
      and both see the same member list within a few seconds through Realtime.
- [ ] `/ui-check` passes on every new screen, in light and dark.
- [ ] Settings is reachable from the avatar, and the coach mark appears once.
