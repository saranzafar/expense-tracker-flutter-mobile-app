import 'package:flutter/material.dart';

import '../../../core/currency.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/rolling_money.dart';

/// Keys of the amount keypad. Digits are '0'–'9'; the rest are named.
abstract final class KeypadKeys {
  static const doubleZero = '00';
  static const decimal = '.';
  static const backspace = 'del';
  static const clear = 'clear';
}

/// Most whole-unit digits the keypad accepts. 10 digits is ten billion in
/// any currency here, far past a personal ledger, and well inside what
/// [parseMoneyMinor] and [formatMoney] handle exactly.
const int kMaxWholeDigits = 10;

/// Applies one keypad press to the typed text, the way a calculator would.
///
/// The text is what [parseMoneyMinor] reads, so it never holds anything that
/// would not parse: no second separator, no more fraction digits than
/// [CurrencyOption.decimals] (none for PKR and JPY, so there is no decimal
/// key), no leading zeros. A refused press returns [text] unchanged.
/// No doubles anywhere: the amount is only ever this string or int minor
/// units.
String applyKeypadKey(String text, String key, CurrencyOption currency) {
  if (key == KeypadKeys.clear) return '';
  if (key == KeypadKeys.backspace) {
    return text.isEmpty ? text : text.substring(0, text.length - 1);
  }
  final dot = text.indexOf('.');
  if (key == KeypadKeys.decimal) {
    if (currency.decimals == 0 || dot >= 0) return text;
    return text.isEmpty ? '0.' : '$text.';
  }
  if (key != KeypadKeys.doubleZero && !RegExp(r'^\d$').hasMatch(key)) {
    return text;
  }
  var out = text;
  for (final ch in key.split('')) {
    final d = out.indexOf('.');
    if (d >= 0) {
      if (out.length - d - 1 >= currency.decimals) break;
      out = '$out$ch';
    } else if (out == '0' || out.isEmpty) {
      // "0" then "5" is "5"; "00" on an empty amount stays empty.
      out = ch == '0' ? (out.isEmpty && key == KeypadKeys.doubleZero ? '' : '0') : ch;
    } else {
      if (out.length >= kMaxWholeDigits) break;
      out = '$out$ch';
    }
  }
  return out;
}

/// Height of one keypad key. The visual key is the target: well over 48dp.
const double _kKeyHeight = 52;

/// The big amount at the top of the record drawer. Digits roll as you type.
///
/// [text] is the raw typed text (what [applyKeypadKey] builds), kept on the
/// widget so tests and semantics read exactly what was entered.
class AmountDisplay extends StatelessWidget {
  const AmountDisplay({
    super.key,
    required this.text,
    required this.currency,
  });

  final String text;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context) {
    final minor = parseMoneyMinor(text, currency) ?? 0;
    final empty = minor == 0;
    return Semantics(
      label: 'Amount',
      value: empty ? 'empty' : formatMoney(minor, currency),
      liveRegion: true,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: RollingMoney(
          minor: minor,
          currency: currency,
          // An input is never masked: hiding what you are typing helps no one.
          hidden: false,
          color: empty ? context.palette.labelTertiary : context.palette.label,
        ),
      ),
    );
  }
}

/// A 4×3 calculator keypad. The bottom-left key is "." for currencies with
/// fraction digits and "00" for whole-unit ones (PKR, JPY). Backspace clears
/// everything on long-press.
class AmountKeypad extends StatelessWidget {
  const AmountKeypad({
    super.key,
    required this.currency,
    required this.onKey,
  });

  final CurrencyOption currency;
  final ValueChanged<String> onKey;

  @override
  Widget build(BuildContext context) {
    final corner =
        currency.decimals > 0 ? KeypadKeys.decimal : KeypadKeys.doubleZero;
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
    ];
    Widget row(List<String> keys) => Row(
          children: [
            for (var i = 0; i < keys.length; i++) ...[
              if (i > 0) const SizedBox(width: AppSpacing.sm),
              Expanded(child: _Key(keyValue: keys[i], onKey: onKey)),
            ],
          ],
        );
    return Column(
      children: [
        for (final r in rows) ...[
          row(r),
          const SizedBox(height: AppSpacing.sm),
        ],
        row([corner, '0', KeypadKeys.backspace]),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.keyValue, required this.onKey});
  final String keyValue;
  final ValueChanged<String> onKey;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isDel = keyValue == KeypadKeys.backspace;
    final label = switch (keyValue) {
      KeypadKeys.backspace => 'Delete',
      KeypadKeys.decimal => 'Decimal point',
      KeypadKeys.doubleZero => 'Double zero',
      _ => keyValue,
    };
    // excludeSemantics drops the InkWell's own actions, so the node carries
    // them itself: without these a screen reader cannot press a key.
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: () => onKey(keyValue),
      onLongPress: isDel ? () => onKey(KeypadKeys.clear) : null,
      child: Material(
        color: p.fill,
        borderRadius: BorderRadius.circular(AppRadii.inner),
        child: InkWell(
          key: ValueKey('key-$keyValue'),
          borderRadius: BorderRadius.circular(AppRadii.inner),
          onTap: () => onKey(keyValue),
          onLongPress: isDel ? () => onKey(KeypadKeys.clear) : null,
          child: SizedBox(
            height: _kKeyHeight,
            child: Center(
              child: isDel
                  ? Icon(AppIcons.backspace,
                      size: AppIconSize.md, color: p.label)
                  : Text(
                      keyValue,
                      style: AppTextStyles.title.copyWith(color: p.label),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
