import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show Bidi;

import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/theme.dart';
import 'receipt_data.dart';

/// Logical width of the statement image. Captured at pixelRatio 3 that is
/// 1080 px, under WhatsApp's re-encode cap.
const double kReceiptWidth = 360;

/// The app mark's tile.
const double _kMarkSize = 28;

/// The accent rule across the top of the card.
const double _kRuleHeight = 4;

/// The hairline between sections.
const double _kHairline = 1;

TextDirection _dirOf(String s) =>
    Bidi.detectRtlDirectionality(s) ? TextDirection.rtl : TextDirection.ltr;

/// The "Statement" card that gets shared as an image.
///
/// Always the **light** palette, whatever the app theme: a picture sent to
/// someone else must look the same on their phone, and dark images compress
/// and print badly. Built from [AppPalette] only, so it follows the accent
/// when the palette changes. It ignores the user's text scale by default
/// ([textScaler]) because it is an image with a fixed layout; tests pass a
/// larger scale to prove nothing overflows.
///
/// Names and notes take their own direction (Urdu reads right-to-left);
/// amounts and dates are pinned left-to-right so "Rs 1,000" never reorders.
class ReceiptCard extends StatelessWidget {
  const ReceiptCard({
    super.key,
    required this.data,
    this.textScaler = TextScaler.noScaling,
  });

  final ReceiptData data;
  final TextScaler textScaler;

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(Brightness.light);
    final d = data;
    String money(int minor) => formatMoney(minor, d.currency);

    final remainingStyle = AppTextStyles.title.copyWith(color: p.label);

    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: p.hairline, width: 0.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.card),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The accent rule. A token, so it moves with the palette.
            ColoredBox(
              color: p.brand,
              child: const SizedBox(height: _kRuleHeight),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Header(p: p),
                  const SizedBox(height: AppSpacing.xl),
                  Text(
                    d.instalmentNumber == null
                        ? d.heading
                        : '${d.heading} · instalment ${d.instalmentNumber}',
                    style: AppTextStyles.rowDetail.copyWith(
                      color: p.labelSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    d.name,
                    textDirection: _dirOf(d.name),
                    textAlign: TextAlign.start,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.title.copyWith(color: p.label),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _Ltr(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        money(d.principalMinor),
                        maxLines: 1,
                        style: AppTextStyles.heroMoney.copyWith(
                          color: p.label,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    d.principalLabel,
                    style: AppTextStyles.caption.copyWith(
                      color: p.labelSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _Rule(p: p),
                  if (d.startedAt != null)
                    _Row(
                      p: p,
                      label: d.isLoan ? 'Date' : 'Started',
                      value: formatDate(d.startedAt!),
                    ),
                  if (d.dueAt != null)
                    _Row(p: p, label: 'Due', value: formatDate(d.dueAt!)),
                  if (d.statusLabel != null)
                    _Row(p: p, label: 'Status', value: d.statusLabel!),
                  if (d.note != null)
                    _Row(p: p, label: 'Note', value: d.note!, bidi: true),
                  const SizedBox(height: AppSpacing.sm),
                  _Rule(p: p),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    d.lines.isEmpty ? 'No payments yet' : 'Payments',
                    style: AppTextStyles.sectionHeader.copyWith(
                      color: p.labelSecondary,
                    ),
                  ),
                  for (final l in d.lines)
                    _Row(
                      p: p,
                      label: formatDate(l.date),
                      value: money(l.amountMinor),
                      strong: l.highlight,
                    ),
                  const SizedBox(height: AppSpacing.sm),
                  _Rule(p: p),
                  _Row(p: p, label: d.paidLabel, value: money(d.paidMinor)),
                  if (d.extraMinor > 0)
                    _Row(
                      p: p,
                      label: 'Paid beyond the amount',
                      value: money(d.extraMinor),
                    ),
                  if (d.closedShortMinor > 0)
                    _Row(
                      p: p,
                      label: 'Closed with unpaid',
                      value: money(d.closedShortMinor),
                    ),
                  const SizedBox(height: AppSpacing.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text('Remaining', style: remainingStyle),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: _Ltr(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              money(d.remainingMinor),
                              maxLines: 1,
                              style: remainingStyle,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  Text(
                    [
                      'Issued ${formatDate(d.issuedAt)}',
                      'Ref ${d.reference}',
                    ].join(' · '),
                    style: AppTextStyles.caption.copyWith(
                      color: p.labelSecondary,
                    ),
                  ),
                  if (d.issuer.isNotEmpty)
                    Text(
                      'From ${d.issuer}',
                      textDirection: _dirOf(d.issuer),
                      textAlign: TextAlign.start,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption.copyWith(
                        color: p.labelSecondary,
                      ),
                    ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Recorded in Xpense Tracker. Not a bank transaction.',
                    style: AppTextStyles.caption.copyWith(
                      color: p.labelTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    // The image has an opaque canvas margin, so its rounded corners are not
    // transparent (chat apps paint transparent PNG corners black).
    return MediaQuery(
      data: MediaQuery.maybeOf(context)?.copyWith(textScaler: textScaler) ??
          MediaQueryData(textScaler: textScaler),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultTextStyle(
          style: AppTextStyles.body.copyWith(color: p.label),
          child: SizedBox(
            width: kReceiptWidth,
            child: ColoredBox(
              color: p.canvas,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: card,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.p});
  final AppPalette p;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // The mark: an accent tile with an X, drawn from tokens.
        DecoratedBox(
          decoration: BoxDecoration(
            color: p.brand,
            borderRadius: BorderRadius.circular(AppRadii.chip),
          ),
          child: SizedBox(
            width: _kMarkSize,
            height: _kMarkSize,
            child: Center(
              child: Text(
                'X',
                style: AppTextStyles.button.copyWith(color: p.onBrand),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            'Xpense Tracker',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.rowTitle.copyWith(color: p.label),
          ),
        ),
        Text(
          'STATEMENT',
          style: AppTextStyles.navLabel.copyWith(
            color: p.labelSecondary,
            letterSpacing: 1,
          ),
        ),
      ],
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule({required this.p});
  final AppPalette p;

  @override
  Widget build(BuildContext context) =>
      ColoredBox(color: p.hairline, child: const SizedBox(height: _kHairline));
}

/// Pins amounts and dates left-to-right inside any surrounding direction.
class _Ltr extends StatelessWidget {
  const _Ltr({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Directionality(textDirection: TextDirection.ltr, child: child);
}

/// A label on the left and its value on the right. Amounts and dates are
/// LTR; free text ([bidi]) takes its own direction but stays right-aligned.
class _Row extends StatelessWidget {
  const _Row({
    required this.p,
    required this.label,
    required this.value,
    this.strong = false,
    this.bidi = false,
  });

  final AppPalette p;
  final String label;
  final String value;
  final bool strong;
  final bool bidi;

  @override
  Widget build(BuildContext context) {
    final weight = strong ? AppTextStyles.rowTitle : AppTextStyles.rowDetail;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        // Both columns are loose Flexibles: a loose label under-fills its
        // slot, so an Expanded value would end short of the right edge.
        // spaceBetween pins the value's box to it instead.
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            flex: 2,
            child: Text(
              label,
              style: weight.copyWith(
                color: strong ? p.label : p.labelSecondary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Flexible(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.right,
              textDirection: bidi ? _dirOf(value) : TextDirection.ltr,
              maxLines: bidi ? 4 : 2,
              overflow: TextOverflow.ellipsis,
              style: weight.copyWith(color: p.label),
            ),
          ),
        ],
      ),
    );
  }
}
