# 09 · Balances, settle up, simplify debts

**Goal:** the group shows who owes whom, and you can record a settlement in two
taps. Simplifying debts is optional. Home shows your overall group position in
the slot the mascot used to fill.

**Branch:** `phase/09-balances`

## Balance engine (`lib/core/balances.dart`, pure Dart)

```dart
/// memberId → net minor units. Positive = is owed money. Sums to exactly 0.
Map<String, int> netBalances({
  required List<GroupExpenseLite> expenses,   // paidBy, shares
  required List<SettlementLite> settlements,  // from, to, amount
});

/// Pairwise view: who owes whom, without simplification.
List<Transfer> pairwiseDebts(...);

/// Greedy min-cash-flow. ≤ n−1 transfers, deterministic.
List<Transfer> simplifyDebts(Map<String, int> net);
```

- **Net:** the payer gets +amount, each share gets −owed. A settlement from A to
  B gives A +amount and B −amount.
- **`simplifyDebts`:**
  1. Split members into creditors and debtors.
  2. Sort each side by |amount| descending, then by member id.
  3. Match the head of each side, transfer the smaller amount, and re-insert
     whatever is left.

  The tie-break by member id makes every device show the same plan.
- **`pairwiseDebts`:** for each expense, each sharer owes the payer their share.
  Net it per ordered pair. This is the "what actually happened" view. Settlements
  are netted in too.

**Tests** (`test/balances_test.dart`): a seeded property test over 10k random groups.
- `Σ net == 0`.
- Applying `simplifyDebts` transfers zeroes every balance.
- The number of transfers is ≤ n−1.
- The output is the same when the input order is shuffled.
- Also the classic example of 3 people with circular debts, which collapses to 0 transfers.

## UI (`group_detail_page.dart` → Balances tab)

- At the top, your line: "You're owed ₹800" or "You owe ₹200", coloured, **with
  an icon and a word**, since colour alone isn't enough.
- **Plan list:** `simplifyDebts` output when the group's `simplify_debts` is on,
  otherwise `pairwiseDebts`. Each row reads "Ali → Sara ₹300", and the rows you're
  part of get a **Settle up** button.
- **Settle up** opens an `AppSheet`:
  - The amount is prefilled with the full debt and can be edited down for a partial payment.
  - The date and an optional note are on the sheet too.
  - Save records a `Settlements` row through the outbox, with a `success` haptic
    (one per intent, following the haptics rule).
- A toggle in group settings, "Simplify debts", with a one-line explanation:
  "Fewer payments, but people may pay someone they didn't split with." Only the
  owner can change it, and it is synced as a group field.
- Placeholders show up in the plan as ordinary names. A placeholder can't press
  Settle up, so any member can record a settlement on a placeholder's behalf.

## Home card (the old mascot slot)

`lib/features/home/ui/widgets/groups_summary_card.dart`:
- It shows "Groups · You're owed ₹800 · You owe ₹200", and tapping it opens the
  Groups tab.
- It reads `DashboardStats.groupOwedToYou` / `groupYouOwe` from Phase 6, through
  `.select`, so the card rebuilds alone (the Phase 2 rule).
- It is hidden when you're signed out, or when both values are 0 and you have no groups.
- **It is content, so no glass.** It uses the standard card surface.
- A group in a currency other than the app currency gets a separate line on the
  card. It is never summed into the main figure.

## Exit criteria

- [ ] `balances_test.dart` passes.
- [ ] Two devices: after A's ₹1000 5-way dinner, B settles ₹200. Both see the
      change through Realtime, and A's balance goes up ₹200 while B's goes down ₹200.
- [ ] Turning on Simplify reduces a circular 3-person case to 0 transfers on both devices.
- [ ] The Home card appears, updates live, and disappears on sign-out.
