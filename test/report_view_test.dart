import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/report_model.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/features/reports/ui/report_sheet.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'comparison row wraps at 1.3x text with large amounts (${dark ? 'dark' : 'light'})',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final model = ReportModel(
          title: 'Activity report',
          periodLabel: 'December',
          generatedAt: DateTime(2026, 12, 12),
          currencyCode: 'PKR',
          filterSummary: const [],
          stats: const [ReportStat('Spent', 1, 'Rs 1')],
          comparisons: const [
            ReportComparison(
              label: 'Spent this month',
              currentMinor: 123456789012,
              previousMinor: 12345678901,
              currentText: 'Rs 1,234,567,890.12',
              previousText: 'Rs 123,456,789.01',
            ),
          ],
          rows: const [],
        );
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: dark ? buildDarkAppTheme() : buildAppTheme(),
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 800),
                  textScaler: TextScaler.linear(1.3),
                ),
                child: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: ReportView(model: model),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Spent this month'), findsOneWidget);
        final right = tester.getRect(find.textContaining('before')).right;
        expect(right, lessThanOrEqualTo(360 - 16));
      },
    );
  }
}
