import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/haptics.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../money/ui/money_common.dart';
import '../../money/ui/payment_drawer.dart';
import '../../shared/island/island.dart';

/// Loan writes shared by the Money board, the loan detail page and the Person
/// page. Each captures the database and the island up front: a swiped row is
/// gone from the tree by the time its undo runs, so nothing here may touch the
/// caller's `ref` after the first await.

/// Marks [loan] returned (lent) / repaid (borrowed) and offers island undo.
Future<void> markLoanSettledWithUndo(WidgetRef ref, RecordRow loan) async {
  final db = ref.read(databaseProvider);
  final island = ref.read(islandProvider.notifier);
  await db.markLoanReturned(loan.id, returned: true);
  AppHaptics.success();
  final lent = loan.type == RecordType.loanGiven;
  island.showUndo(
    '${lent ? 'Returned' : 'Repaid'} · ${loanPersonName(loan)}',
    () => db.markLoanReturned(loan.id, returned: false),
  );
}

/// Opens the repayment drawer for [loan], saves the instalment and offers
/// island undo (which deletes exactly that instalment; the loan re-opens if
/// the instalment had settled it, see `deleteLoanPayment`).
Future<void> addLoanRepayment(
  BuildContext context,
  WidgetRef ref,
  RecordRow loan, {
  required int outstandingMinor,
}) async {
  final db = ref.read(databaseProvider);
  final island = ref.read(islandProvider.notifier);
  final currency = ref.read(currencyProvider);
  final lent = loan.type == RecordType.loanGiven;
  final name = loanPersonName(loan);
  final input = await showPaymentDrawer(
    context,
    title: lent
        ? (loanHasPerson(loan) ? 'Money back from $name' : 'Money back')
        : (loanHasPerson(loan) ? 'Pay back $name' : 'Pay back'),
    currency: currency,
    suggestedMinor: outstandingMinor,
    saveLabel: 'Save repayment',
  );
  if (input == null) return;
  await db.addLoanPayment(
    loanId: loan.id,
    amountMinor: input.amountMinor,
    note: input.note,
    paidAt: input.paidAt,
  );
  AppHaptics.success();
  final added =
      await (db.select(db.loanPayments)
            ..where((p) => p.loanId.equals(loan.id))
            ..orderBy([(p) => OrderingTerm.desc(p.createdAt)])
            ..limit(1))
          .getSingleOrNull();
  final label = 'Repayment ${formatMoney(input.amountMinor, currency)} · $name';
  if (added == null) {
    island.showSaved(label);
  } else {
    island.showUndo(label, () => db.deleteLoanPayment(added.id));
  }
}

/// Deletes one instalment with island undo. Undo re-adds the same amount,
/// note and date (a new row; nothing references instalment ids).
Future<void> deleteLoanRepaymentWithUndo(
  WidgetRef ref,
  LoanPayment payment,
) async {
  final db = ref.read(databaseProvider);
  final island = ref.read(islandProvider.notifier);
  final currency = ref.read(currencyProvider);
  await db.deleteLoanPayment(payment.id);
  island.showUndo(
    'Repayment ${formatMoney(payment.amountMinor, currency)} deleted',
    () => db.addLoanPayment(
      loanId: payment.loanId,
      amountMinor: payment.amountMinor,
      note: payment.note,
      paidAt: payment.paidAt,
    ),
  );
}
