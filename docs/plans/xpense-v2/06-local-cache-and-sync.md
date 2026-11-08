# 06 · Local cache and sync (drift v7 → v8)

**Goal:** group data shows up instantly and works offline. Writes queue locally
and drain when the network returns. Your personal ledger gets a mirrored record
of **your share** of every group expense, and the balance on Home stays correct
in cash terms.

**Branch:** `phase/06-sync`. This phase carries the most data risk. Read the
`CLAUDE.md` data-model section and the project-payment invariant before you start.

## Drift schema v8

New tables in `lib/data/database.dart`. They are local copies of the server
rows, and the columns match the server schema in Phase 5:

- `Groups`: id, name, currency, joinCode, simplifyDebts, createdBy, updatedAt, deletedAt
- `GroupMembers`: id, groupId, userId (nullable), displayName, role, updatedAt, leftAt
- `GroupExpenses`: id, groupId, paidByMemberId, amountMinor, description,
  categoryName, occurredAt, splitMode, createdByMemberId, updatedByMemberId,
  updatedAt, deletedAt
- `ExpenseShares`: expenseId, memberId, owedMinor, weight, with the primary key (expenseId, memberId)
- `Settlements`: id, groupId, fromMemberId, toMemberId, amountMinor,
  occurredAt, updatedAt, deletedAt
- `PendingOps` (the outbox): id, kind (`upsertExpense`, `deleteExpense`,
  `upsertSettlement`, …), payloadJson, createdAt, attempts, lastError
- `SyncState`: groupId, lastPulledAt

`Records` gains a nullable `groupExpenseId` column.

**Migration:** add a `from < 8` block that creates the 7 tables and adds the
column. No data is backfilled, because there are no groups before v8. Run
`dart run build_runner build --delete-conflicting-outputs`.

**Backup interaction:**
- A v8 backup carries the group cache. A restore on another device keeps it,
  then re-syncs, and the server wins. That's harmless.
- A v7 backup restored on v8 migrates up and starts with no groups.
- `restoreFromDrive` already refuses newer schemas, so nothing changes there.
- **Outbox on restore:** a restored `PendingOps` row could replay a write that
  the server already has. That is safe, because every RPC is idempotent by
  client id. Document this in `CLAUDE.md`.

## The new invariant: group expense ↔ your share record

This is the same pattern as project payments, and it gets maintained in the
same file.

> Every non-deleted `GroupExpenses` row with a share for **my** member id
> where `owedMinor > 0` has exactly one `Records` row of type `expense` with
> `groupExpenseId` pointing back at it. Its `amountMinor` is my share, its
> `occurredAt` and `description` are the expense's, and its category is
> resolved from `categoryName` by name.

**The paths that maintain it** all live in `database.dart`, inside a transaction:

| Path | Effect on the mirror |
| --- | --- |
| `applyGroupExpense(expense, shares, myMemberId)`, used by both local saves and sync pulls | insert, update or delete the mirror |
| `applyGroupExpenseDeleted(id)` | delete the mirror |
| `deleteRecord(id)` on a mirrored record | **Refuse.** The UI hides delete for group-mirrored records and offers "Open in group" instead. A personal delete must not secretly remove a shared expense. |
| `upsertRecord` on a mirrored record (edited from Records) | **Refuse** amount and date edits. Only the category, which is local-only, may change. The form shows "Edit in group". |
| Leaving a group | Keep the mirrors. They are your history. |

That last refusal differs from `syncProjectPaymentFromRecord`, and it is
deliberate. A project payment is yours alone. A group expense belongs to
everyone in the group.

**Who is "me" in a group:** `GroupMembers.userId == currentUserId`. When you sign
in as a different account, mirrors for the old account's groups stay, but sync
stops for them.

## Cash-correct balance

You chose to record your share only. Today `availableBalance = income −
expense ± loans`. With mirrors alone, paying ₹1000 for 5 people would only take
₹200 off your balance, and ₹800 really left your pocket.

