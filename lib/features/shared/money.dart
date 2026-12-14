import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/currency.dart';
import '../../core/widgets/money_text.dart';
import '../../core/widgets/rolling_money.dart';
import '../../data/settings_repo.dart';
import '../cat/ui/cat_perch.dart';

export '../../core/widgets/money_text.dart' show MoneyTone;

/// [RollingMoney] wired to the app's settings: hidden follows
/// `balanceHiddenProvider`, the currency follows `currencyProvider` unless
/// [currency] is given (a group in another currency).
class AppRollingMoney extends ConsumerWidget {
  const AppRollingMoney({
    super.key,
    required this.minor,
    this.currency,
    this.style,
    this.color,
    this.showPlus = false,
    this.semanticsPrefix,
  });

  final int minor;
  final CurrencyOption? currency;
  final TextStyle? style;
  final Color? color;
  final bool showPlus;
  final String? semanticsPrefix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Every figure keeps the cat off it (see CatPerch).
    return CatPerch.keepOut(
      child: RollingMoney(
        minor: minor,
        currency: currency ?? ref.watch(currencyProvider),
        hidden: ref.watch(balanceHiddenProvider),
        style: style,
        color: color,
        showPlus: showPlus,
        semanticsPrefix: semanticsPrefix,
      ),
    );
  }
}

/// [MoneyText] wired to the app's settings (see [AppRollingMoney]).
class AppMoneyText extends ConsumerWidget {
  const AppMoneyText({
    super.key,
    required this.minor,
    this.tone = MoneyTone.neutral,
    this.currency,
    this.showSign = true,
    this.style,
    this.textAlign,
  });

  final int minor;
  final MoneyTone tone;
  final CurrencyOption? currency;
  final bool showSign;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return CatPerch.keepOut(
      child: MoneyText(
        minor: minor,
        tone: tone,
        currency: currency ?? ref.watch(currencyProvider),
        hidden: ref.watch(balanceHiddenProvider),
        showSign: showSign,
        style: style,
        textAlign: textAlign,
      ),
    );
  }
}
