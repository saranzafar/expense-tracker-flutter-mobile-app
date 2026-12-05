import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../currency.dart';
import '../motion.dart';
import '../theme.dart';

/// The mask shown instead of an amount while balances are hidden.
const String kHiddenAmountMask = '••••';

/// Formats [minor] for display: "− " for negatives, optional "+ " for
/// positives. Never hands a negative to [formatMoney].
String formatRollingAmount(
  int minor,
  CurrencyOption currency, {
  bool showPlus = false,
}) {
  final s = formatMoney(minor.abs(), currency);
  if (minor < 0) return '− $s';
  if (showPlus && minor > 0) return '+ $s';
  return s;
}

/// A hero/summary amount whose digits roll in vertical columns.
///
/// Each digit is a column 0–9 that moves on [AppSprings.number]. Columns are
/// matched from the right, so the ones digit stays the ones digit when the
/// number gains a place. When the value rises the text flashes
/// `palette.positive`, when it falls `palette.negative`, then fades back to
/// [color] over ~600ms.
///
/// `core/` cannot read providers, so the caller passes [hidden] and
/// [currency]; `features/shared/money.dart` has the wrapper that reads
/// `balanceHiddenProvider` and `currencyProvider`.
///
/// Reduced motion: no roll and no flash, the text cross-fades in 100ms.
class RollingMoney extends StatefulWidget {
  const RollingMoney({
    super.key,
    required this.minor,
    required this.currency,
    required this.hidden,
    this.style,
    this.color,
    this.showPlus = false,
    this.semanticsPrefix,
  });

  final int minor;
  final CurrencyOption currency;
  final bool hidden;

  /// Defaults to `AppTextStyles.heroMoney`.
  final TextStyle? style;

  /// Base colour the flash fades back to. Defaults to `palette.label`.
  final Color? color;
  final bool showPlus;

  /// Spoken before the amount, e.g. "Available balance".
  final String? semanticsPrefix;

  /// How long the rise/fall flash takes to fade back to the base colour.
  static const flashDuration = Duration(milliseconds: 600);

  /// The reduced-motion cross-fade.
  static const reducedDuration = Duration(milliseconds: 100);

  @override
  State<RollingMoney> createState() => _RollingMoneyState();
}

class _RollingMoneyState extends State<RollingMoney>
    with SingleTickerProviderStateMixin {
  // Not `late`-lazy: a hidden or reduced-motion amount never reads it, and
  // creating it first in dispose() would look up an inactive ancestor.
  late final AnimationController _flash;

  @override
  void initState() {
    super.initState();
    _flash = AnimationController(
      vsync: this,
      duration: RollingMoney.flashDuration,
    );
  }

  /// +1 rose, -1 fell, 0 none yet.
  int _direction = 0;

  @override
  void didUpdateWidget(covariant RollingMoney oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.minor != widget.minor &&
        oldWidget.currency.code == widget.currency.code &&
        !widget.hidden &&
        !MediaQuery.disableAnimationsOf(context)) {
      _direction = widget.minor > oldWidget.minor ? 1 : -1;
      _flash.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final base = widget.color ?? p.label;
    final style = (widget.style ?? AppTextStyles.heroMoney).copyWith(
      color: base,
    );
    final text = formatRollingAmount(
      widget.minor,
      widget.currency,
      showPlus: widget.showPlus,
    );
    final spoken = widget.hidden ? 'Amount hidden' : text;
    final label = widget.semanticsPrefix == null
        ? spoken
        : '${widget.semanticsPrefix}, $spoken';
    final reduced = MediaQuery.disableAnimationsOf(context);

    Widget body;
    if (widget.hidden || reduced) {
      final shown = widget.hidden ? kHiddenAmountMask : text;
      body = AnimatedSwitcher(
        duration: RollingMoney.reducedDuration,
        child: Text(
          shown,
          key: ValueKey(shown),
          maxLines: 1,
          softWrap: false,
          style: style,
        ),
      );
    } else {
      final row = _DigitRow(text: text, style: style);
      body = AnimatedBuilder(
        animation: _flash,
        child: row,
        builder: (context, child) {
          final flash = _direction > 0 ? p.positive : p.negative;
          final c = _direction == 0
              ? base
              : Color.lerp(
                  flash,
                  base,
                  Curves.easeOut.transform(_flash.value),
                )!;
          return DefaultTextStyle.merge(
            style: style.copyWith(color: c),
            child: child!,
          );
        },
      );
    }

    return Semantics(
      container: true,
      label: label,
      child: ExcludeSemantics(child: RepaintBoundary(child: body)),
    );
  }
}

/// Lays the formatted amount out as static glyphs plus rolling digit columns.
class _DigitRow extends StatelessWidget {
  const _DigitRow({required this.text, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
      text: TextSpan(text: '0', style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final size = painter.size;
    painter.dispose();

    final chars = text.split('');
    final children = <Widget>[];
    for (var i = 0; i < chars.length; i++) {
      final fromRight = chars.length - 1 - i;
      final ch = chars[i];
      final d = int.tryParse(ch);
      if (d != null) {
        children.add(
          RollingDigit(key: ValueKey('d$fromRight'), digit: d, cellSize: size),
        );
      } else {
        // No style of its own: size and colour come from the
        // DefaultTextStyle the flash drives.
        children.add(
          Text(
            ch,
            key: ValueKey('c$fromRight$ch'),
            maxLines: 1,
            softWrap: false,
          ),
        );
      }
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      textDirection: TextDirection.ltr,
      children: children,
    );
  }
}

/// One rolling column, 0–9, settling on [digit] on [AppSprings.number].
class RollingDigit extends StatefulWidget {
  const RollingDigit({super.key, required this.digit, required this.cellSize});

  final int digit;
  final Size cellSize;

  @override
  State<RollingDigit> createState() => RollingDigitState();
}

class RollingDigitState extends State<RollingDigit>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(
    vsync: this,
    value: widget.digit.toDouble(),
  );

  /// The column's current position (digit index, fractional mid-roll).
  @visibleForTesting
  double get position => _c.value;

  @override
  void didUpdateWidget(covariant RollingDigit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.digit != widget.digit) {
      _c.animateWith(
        SpringSimulation(
          AppSprings.number,
          _c.value,
          widget.digit.toDouble(),
          _c.velocity,
        ),
      );
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.cellSize.height;
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 10; i++)
          SizedBox(
            height: h,
            width: widget.cellSize.width,
            child: Center(child: Text('$i', maxLines: 1, softWrap: false)),
          ),
      ],
    );
    return SizedBox.fromSize(
      size: widget.cellSize,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: 0,
          maxHeight: h * 10,
          child: AnimatedBuilder(
            animation: _c,
            child: column,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, -_c.value.clamp(-0.5, 9.5) * h),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
