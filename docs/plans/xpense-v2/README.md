# Xpense v2: audit, cleanup and group splitting

These are the working plans for the next two releases, one file per phase.
Each file stands on its own: goal, files, steps, risks and exit criteria. Read
[00-research.md](00-research.md) first. The design spec for the groups feature
is in
[docs/superpowers/specs/2026-11-08-group-splitting-design.md](../../superpowers/specs/2026-11-08-group-splitting-design.md).

## Phases

| # | Phase | Ships in | Depends on | Risk |
| --- | --- | --- | --- | --- |
| 1 | [Audit fixes](01-audit-fixes.md) | v1.0.6 | — | Low |
| 2 | [Design-system and performance pass](02-design-system-pass.md) | v1.0.6 | 1 | Medium (touches many files) |
| 3 | [Remove the mascot](03-remove-mascot.md) | v1.0.6 | — | Low |
| 4 | [Supabase auth](04-supabase-auth.md) | v1.1.0 | 3 | Medium (breaks backup sign-in if done wrong) |
| 5 | [Backend schema, RLS and RPCs](05-backend-schema.md) | v1.1.0 | 4 | Medium (security boundary) |
| 6 | [Local cache and sync](06-local-cache-and-sync.md) | v1.1.0 | 5 | **High** (data invariants, migration) |
| 7 | [Groups UI](07-groups-ui.md) | v1.1.0 | 6 | Medium |
| 8 | [Split an expense](08-split-expense.md) | v1.1.0 | 7 | **High** (money math, ledger mirror) |
| 9 | [Balances, settle up, simplify](09-balances-settle-up.md) | v1.1.0 | 8 | Medium |
| 10 | [Release](10-release.md) | v1.1.0 | 1–9 | Low (but privacy forms are mandatory) |

Phases 1–3 don't need the backend and ship first as **v1.0.6**. Phases 4–9 are
the groups feature and run in order.

## Rules for every phase

- One branch per phase (`phase/01-audit-fixes`, …), and one commit per logical change.
- A phase is done when `flutter analyze` is clean, `flutter test` passes, and
  the phase's own exit criteria are met. After any drift change, run
  `dart run build_runner build --delete-conflicting-outputs`.
- UI changes get `/ui-check` and a look in light **and** dark on the emulator.
- Every user-visible change gets a `CHANGELOG.md` entry, written as part of the phase.
- Don't rename the `xpense_traker` package. Don't change the signing key.

## Decision log

| Date | Decision | Why |
| --- | --- | --- |
| 2026-11-08 | Your ledger records **your share only** of a group expense | Charts show what you actually consumed. What others owe you is a group balance, not spending. |
| 2026-11-08 | **Placeholder members** are allowed and can be claimed later | Friends who haven't installed the app can still be split with. This is how Splid and Tricount work. |
| 2026-11-08 | Sign-in **only unlocks Groups** | The app stays offline-first. Existing users are never forced to make an account. |
| 2026-11-08 | Email sign-in uses a **6-digit OTP**, not a magic link or a password | No deep-link plumbing, and no password-reset flow. |
| 2026-11-08 | **Hand-built outbox sync**, not PowerSync or Brick | Group data is small and mostly appended. There's one drift schema already. PowerSync's Drift adapter is beta, and Brick looks stale. |
| 2026-11-08 | One `google_sign_in` v7 integration serves both Supabase and Drive backup | v7 is required for Supabase's native flow and changes the backup sign-in API anyway. |
| 2026-11-08 | Shares are **stored as amounts**, not as a rule | Changing a rule must never rewrite history. |
| 2026-11-08 | Group settlements are **not** ledger records | Same reasoning as loan instalments: it's your own money moving, not income or spending. |
