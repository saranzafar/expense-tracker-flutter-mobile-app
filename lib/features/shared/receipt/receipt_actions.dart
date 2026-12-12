import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import 'receipt_data.dart';
import 'receipt_share.dart';

/// Opens the share preview for a loan, or for one instalment of it when
/// [focusPaymentId] is given. Reads currency, "today" and the sender's name
/// at tap time.
Future<void> shareLoanStatement(
  BuildContext context,
  WidgetRef ref, {
  required RecordRow loan,
  required List<LoanPayment> payments,
  String? focusPaymentId,
}) => showReceiptPreview(
  context,
  ref,
  ReceiptData.loan(
    loan: loan,
    payments: payments,
    currency: ref.read(currencyProvider),
    issuedAt: ref.read(clockProvider)(),
    issuer: ref.read(displayNameProvider),
    focusPaymentId: focusPaymentId,
  ),
);

/// Same for a project and its payments.
Future<void> shareProjectStatement(
  BuildContext context,
  WidgetRef ref, {
  required ProjectRow project,
  required List<ProjectPaymentRow> payments,
  String? focusPaymentId,
}) => showReceiptPreview(
  context,
  ref,
  ReceiptData.project(
    project: project,
    payments: payments,
    currency: ref.read(currencyProvider),
    issuedAt: ref.read(clockProvider)(),
    issuer: ref.read(displayNameProvider),
    focusPaymentId: focusPaymentId,
  ),
);
