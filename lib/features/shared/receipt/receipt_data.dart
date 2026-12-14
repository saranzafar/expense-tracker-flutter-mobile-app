import '../../../core/currency.dart';
import '../../../data/database.dart';
import '../../money/ui/money_common.dart' show loanOutstanding;

/// What a statement is about.
enum ReceiptKind { loanGiven, loanTaken, project }

/// One instalment line on a statement.
class ReceiptLine {
  const ReceiptLine({
    required this.date,
    required this.amountMinor,
    this.highlight = false,
  });

  final DateTime date;
  final int amountMinor;

  /// The instalment the user asked to share; drawn bolder on the card.
  final bool highlight;
}

/// Everything a shared statement shows, as plain values.
///
/// Built by [ReceiptData.loan] / [ReceiptData.project], rendered by
/// `ReceiptCard` and worded by `receiptText`. All arithmetic lives here, so
/// the image and the text can never disagree. Money is minor units.
///
/// Deliberately no "payment successful" wording and no transaction id: this
/// is a statement of what is recorded in the app, not a bank slip. [reference]
/// is a short label cut from the row's uuid, only so two statements can be told
/// apart.
class ReceiptData {
  const ReceiptData({
    required this.kind,
    required this.name,
    required this.principalMinor,
    required this.lines,
    required this.paidMinor,
    required this.remainingMinor,
    required this.extraMinor,
    required this.issuedAt,
    required this.reference,
    required this.currency,
    this.settled = false,
    this.dueAt,
    this.startedAt,
    this.note,
    this.issuer = '',
    this.instalmentNumber,
  });

  final ReceiptKind kind;

  /// The counterparty (loans) or the project name.
  final String name;

  /// Loan principal, or the project total.
  final int principalMinor;
  final List<ReceiptLine> lines;
  final int paidMinor;

  /// Never negative, zero once settled.
  final int remainingMinor;

  /// Paid beyond the principal, never negative.
  final int extraMinor;

  /// A loan closed by the user, or a project marked complete.
  final bool settled;
  final DateTime? dueAt;
  final DateTime? startedAt;
  final DateTime issuedAt;
  final String reference;
  final CurrencyOption currency;

  /// The loan's own description. Instalment notes are never included: they
  /// are often private ("for the wedding").
  final String? note;

  /// The sender's display name, empty when unset.
  final String issuer;

  /// 1-based number of the single instalment this statement was cut at, or
  /// null for a whole-loan / whole-project statement.
  final int? instalmentNumber;

  bool get isLoan => kind != ReceiptKind.project;

  /// The direction line, from the sender's point of view.
  String get heading => switch (kind) {
    ReceiptKind.loanGiven => 'You owe me',
    ReceiptKind.loanTaken => 'I owe you',
    ReceiptKind.project => 'Project statement',
  };

  String get principalLabel => switch (kind) {
    ReceiptKind.loanGiven => 'Lent',
    ReceiptKind.loanTaken => 'Borrowed',
    ReceiptKind.project => 'Project total',
  };

  String get paidLabel => kind == ReceiptKind.project ? 'Paid' : 'Paid back';

  /// A loan closed by hand with money still unpaid (forgiven early); 0 when
  /// repayments covered it. Lets the statement say so instead of implying a
  /// full repayment.
  /// Only when instalments were logged and the loan was then closed early.
  /// A loan marked returned with no instalments was returned in one go (the
  /// one-tap "Mark returned"), so nothing is reported as unpaid.
  int get closedShortMinor =>
      settled && kind != ReceiptKind.project && paidMinor > 0
      ? _clamp(principalMinor - paidMinor)
      : 0;

  String? get statusLabel =>
      settled ? (kind == ReceiptKind.project ? 'Completed' : 'Settled') : null;

