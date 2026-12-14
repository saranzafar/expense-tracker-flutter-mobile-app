import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/currency.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/core/formatters.dart';
import 'package:xpense_traker/features/shared/receipt/receipt_card.dart';
import 'package:xpense_traker/features/shared/receipt/receipt_data.dart';
import 'package:xpense_traker/features/shared/receipt/receipt_share.dart';

const _urduLong =
    'محمد عبدالرحمن صدیقی ولد حاجی عبدالغفور صاحب آف لاہور کینٹ والے';
const _englishLong =
    'Muhammad Abdul Rahman Siddiqui Enterprises and Sons Trading Company';

ReceiptData _data(String name, {int instalments = 6, bool project = false}) =>
    ReceiptData(
      kind: project ? ReceiptKind.project : ReceiptKind.loanGiven,
      name: name,
      principalMinor: 123456789,
      lines: [
        for (var i = 0; i < instalments; i++)
          ReceiptLine(
            date: DateTime(2026, 1 + i, 3),
            amountMinor: 12345678,
            highlight: i == instalments - 1,
          ),
      ],
      paidMinor: 12345678 * instalments,
      remainingMinor: 123456789 - 12345678 * instalments,
      extraMinor: 0,
      dueAt: DateTime(2026, 12, 31),
      startedAt: DateTime(2025, 12, 1),
      issuedAt: DateTime(2026, 12, 12),
      reference: 'A1B2C3D4',
      currency: currencyByCode('PKR'),
      note: _urduLong,
      issuer: 'سارہ',
      instalmentNumber: instalments,
    );

Widget _host(Widget child, {double scale = 1}) => MaterialApp(
  theme: ThemeData(extensions: [AppPalette.of(Brightness.light)]),
  home: MediaQuery(
    data: MediaQueryData(
      size: const Size(360, 800),
      textScaler: TextScaler.linear(scale),
    ),
    child: Scaffold(body: SingleChildScrollView(child: child)),
  ),
);

void main() {
  for (final name in [_urduLong, _englishLong, 'علی']) {
    testWidgets('card at 1.3x text does not overflow: ${name.length} chars',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        _host(
          ReceiptCard(data: _data(name), textScaler: const TextScaler.linear(1.3)),
          scale: 1.3,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(ReceiptCard)).width, kReceiptWidth);
      expect(find.text(name), findsWidgets);
    });
  }

  testWidgets('an RTL name lays out right-to-left, amounts stay LTR',
      (tester) async {
    await tester.pumpWidget(_host(ReceiptCard(data: _data('علی'))));
    final name = tester.widget<Text>(find.text('علی'));
    expect(name.textDirection, TextDirection.rtl);
    final money = tester.widget<Text>(
      find.text(formatMoney(123456789, currencyByCode('PKR'))),
    );
    // The amount sits under an LTR Directionality.
    final ctx = tester.element(find.text(formatMoney(123456789, currencyByCode('PKR'))));
    expect(Directionality.of(ctx), TextDirection.ltr);
    expect(money.maxLines, 1);
  });

  testWidgets('detail values share the amounts\' right edge', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_host(ReceiptCard(data: _data('Ali'))));
    final card = tester.getRect(find.byType(ReceiptCard));
    // An instalment amount is a full-width Expanded value: its right edge is
    // the content edge the details must share.
    final edge = tester
        .getRect(find.text(formatMoney(12345678, currencyByCode('PKR'))).first)
        .right;
    expect(edge, lessThan(card.right));
    for (final d in [DateTime(2025, 12, 1), DateTime(2026, 12, 31)]) {
      final f = find.text(formatDate(d));
      expect(f, findsOneWidget);
      expect(tester.getRect(f).right, closeTo(edge, 0.5), reason: '$d');
    }
    expect(tester.getRect(find.text(_urduLong)).right, closeTo(edge, 0.5));
  });

  testWidgets('the card has no "successful" wording', (tester) async {
    await tester.pumpWidget(_host(ReceiptCard(data: _data('Ali'))));
    final texts = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => (t.data ?? '').toLowerCase());
    expect(texts.any((t) => t.contains('success')), isFalse);
    expect(texts.any((t) => t.contains('statement')), isTrue);
  });

  testWidgets('captures a non-empty PNG 1080 px wide', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      _host(RepaintBoundary(key: key, child: ReceiptCard(data: _data(_urduLong)))),
    );
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final png = await tester.runAsync(() => receiptPngFromBoundary(boundary));
    expect(png, isNotNull);
    expect(png!.length, greaterThan(1000));
    // PNG signature.
    expect(png.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
    final codec = await tester.runAsync(() => ui.instantiateImageCodec(png));
    final frame = await tester.runAsync(() => codec!.getNextFrame());
    expect(frame!.image.width, (kReceiptWidth * kReceiptPixelRatio).round());
    expect(frame.image.height, greaterThan(frame.image.width));
  });

  testWidgets('offscreen capture through the overlay returns a PNG',
      (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: [AppPalette.of(Brightness.light)]),
        home: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    final future = captureReceiptPng(ctx, _data(_englishLong, instalments: 12));
    await tester.pump();
    await tester.pump();
    final png = await tester.runAsync(() => future);
    expect(png, isNotNull);
    expect(png!.length, greaterThan(1000));
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview body warns about hidden amounts at 1.3x text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      _host(
        Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: ReceiptPreviewBody(data: _data(_urduLong), hidden: true),
        ),
        scale: 1.3,
      ),
    );
    expect(find.textContaining('even though Hide amounts is on'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
