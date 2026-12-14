import 'package:flutter/material.dart';

import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/rolling_money.dart' show kHiddenAmountMask;
import '../../../data/database.dart';

/// Pieces shared by the Money tab, the loan / project detail pages and the
/// Person page. Feature-local on purpose: nothing outside money, loans,
/// projects and people needs them.

/// [minor]'s magnitude formatted, or the privacy mask when amounts are hidden.
/// For secondary amounts ("of 30,000") that are plain text rather than a
/// [MoneyText]: hide-amounts must reach every figure (audit fix #16).
String maskedMoney(int minor, CurrencyOption currency, bool hidden) =>
    hidden ? kHiddenAmountMask : formatMoney(minor.abs(), currency);

/// What is still owed on a loan: `principal − repaid`, clamped at zero, and
/// zero once settled. The same rule as `watchStats`, so a row can never
/// disagree with Home.
int loanOutstanding(RecordRow loan, int repaidMinor) {
  if (loan.returned) return 0;
  final left = loan.amountMinor - repaidMinor;
  return left > 0 ? left : 0;
}

/// Due-date wording for an open loan: "due 2 Sep", or "overdue since 2 Sep"
/// once the due day has passed. Null without a due date or once settled.
/// The word carries the meaning; the caller may also tint it negative.
({String text, bool overdue})? loanDue(RecordRow loan, DateTime now) {
  final due = loan.expectedReturnAt;
  if (due == null || loan.returned) return null;
  final today = DateTime(now.year, now.month, now.day);
  final dueDay = DateTime(due.year, due.month, due.day);
  if (dueDay.isBefore(today)) {
    return (text: 'overdue since ${formatShortDate(due)}', overdue: true);
  }
  return (text: 'due ${formatShortDate(due)}', overdue: false);
}

/// The counterparty as written, or a direction word when it was left blank.
String loanPersonName(RecordRow loan) {
  final cp = loan.counterparty?.trim();
  if (cp != null && cp.isNotEmpty) return cp;
  return loan.type == RecordType.loanGiven ? 'Loan given' : 'Loan taken';
}

bool loanHasPerson(RecordRow loan) =>
    loan.counterparty?.trim().isNotEmpty ?? false;

/// A full-width button: [primary] is the ink fill with card-coloured text
/// (one per screen), otherwise the neutral fill with ink text (brief §1).
class MoneyButton extends StatelessWidget {
  const MoneyButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = true,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bg = primary ? p.primary : p.fill;
    final fg = primary ? p.onPrimary : p.label;
    // Two lines before an ellipsis: at large text scales "Add repayment" or
    // "Record payment" in a half-width button would otherwise read as
    // "Add repaym…". Put side-by-side buttons in an IntrinsicHeight row with
    // stretch so a wrapped label does not leave its neighbour shorter.
    final text = Text(
      label,
      maxLines: 2,
      textAlign: TextAlign.center,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.button.copyWith(color: fg),
    );
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        disabledBackgroundColor: p.fill,
        disabledForegroundColor: p.labelTertiary,
        minimumSize: const Size.fromHeight(AppSpacing.tapTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.inner),
        ),
        elevation: 0,
      ),
      child: icon == null
          ? text
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: AppIconSize.dense, color: fg),
                const SizedBox(width: AppSpacing.tight),
                Flexible(child: text),
              ],
            ),
    );
  }
}

/// A small read-only status chip ("Ongoing", "Delivered", "Overdue",
/// "Groups 1,200"). Neutral fill; [color] only when the word means money or
/// lateness.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    this.color,
    this.icon,
    this.inverted = false,
  });

  final String label;
  final Color? color;
  final IconData? icon;

  /// Ink fill with card text, for the one settled/done state that should
  /// read as finished at a glance.
  final bool inverted;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fg = inverted ? p.onPrimaryContainer : (color ?? p.label);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: inverted ? p.primaryContainer : p.fill,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: AppIconSize.xxs, color: fg),
            const SizedBox(width: AppSpacing.xxs),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(
                color: fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A payment bar: one ink segment per payment, proportional to its share of
/// [totalMinor], with 2px gaps between segments, over a hairline track
/// (brief §6 money: "a segmented payment bar, one segment per payment").
///
/// Painted, not laid out: a project with 30 payments is still one render
/// object. Overpayment is scaled into the track rather than overflowing it.
class SegmentedPaymentBar extends StatelessWidget {
  const SegmentedPaymentBar({
    super.key,
    required this.amounts,
    required this.totalMinor,
    this.thickness = 4,
  });

  final List<int> amounts;
  final int totalMinor;
  final double thickness;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final paid = amounts.fold<int>(0, (a, b) => a + b);
    final scale = totalMinor > paid ? totalMinor : paid;
    final pct = scale == 0 ? 0 : (paid * 100 / scale).round();
    return Semantics(
      label:
          '${amounts.length} '
          '${amounts.length == 1 ? 'payment' : 'payments'}',
      value: '$pct% received',
      child: SizedBox(
        height: thickness,
        width: double.infinity,
        child: CustomPaint(
          painter: _SegmentPainter(
            amounts: amounts,
            scale: scale,
            ink: p.label,
            track: p.hairline,
            gap: AppSpacing.xxs,
          ),
        ),
      ),
    );
  }
}

class _SegmentPainter extends CustomPainter {
  _SegmentPainter({
    required this.amounts,
    required this.scale,
    required this.ink,
    required this.track,
    required this.gap,
  });

  final List<int> amounts;
  final int scale;
  final Color ink;
  final Color track;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = track,
    );
    if (scale <= 0) return;
    final paint = Paint()..color = ink;
    var x = 0.0;
    for (var i = 0; i < amounts.length; i++) {
      final w = size.width * amounts[i] / scale;
      // Leave the gap out of the segment, never out of the next one, so the
      // bar's right edge still lands on the paid fraction.
      final drawn = (i < amounts.length - 1 ? w - gap : w).clamp(
        0.0,
        size.width,
      );
      if (drawn > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x, 0, drawn, size.height), r),
          paint,
        );
      }
      x += w;
    }
  }

  @override
  bool shouldRepaint(covariant _SegmentPainter old) =>
      old.scale != scale ||
      old.ink != ink ||
      old.track != track ||
      !_listEq(old.amounts, amounts);

  static bool _listEq(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