  /// A loan statement. [payments] are every instalment on [loan]; when
  /// [focusPaymentId] names one, the statement is cut at that instalment
  /// (what was paid and what remained right after it).
  factory ReceiptData.loan({
    required RecordRow loan,
    required List<LoanPayment> payments,
    required CurrencyOption currency,
    required DateTime issuedAt,
    String issuer = '',
    String? focusPaymentId,
  }) {
    final sorted = [...payments]..sort(_byPaid);
    final cut = _cut(sorted, focusPaymentId, (p) => p.id);
    final shown = sorted.sublist(0, cut.count);
    final paid = shown.fold<int>(0, (s, p) => s + p.amountMinor);
    final isLast = cut.count == sorted.length;
    final settled = loan.returned && isLast;
    final remaining = cut.focused && !isLast
        ? _clamp(loan.amountMinor - paid)
        : (settled ? 0 : loanOutstanding(loan, paid));
    final desc = loan.description?.trim();
    return ReceiptData(
      kind: loan.type == RecordType.loanGiven
          ? ReceiptKind.loanGiven
          : ReceiptKind.loanTaken,
      name: _loanName(loan),
      principalMinor: loan.amountMinor,
      lines: [
        for (var i = 0; i < shown.length; i++)
          ReceiptLine(
            date: shown[i].paidAt,
            amountMinor: shown[i].amountMinor,
            highlight: cut.focused && i == shown.length - 1,
          ),
      ],
      paidMinor: paid,
      remainingMinor: remaining,
      extraMinor: _clamp(paid - loan.amountMinor),
      settled: settled,
      dueAt: settled ? null : loan.expectedReturnAt,
      startedAt: loan.occurredAt,
      issuedAt: issuedAt,
      reference: shortReference(
        cut.focused ? sorted[cut.count - 1].id : loan.id,
      ),
      currency: currency,
      note: desc == null || desc.isEmpty ? null : desc,
      issuer: issuer.trim(),
      instalmentNumber: cut.focused ? cut.count : null,
    );
  }

  /// A project statement; same [focusPaymentId] rule as [ReceiptData.loan].
  factory ReceiptData.project({
    required ProjectRow project,
    required List<ProjectPaymentRow> payments,
    required CurrencyOption currency,
    required DateTime issuedAt,
    String issuer = '',
    String? focusPaymentId,
  }) {
    final sorted = [...payments]..sort(_byPaid);
    final cut = _cut(sorted, focusPaymentId, (p) => p.id);
    final shown = sorted.sublist(0, cut.count);
    final paid = shown.fold<int>(0, (s, p) => s + p.amountMinor);
    final desc = project.description?.trim();
    return ReceiptData(
      kind: ReceiptKind.project,
      name: project.name.trim().isEmpty ? 'Project' : project.name.trim(),
      principalMinor: project.totalAmountMinor,
      lines: [
        for (var i = 0; i < shown.length; i++)
          ReceiptLine(
            date: shown[i].paidAt,
            amountMinor: shown[i].amountMinor,
            highlight: cut.focused && i == shown.length - 1,
          ),
      ],
      paidMinor: paid,
      remainingMinor: _clamp(project.totalAmountMinor - paid),
      extraMinor: _clamp(paid - project.totalAmountMinor),
      settled: project.completedAt != null && cut.count == sorted.length,
      dueAt: project.endDate,
      startedAt: project.startDate,
      issuedAt: issuedAt,
      reference: shortReference(
        cut.focused ? sorted[cut.count - 1].id : project.id,
      ),
      currency: currency,
      note: desc == null || desc.isEmpty ? null : desc,
      issuer: issuer.trim(),
      instalmentNumber: cut.focused ? cut.count : null,
    );
  }
}

/// First 8 characters of a uuid, upper-case, without dashes. A label to tell
/// two statements apart, not an identifier anyone can verify.
String shortReference(String id) {
  final clean = id.replaceAll('-', '').toUpperCase();
  return clean.length <= 8 ? clean : clean.substring(0, 8);
}

int _clamp(int v) => v > 0 ? v : 0;

String _loanName(RecordRow loan) {
  final cp = loan.counterparty?.trim();
  if (cp != null && cp.isNotEmpty) return cp;
  return loan.type == RecordType.loanGiven ? 'Loan given' : 'Loan taken';
}

int _byPaid(dynamic a, dynamic b) {
  final c = (a.paidAt as DateTime).compareTo(b.paidAt as DateTime);
  return c != 0
      ? c
      : (a.createdAt as DateTime).compareTo(b.createdAt as DateTime);
}

/// How many of [sorted] a statement shows, and whether it was cut at one.
({int count, bool focused}) _cut<T>(
  List<T> sorted,
  String? focusId,
  String Function(T) idOf,
) {
  if (focusId == null) return (count: sorted.length, focused: false);
  final i = sorted.indexWhere((p) => idOf(p) == focusId);
  return i < 0
      ? (count: sorted.length, focused: false)
      : (count: i + 1, focused: true);
}
