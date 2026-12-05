# Group expense splitting: design

**Status:** shipped in v1.1.0 (see the code for current behaviour). The phase
plans were removed after release. The decision log and deferred items are in
[docs/decisions.md](../../decisions.md).

## Problem

Friends go out, one person pays ₹1000 for five people, and today the app can
only record ₹1000 of spending for the person who paid. There is no way to share
the bill, see who owes what, or settle up.

## What it is

You sign in with Google or an email code. Signing in unlocks Groups, and
nothing else needs an account. You create a group or join one with a
9-character code or QR. Adding an expense has a "Split with group" toggle. The
defaults are paid by you, split equally among everyone. Exact amounts,
percentages and shares sit behind one "Edit" control. Each group shows balances
and lets you record settlements. Simplifying debts is optional.

## Key decisions

| Decision | Chosen | Rejected | Why |
| --- | --- | --- | --- |
| What enters your ledger | **Your share** (₹200) | The full ₹1000; ₹200 plus a ₹800 loan | Charts show what you consumed. Loans would flood with rows. |
| Cash correctness | `availableBalance −= net group position` | Ignore it | Without it, paying ₹1000 would only drop your balance by ₹200. |
| Members without the app | **Placeholders**, claimable later | Registered members only | Day-one usefulness. Splid and Tricount both do this. |
| Who must sign in | Only Groups users | Everyone | Offline-first is the app's promise. |
| Email auth | 6-digit OTP | Magic link, password | No deep links, no reset flow. |
| Offline | Hand-built outbox + pull by `updated_at` + Realtime nudges | PowerSync, Brick | Small, mostly appended data. One drift schema. Fewer dependencies. |
| Shares storage | Amounts per member | The rule only | History must never change when a rule changes. |
| Settlements | Not ledger records | Income/expense records | They're your own money moving, the same rule as loan instalments. |
| Rounding | Floor, then remainder by sorted member id | Payer absorbs it; random | Deterministic across devices. |
| Simplify debts | Opt-in, per group | Always on | It can create payments between strangers. Splitwise's own warning. |
| Where the tab goes | Home · Records · **Groups** · Loans · Projects; Settings moves to the avatar | A 6th tab | The frosted nav bar stays at 5. |

## Out of scope (v1.1.0)

- Multi-currency conversion. A group in a different currency is shown separately.
- Android App Links for invites. The QR holds the code.
- Receipts or photos, recurring group expenses, comments, push notifications.
- iOS. It stays unmaintained, as before.

## Risks

1. **Data invariants.** The mirror record and the balance formula are new paths
   in `database.dart`. They are covered by dedicated tests in Phase 6.
2. **Breaking backup sign-in** during the `google_sign_in` v7 migration. Phase 4
   rewrites it once for both uses, and the exit criteria re-test backup without
   a Supabase session.
3. **Store policy.** Account deletion, the privacy policy and the Data safety form
   are mandatory before release (Phase 10).
