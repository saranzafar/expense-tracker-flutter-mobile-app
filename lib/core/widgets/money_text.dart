import 'package:flutter/material.dart';

import '../currency.dart';
import '../theme.dart';
import 'rolling_money.dart' show kHiddenAmountMask;

/// What an amount means, which decides its sign and colour.
enum MoneyTone {
  /// Money coming to the user: "+", `palette.positive`.
  positive,

  /// Money the user owes, or late: "−", `palette.negative`.
  negative,

  /// An ordinary expense: "−" in ink. Spending is the normal case, not red.
  neutral,

  /// Cash in that isn't the user's to keep (money borrowed): "+" in ink.
  /// Green is reserved for money coming *to* the user; a loan taken is owed.
  inflow,
}

/// A static amount in a list row or a summary, with a semantic sign and colour.
///
/// Colour is never the only signal: positive and negative always carry a sign.
/// [minor] is the magnitude; a negative value is treated by its absolute value
/// (the tone decides the sign). Pass [showSign] false for a bare total in ink.
///
/// `core/` cannot read providers, so the caller passes [hidden] and
/// [currency] (see `features/shared/money.dart`).
class MoneyText extends StatelessWidget {
  const MoneyText({
    super.key,
    required this.minor,
    required this.currency,
    required this.hidden,
    this.tone = MoneyTone.neutral,
    this.showSign = true,
    this.style,
    this.textAlign,
  });

  const MoneyText.positive({
    super.key,
    required this.minor,
    required this.currency,
    required this.hidden,
    this.showSign = true,
    this.style,
    this.textAlign,
  }) : tone = MoneyTone.positive;

  const MoneyText.negative({
    super.key,
    required this.minor,
    required this.currency,
    required this.hidden,
    this.showSign = true,
    this.style,
    this.textAlign,
  }) : tone = MoneyTone.negative;

  const MoneyText.neutral({
    super.key,
    required this.minor,
    required this.currency,
    required this.hidden,
    this.showSign = true,
    this.style,
    this.textAlign,
  }) : tone = MoneyTone.neutral;

  final int minor;
  final CurrencyOption currency;
  final bool hidden;
  final MoneyTone tone;
  final bool showSign;

  /// Defaults to `AppTextStyles.amount`. Its colour is replaced by the tone's.
  final TextStyle? style;
  final TextAlign? textAlign;

  /// The visible text, exposed for callers that need to measure it.
  static String format(
    int minor,
    CurrencyOption currency, {
    MoneyTone tone = MoneyTone.neutral,
    bool showSign = true,
  }) {
    final s = formatMoney(minor.abs(), currency);
    if (!showSign) return s;
    return _plus(tone) ? '+ $s' : '− $s';
  }

  static bool _plus(MoneyTone t) =>
      t == MoneyTone.positive || t == MoneyTone.inflow;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = switch (tone) {
      MoneyTone.positive => p.positive,
      MoneyTone.negative => p.negative,
      MoneyTone.neutral || MoneyTone.inflow => p.label,
    };
    final text = format(minor, currency, tone: tone, showSign: showSign);
    final spoken = !showSign
        ? text
        : '${_plus(tone) ? 'plus' : 'minus'} '
              '${formatMoney(minor.abs(), currency)}';
    return Semantics(
      label: hidden ? 'Amount hidden' : spoken,
      excludeSemantics: true,
      child: Text(
        hidden ? kHiddenAmountMask : text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        textAlign: textAlign,
        style: (style ?? AppTextStyles.amount).copyWith(color: color),
      ),
    );
  }
}
