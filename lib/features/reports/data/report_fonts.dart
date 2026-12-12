import 'dart:typed_data';

import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;

import '../../../core/report_pdf.dart';

const _inter = 'assets/fonts/inter';
const _naskh = 'assets/fonts/noto_naskh';

/// Reads the PDF fonts on the main isolate. An isolate cannot use
/// `rootBundle`, so the bytes are loaded here and passed in.
Future<ReportFonts> loadReportFonts() async {
  Future<Uint8List> load(String path) async =>
      (await rootBundle.load(path)).buffer.asUint8List();
  final r = await Future.wait([
    load('$_inter/Inter-Regular.ttf'),
    load('$_inter/Inter-Bold.ttf'),
    load('$_naskh/NotoNaskhArabic-Regular.ttf'),
    load('$_naskh/NotoNaskhArabic-Bold.ttf'),
  ]);
  return ReportFonts(
    regular: r[0],
    bold: r[1],
    arabic: r[2],
    arabicBold: r[3],
  );
}

/// Adds the two bundled fonts' SIL Open Font Licences to the app's licence
/// page. Called once from `main()`.
void registerReportFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      const ['Noto Naskh Arabic'],
      await rootBundle.loadString('$_naskh/OFL.txt'),
    );
    yield LicenseEntryWithLineBreaks(
      const ['Inter'],
      await rootBundle.loadString('$_inter/OFL.txt'),
    );
  });
}
