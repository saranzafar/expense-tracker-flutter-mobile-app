import 'package:flutter/material.dart';

import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/money_input.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/tap_target.dart';
import '../../shared/family_drawer.dart';
import '../../shared/pill_chip.dart';
import 'money_common.dart';

/// What the payment drawer returns: an amount, an optional note and a date.
@immutable
class PaymentInput {
  const PaymentInput({
    required this.amountMinor,
    required this.paidAt,
    this.note,
  });

  final int amountMinor;
  final String? note;
  final DateTime paidAt;
}

/// One-step [FamilyDrawer] for a loan repayment or a project payment.
///
/// [suggestedMinor] (what is still outstanding) becomes a "Full amount"
/// chip. Amounts are parsed by [parseMoneyMinor]: never doubles. The Save
/// button sits in the drawer's pinned action row, above the keyboard and the
/// gesture bar. Completes with null when dismissed.
Future<PaymentInput?> showPaymentDrawer(
  BuildContext context, {
  required String title,
  required CurrencyOption currency,
  int? suggestedMinor,
  String saveLabel = 'Save',
  String noteHint = 'e.g. second instalment',
}) {
  final form = GlobalKey<_PaymentFormState>();
  return showFamilyDrawer<PaymentInput>(
    context,
    semanticsLabel: title,
    steps: [
      FamilyDrawerStep<PaymentInput>(
        title: title,
        builder: (context, c) => _PaymentForm(
          key: form,
          currency: currency,
          suggestedMinor: suggestedMinor,
          noteHint: noteHint,
          onSubmit: c.close,
        ),
        actions: (context, c) => MoneyButton(
          label: saveLabel,
          onPressed: () {
            final v = form.currentState?.submit();
            if (v != null) c.close(v);
          },
        ),
      ),
    ],
  );
}

class _PaymentForm extends StatefulWidget {
  const _PaymentForm({
    super.key,
    required this.currency,
    required this.suggestedMinor,
    required this.noteHint,
    required this.onSubmit,
  });

  final CurrencyOption currency;
  final int? suggestedMinor;
  final String noteHint;
  final ValueChanged<PaymentInput> onSubmit;

  @override
  State<_PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<_PaymentForm> {
  final _formKey = GlobalKey<FormState>();
  // Owned by this State and disposed in dispose(), not when the drawer's
  // future completes: the field is still on screen while the card animates
  // out (CLAUDE.md, the _dependents crash class).
  final _amount = TextEditingController();
  final _note = TextEditingController();
  DateTime _paidAt = DateTime.now();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Validates and returns the input, or null (errors shown inline).
  PaymentInput? submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return null;
    final minor = parseMoneyMinor(_amount.text, widget.currency);
    if (minor == null || minor <= 0) return null;
    final note = _note.text.trim();
    return PaymentInput(
      amountMinor: minor,
      note: note.isEmpty ? null : note,
      paidAt: _paidAt,
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _paidAt,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) setState(() => _paidAt = picked);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = widget.currency;
    final suggested = widget.suggestedMinor;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _amount,
            autofocus: true,
            style: AppTextStyles.amountInput.copyWith(color: p.label),
            decoration: InputDecoration(
              labelText: 'Amount (${c.code})',
              prefixText: '${c.symbol}  ',
              hintText: '0',
            ),
            keyboardType: moneyKeyboard(c),
            inputFormatters: moneyInputFormatters(c),
            validator: moneyValidator(c),
            textInputAction: TextInputAction.next,
          ),
          if (suggested != null && suggested > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: PillChip(
                size: PillSize.compact,
                label: 'Full amount · ${formatMoney(suggested, c)}',
                selected: false,
                onTap: () {
                  AppHaptics.selection();
                  _amount.text = minorToInputText(suggested, c);
                },
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          TextFormField(
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Note (optional)',
              hintText: widget.noteHint,
            ),
            onFieldSubmitted: (_) {
              final v = submit();
              if (v != null) widget.onSubmit(v);
            },
          ),
          const SizedBox(height: AppSpacing.sm),
          TapTarget(
            onTap: _pickDate,
            label: 'Date, ${formatDate(_paidAt)}. Change',
            alignment: AlignmentDirectional.centerStart,
            child: Row(
              children: [
                Icon(
                  AppIcons.calendar,
                  size: AppIconSize.sm,
                  color: p.labelSecondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Text(
                  formatDate(_paidAt),
                  style: AppTextStyles.rowTitle.copyWith(color: p.label),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
