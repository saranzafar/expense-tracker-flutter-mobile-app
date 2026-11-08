# 08 · Split an expense

**Goal:** splitting a bill fits inside the existing "add expense" form. In the
common case it takes 3 taps beyond a normal expense: tap "Split with group", pick
the group, save. Paid by you, split equally among everyone.

**Branch:** `phase/08-split`. This phase carries the most money-math risk.

## The split engine (`lib/core/split.dart`, pure Dart, no Flutter imports)

```dart
sealed class SplitRule { … }
class EqualSplit   extends SplitRule { final Set<String> memberIds; }
class ExactSplit   extends SplitRule { final Map<String, int> amountsMinor; }
class PercentSplit extends SplitRule { final Map<String, int> basisPoints; }   // 100% = 10000
class SharesSplit  extends SplitRule { final Map<String, int> shares; }        // 1, 2, 0.5→ use ints

/// Returns memberId → owedMinor, summing exactly to [totalMinor], or throws
/// [SplitError] (e.g. exact amounts don't add up, no members, zero weights).
Map<String, int> computeShares(int totalMinor, SplitRule rule);
```

- **Equal:** `base = total ~/ n`, `remainder = total % n`. The first `remainder`
  members, **sorted by member id**, get `base + 1`. Sorting by id rather than
  by input order means every device computes the same shares for the same
  expense. So 100000 ÷ 3 gives 33334 / 33333 / 33333.
- **Percent and shares** use the largest-remainder method:
  1. Compute the exact quota for each member, `total × w / Σw`, using integers
     only: `total * w` fits in an `int` for any realistic amount. Assert
     `total < 2^53 / maxWeight`.
  2. Floor each quota.
  3. Hand the leftover units to the largest fractional remainders, and break
     ties by member id.
  4. Percent must sum to 10000 bp, or it is a `SplitError`.
- **Exact:** the amounts must sum to the total exactly. On a mismatch the error
  carries `diffMinor`, so the UI can show "₹50 left to assign".
- A member with 0 owed is allowed: they're in the group but not in this
  expense. Zero shares are dropped from the output.
- **Shares input:** whole numbers only (1, 2, 3). Half-shares are rare and would
  complicate the input. Revisit if users ask.

**Tests** (`test/split_test.dart`, written **before** the engine):
- A table of equal-split cases: 1000/3, 1/3, 0 members (error), and 1 member.
- Property test with a seeded random generator, 10k cases: every mode sums
  exactly to the total, every share is ≥ 0, and the output doesn't change when
  the input map order changes.
- Percent rounding: 33.33/33.33/33.34 on ₹100.

## Fix the amount parser first

`record_form_page.dart` parses with `int.parse(text) * 100`, so it accepts only
whole units. Splitting ₹100.50 needs decimals. Replace it with
`parseMoneyMinor(String, CurrencyOption)` in `lib/core/currency.dart`:

- Accept the locale's decimal separator.
- Use at most the currency's minor digits.
- Never go through `double`. Split the string on the separator and combine the
  integer parts.

Unit-test it. This changes behaviour for every record, so call it out in the
CHANGELOG under Changed: "amounts accept decimals".

## Form changes (`lib/features/records/ui/record_form_page.dart`)

Only for `RecordType.expense`, and only when signed in with at least one group:

```text
Amount      [ 1000          ]
Description [ Dinner        ]
Category    (chips)
┌ Split with group ─────────────────────── [ toggle ] ┐   ← AnimatedSize, like the loan block
│ Group    [ Friends ▾ ]                                │
│ Paid by  [ You ▾ ]                                    │
│ Split    Equally among 5 · you owe ₹200      [Edit ›] │
└───────────────────────────────────────────────────────┘
Date        [ Today ]
```

- **Defaults when the toggle turns on:** the last-used group (stored in
  SharedPreferences), paid by you, equal split, every active member included.
- Under the toggle, "Split" is one summary line that updates live as the amount
  changes.
- **Edit ›** opens a `split_editor_sheet.dart` (`AppSheet`):
  - Four modes in a segmented control: Equal, Exact, %, Shares.
  - One row per member, with a checkbox (Equal) or a numeric field (the other modes).
  - A live footer: "₹50 left to assign" or "Adds up ✔".
  - Done stays disabled until `computeShares` succeeds.
- Opening the form from a group's FAB presets the group, with the toggle on.
- **Editing a group-mirrored record:**
  - The form loads the expense and shares through `groupExpenseId`.
  - The amount, date, payer and split are editable, and they save through the group path.
  - The category stays local.
  - **Delete** becomes "Delete for everyone", behind `confirmDestructive`
    with that wording.
  - The form shows "Edited by Ali · 2h ago" when `updatedByMemberId` isn't you.

## Saving (`database.dart`)

```dart
Future<void> saveGroupExpense({
  required GroupExpensesCompanion expense,   // id generated client-side (uuid v4)
  required Map<String, int> shares,
  required String myMemberId,
  String? localCategoryId,
});
```

It runs as **one** drift transaction:
1. Upsert the `GroupExpenses` row.
2. Replace its `ExpenseShares`.
3. Call `applyGroupExpense` (from Phase 6), which writes or updates **your**
   mirrored `Records` row. Keep `localCategoryId` if one was chosen.
4. Enqueue the `PendingOps(upsertExpense)` entry.

After commit, call `GroupSyncService.drain()`. The UI pops immediately. The local
write is the source of truth until the server confirms.

**Paid by someone else, and you're not in the split:** the expense is saved and
synced, but no mirror is created (your share is 0). The form explains this:
"You're not in this split — it won't appear in your spending."

## Exit criteria

- [ ] `split_test.dart` and the parser tests pass, including the property test.
- [ ] Device check: ₹1000 split equally 5 ways (3 placeholders). A's Records
      shows ₹200. A's Home balance drops ₹1000. The group shows "you're owed ₹800".
- [ ] Exact split ₹200/₹300/₹500 saves. ₹200/₹300/₹450 blocks Done, showing "₹50 left".
- [ ] Editing from the Records screen and from the group screen produces the
      same server row, and the mirror follows.
- [ ] `/ui-check` on the form and the split editor sheet.
