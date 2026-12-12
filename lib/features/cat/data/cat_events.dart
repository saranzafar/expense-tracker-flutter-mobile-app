/// Turns changes in the ledger into things the cat reacts to.
library;

import 'cat_brain.dart';

/// What a change in this month's totals means to the cat, or null for nothing.
///
/// Only increases count: deleting a record is not news. An expense is "big"
/// when it adds at least 35% of what had already been spent this month; with
/// nothing spent yet there is nothing to compare against, so it is ordinary.
CatEvent? classifyStatsChange({
  required int prevIncomeMinor,
  required int prevExpenseMinor,
  required int incomeMinor,
  required int expenseMinor,
}) {
  if (incomeMinor > prevIncomeMinor) return CatEvent.income;
  final added = expenseMinor - prevExpenseMinor;
  if (added <= 0) return null;
  if (prevExpenseMinor > 0 && added * 100 >= prevExpenseMinor * 35) {
    return CatEvent.bigExpense;
  }
  return CatEvent.recordSaved;
}
