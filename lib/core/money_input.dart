import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'currency.dart';

/// Shared plumbing for every amount `TextField`, so they all parse through
/// [parseMoneyMinor] instead of `int.parse(text) * 100`.

TextInputType moneyKeyboard(CurrencyOption c) =>
    TextInputType.numberWithOptions(decimal: c.decimals > 0);

/// Digits, plus one `.` or `,` and at most `decimals` fraction digits.
List<TextInputFormatter> moneyInputFormatters(CurrencyOption c) {
  if (c.decimals == 0) return [FilteringTextInputFormatter.digitsOnly];
  final re = RegExp('^\\d*[.,]?\\d{0,${c.decimals}}\$');
  return [
    TextInputFormatter.withFunction(
      (old, next) => re.hasMatch(next.text) ? next : old,
    ),
  ];
}

/// Text for an edit field. Whole amounts show no fraction ("100"), the rest
/// show two digits ("100.50").
String minorToInputText(int minor, CurrencyOption c) {
  final whole = minor ~/ 100;
  final frac = minor % 100;
  if (frac == 0) return '$whole';
  return '$whole.${frac.toString().padLeft(2, '0')}';
}

/// Validator for a required, positive amount.
FormFieldValidator<String> moneyValidator(CurrencyOption c) => (v) {
      final n = parseMoneyMinor(v ?? '', c);
      if (n == null || n <= 0) return 'Enter a valid amount';
      return null;
    };
