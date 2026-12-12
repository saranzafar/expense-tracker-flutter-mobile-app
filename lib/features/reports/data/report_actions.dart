import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/report_model.dart';
import '../../../core/report_pdf.dart';
import 'report_fonts.dart';

/// A file-name-safe slug: "Activity report" becomes "activity-report".
String reportFileName(ReportModel m) {
  final slug = m.title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final d = m.generatedAt;
  final stamp =
      '${d.year}${d.month.toString().padLeft(2, '0')}'
      '${d.day.toString().padLeft(2, '0')}';
  return 'xpense-${slug.isEmpty ? 'report' : slug}-$stamp.pdf';
}

/// Renders [model] to a PDF off the UI isolate, writes it to a temp file and
/// opens the share sheet. The PDF holds every row the filter matches.
Future<ReportPdfResult> shareReportPdf(ReportModel model) async {
  final fonts = await loadReportFonts();
  final result = await renderReportPdf(model, fonts);
  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/${reportFileName(model)}');
  await file.writeAsBytes(result.bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: 'application/pdf')],
      subject: model.title,
    ),
  );
  return result;
}
