import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/providers.dart';
import '../../shared/app_sheet.dart';
import '../data/group_providers.dart';

/// "800" or "800.50": the text field's starting value for [minor].
String moneyFieldText(int minor) {
  final whole = minor ~/ 100;
  final frac = minor % 100;
  if (frac == 0) return '$whole';
  return '$whole.${frac.toString().padLeft(2, '0')}';
}

Future<bool?> showSettleUpSheet(
  BuildContext context, {
  required String groupId,
  required String fromId,
  required String toId,
  required String fromName,
  required String toName,
  required int amountMinor,
  required CurrencyOption currency,
}) =>
    AppSheet.show<bool>(
      context,
      builder: (_) => SettleUpSheet(
        groupId: groupId,
        fromId: fromId,
        toId: toId,
        fromName: fromName,
        toName: toName,
        amountMinor: amountMinor,
        currency: currency,
      ),
    );

/// Records "[fromName] paid [toName]". Prefilled with the whole debt, editable
/// down for a part payment.
class SettleUpSheet extends ConsumerStatefulWidget {
  const SettleUpSheet({
    super.key,
    required this.groupId,
    required this.fromId,
    required this.toId,
    required this.fromName,
    required this.toName,
    required this.amountMinor,
    required this.currency,
  });

  final String groupId, fromId, toId, fromName, toName;
  final int amountMinor;
  final CurrencyOption currency;

  @override
  ConsumerState<SettleUpSheet> createState() => _SettleUpSheetState();
}

class _SettleUpSheetState extends ConsumerState<SettleUpSheet> {
  late final _amount =
      TextEditingController(text: moneyFieldText(widget.amountMinor));
  DateTime _date = DateTime.now();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _save() async {
    final minor = parseMoneyMinor(_amount.text, widget.currency);
    if (minor == null || minor <= 0) {
      setState(() => _error = 'Enter an amount');
      return;
    }
    if (minor > widget.amountMinor) {
      setState(() => _error =
          'More than the ${formatMoney(widget.amountMinor, widget.currency)} owed');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    await ref.read(databaseProvider).recordSettlement(
          groupId: widget.groupId,
          fromMemberId: widget.fromId,
          toMemberId: widget.toId,
          amountMinor: minor,
          occurredAt: _date,
        );
    AppHaptics.success();
    ref.read(groupSyncServiceProvider).drain(force: true);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          AppSpacing.xl, AppSpacing.xs, AppSpacing.xl, AppSpacing.xl + bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Settle up', style: AppTextStyles.title.copyWith(color: p.label)),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Flexible(
                child: Text(widget.fromName,
                    style: AppTextStyles.body.copyWith(color: p.labelSecondary)),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                child: Icon(AppIcons.arrowForward, size: AppIconSize.sm),
              ),
              Flexible(
                child: Text(widget.toName,
                    style: AppTextStyles.body.copyWith(color: p.labelSecondary)),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            style: AppTextStyles.amountInput.copyWith(color: p.label),
            decoration: InputDecoration(
              labelText: 'Amount (${widget.currency.code})',
              helperText:
                  'Owed: ${formatMoney(widget.amountMinor, widget.currency)}. Lower it for a part payment.',
              errorText: _error,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ListTile(
            contentPadding: EdgeInsets.zero,
            minVerticalPadding: AppSpacing.sm,
            leading: const Icon(AppIcons.calendar),
            title: Text(formatDate(_date)),
            subtitle: const Text('Date paid'),
            onTap: _pickDate,
          ),
          const SizedBox(height: AppSpacing.md),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: p.accent,
                foregroundColor: p.onAccent,
                minimumSize: const Size(0, AppSpacing.tapTarget),
              ),
              onPressed: _busy ? null : _save,
              child: const Text('Record payment'),
            ),
          ),
        ],
      ),
    );
  }
}