**Rule:** `availableBalance −= myNetGroupPosition`, where

```text
myNetGroupPosition = Σ(expenses I paid) − Σ(my shares) + Σ(settlements I paid out) − Σ(settlements paid to me)
```

summed per currency, over every group that is in the app's currency.
`myNetGroupPosition` is positive when others owe me.

| Event | Ledger | Net position | Balance change |
| --- | --- | --- | --- |
| I pay ₹1000, 5 ways | −200 expense | +800 | −200 − 800 = **−1000** ✔ |
| A friend pays ₹1000, 5 ways, including me | −200 expense | −200 | −200 + 200 = **0** ✔ (no cash moved yet) |
| I settle ₹200 to that friend | — | 0 | **−200** ✔ |
| A friend settles ₹800 to me | — | 0 | **+800** ✔ |

Settlements are **not** ledger records, for the same reason loan instalments
aren't. `watchStats` gains a **third** stream (group position) next to records
and the repaid totals. `DashboardStats` gains `groupOwedToYou` and
`groupYouOwe`, which feed the Phase 9 Home card.

**Other currencies:** a group in a currency other than the app currency is
**left out** of the balance and shown separately. There is no FX conversion.
Note this in the UI.

## Sync service (`lib/features/groups/data/group_sync.dart`)

```text
local write ──► transaction { apply locally + mirror + enqueue PendingOp }
                                 │
GroupSyncService.drain() ◄───────┘   (on enqueue, reconnect, resume, pull-to-refresh)
   for op in PendingOps order by createdAt:
     call RPC → on success delete op
              → on 4xx validation error: mark lastError, surface "couldn't sync" badge, keep local row
              → on network error: stop, retry with backoff
GroupSyncService.pull(groupId)
   select * where group_id = ? and updated_at > lastPulledAt (expenses, shares, members, settlements)
   apply each via applyGroupExpense / … (server wins), set lastPulledAt = max(updated_at)
Realtime channel per open group → on event: pull(groupId)  (don't trust payload; re-pull is idempotent)
```

- **Conflict rule:** the server's `updated_at` wins. A pending local op for the
  same id is replayed **after** the pull, so an offline edit you made still
  lands, last-write-wins.
- **Triggers:** reuse the `home_shell.dart` hooks that auto-backup uses
  (post-first-frame, resume, reconnect through `connectivity_plus`), and call
  `drain()` immediately after enqueueing when you're online.
- **Signed out:** the service does nothing. Cached groups are shown read-only.
- **Providers** (hand-written, in `lib/data/providers.dart` or a new
  `groups_providers.dart`):
  - `groupsProvider`
  - `groupByIdProvider.autoDispose.family`
  - `groupMembersProvider.autoDispose.family`
  - `groupExpensesProvider.autoDispose.family`
  - `groupBalancesProvider.autoDispose.family`
  - `pendingOpsCountProvider`, which drives the "syncing…" indicator

## Tests (`AppDatabase.forTesting`)

- `migration_v8_test.dart`: open a v7 file, migrate it, and check that every
  existing record is unchanged and the new tables exist.
- `group_mirror_test.dart`:
  - Applying an expense with my share creates the mirror.
  - Editing the amount updates it.
  - A share of 0 removes it.
  - Deleting the expense removes it.
  - `deleteRecord` on a mirror is refused.
- `group_balance_test.dart`: each row of the cash table above, run against `watchStats`.
- `group_sync_test.dart`: against a fake RPC client.
  - The outbox drains in order.
  - A network failure keeps the ops.
  - A validation failure marks `lastError`.
  - A pull with a newer server row overwrites the local one.

## Exit criteria

- [ ] All four test files pass, and the existing suite is still green.
- [ ] Airplane mode on a real device: add 3 expenses, reconnect, and the outbox
      drains while the server matches.
- [ ] `CLAUDE.md` gains a "group expense ↔ share record" invariant section, the
      updated balance formula, and the v8 table list.
