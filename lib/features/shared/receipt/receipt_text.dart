import 'package:intl/intl.dart';

import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import 'receipt_data.dart';

/// The statement as plain text, for the share sheet and as the image caption.
///
/// Neutral wording: exact amounts and dates, no pressure. Right-to-left names
/// are wrapped in Unicode isolates so they cannot reorder the neighbouring
/// English and numbers in a chat bubble.
String receiptText(ReceiptData d) {
  String money(int minor) => formatMoney(minor, d.currency);
  final name = isolate(d.name);
  final b = <String>['Xpense Tracker statement'];

  switch (d.kind) {
    case ReceiptKind.loanGiven:
      b.add(d.settled
          ? '$name has settled this loan of ${money(d.principalMinor)}.'
          : 'You owe me ${money(d.remainingMinor)} (lent to $name).');
    case ReceiptKind.loanTaken:
      b.add(d.settled
          ? 'I have settled this loan of ${money(d.principalMinor)} from $name.'
          : 'I owe you ${money(d.remainingMinor)} (borrowed from $name).');
    case ReceiptKind.project:
      b.add('Project: $name');
  }

  if (d.instalmentNumber != null) {
    b.add('Statement up to instalment ${d.instalmentNumber}.');
  }
  final started = d.startedAt == null ? '' : ' on ${formatDate(d.startedAt!)}';
  b.add('${d.principalLabel}: ${money(d.principalMinor)}$started');
  for (final l in d.lines) {
    b.add('${d.paidLabel} ${formatDate(l.date)}: ${money(l.amountMinor)}');
  }
  if (d.lines.isEmpty) b.add('Nothing paid yet.');
  b.add('Total paid: ${money(d.paidMinor)}');
  if (d.extraMinor > 0) {
    b.add('Paid beyond the amount: ${money(d.extraMinor)}');
  }
  if (d.closedShortMinor > 0) {
    b.add('Closed with ${money(d.closedShortMinor)} not repaid');
  }
  b.add('Remaining: ${money(d.remainingMinor)}');
  if (d.statusLabel != null) b.add('Status: ${d.statusLabel}');
  if (d.dueAt != null) b.add('Due: ${formatDate(d.dueAt!)}');
  b.add('Issued ${formatDate(d.issuedAt)}. Ref ${d.reference}.');
  return b.join('\n');
}

/// [s] wrapped in first-strong isolate marks when it contains right-to-left
/// characters, otherwise unchanged.
String isolate(String s) => Bidi.hasAnyRtl(s)
    ? '${String.fromCharCode(0x2068)}$s${String.fromCharCode(0x2069)}'
    : s;
