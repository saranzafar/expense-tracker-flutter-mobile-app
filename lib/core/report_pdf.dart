/// Builds a report PDF. Pure Dart: bytes in, bytes out, so it runs inside
/// `Isolate.run` and in tests without a Flutter binding.
///
/// Fonts arrive as bytes because an isolate has no `rootBundle`: the caller
/// loads them on the main isolate first (`loadReportFonts`).
///
/// Latin text is set in Inter. A run that contains Arabic-script letters (an
/// Urdu name, say) is set in Noto Naskh Arabic as the *primary* font, with
/// Inter as its fallback for any Latin inside it, in a right-to-left
/// paragraph. dart_pdf joins Arabic letters only that way: never when Naskh
/// is only a fallback (dart_pdf #1743), and not in a left-to-right paragraph.
/// Verified by rasterising sample pages, see docs/superpowers/specs/2.1-notes.
///
/// Lives in `core/` because a PDF page is laid out in points, not in the
/// app's design tokens.
library;

import 'dart:isolate';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'report_model.dart';

class ReportFonts {
  const ReportFonts({
    required this.regular,
    required this.bold,
    required this.arabic,
    required this.arabicBold,
  });

  final Uint8List regular;
  final Uint8List bold;
  final Uint8List arabic;
  final Uint8List arabicBold;
}

class ReportPdfResult {
  const ReportPdfResult({
    required this.bytes,
    required this.rowCount,
    required this.pageCount,
  });

  final Uint8List bytes;

  /// Data rows actually written to the table.
  final int rowCount;
  final int pageCount;
}

/// Renders [model] off the UI isolate.
Future<ReportPdfResult> renderReportPdf(ReportModel model, ReportFonts fonts) =>
    Isolate.run(() => buildReportPdf(model, fonts));

// Page geometry and type sizes, in PDF points.
const double _kMarginX = 36;
const double _kMarginY = 40;
const double _kGap = 8;
const double _kGapLg = 16;
const double _kCellPad = 4;
const double _kTitle = 20;
const double _kHeading = 12;
const double _kBody = 9;
const double _kSmall = 8;
const double _kDateCol = 60;
const double _kAmountCol = 92;
const double _kHairline = 0.4;

/// The gap between two script runs of one string, as a fraction of the font
/// size (about a space).
const double _kRunGap = 0.3;

bool _isArabicScript(int c) =>
    (c >= 0x0600 && c <= 0x06FF) ||
    (c >= 0x0750 && c <= 0x077F) ||
    (c >= 0x08A0 && c <= 0x08FF) ||
    (c >= 0xFB50 && c <= 0xFDFF) ||
    (c >= 0xFE70 && c <= 0xFEFF);

/// Whether [s] has any Arabic-script letter.
bool hasArabicScript(String s) => s.runes.any(_isArabicScript);

/// Whether the first letter in [s] is Arabic-script (digits and punctuation
/// are not strong).
bool startsRtl(String s) {
  for (final c in s.runes) {
    if (_isArabicScript(c)) return true;
    final isLatin = (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);
    if (isLatin || c > 0x7F) return false;
  }
  return false;
}

/// One stretch of a string in a single script. Neutral characters (spaces,
/// digits, punctuation) join the run they sit in; surrounding whitespace is
/// trimmed off and reported instead, so the caller can lay out its own gap.
class ScriptRun {
  const ScriptRun(this.text, this.arabic, this.spaceBefore, this.spaceAfter);

  final String text;
  final bool arabic;
  final bool spaceBefore;
  final bool spaceAfter;
}

bool _isLatinLetter(int c) =>
    (c >= 0x41 && c <= 0x5A) ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0xC0 && c <= 0x24F);

/// dart_pdf does not mirror brackets inside a right-to-left paragraph, so
/// "(سارہ)" would draw as ")سارہ(". Swapping them puts each bracket on the side
/// a reader of Urdu expects.
String _mirror(String s) => String.fromCharCodes([
  for (final c in s.runes)
    switch (c) {
      0x28 => 0x29,
      0x29 => 0x28,
      0x5B => 0x5D,
      0x5D => 0x5B,
      0x7B => 0x7D,
      0x7D => 0x7B,
      0x3C => 0x3E,
      0x3E => 0x3C,
      _ => c,
    },
]);

bool _isOpener(int c) => c == 0x28 || c == 0x5B || c == 0x7B || c == 0x3C;

/// Splits [s] into Arabic-script and other runs, in logical order. An opening
/// bracket right before a script change moves into the run it opens, so
/// "Sara (سارہ)" keeps its brackets around the Urdu.
List<ScriptRun> splitScriptRuns(String s) {
  final raw = <(StringBuffer, bool)>[];
  var pending = <int>[];
  bool? current;
  String str(Iterable<int> cs) => String.fromCharCodes(cs);
  for (final c in s.runes) {
    final arabic = _isArabicScript(c);
    final strong = arabic || _isLatinLetter(c) || c > 0x7F;
    if (!strong) {
      pending.add(c);
      continue;
    }
    if (current == null) {
      raw.add((StringBuffer(str(pending))..writeCharCode(c), arabic));
    } else if (current == arabic) {
      raw.last.$1
        ..write(str(pending))
        ..writeCharCode(c);
    } else {
      var split = pending.length;
      while (split > 0 && _isOpener(pending[split - 1])) {
        split--;
      }
      raw.last.$1.write(str(pending.take(split)));
      raw.add((
        StringBuffer(str(pending.skip(split)))..writeCharCode(c),
        arabic,
      ));
    }
    current = arabic;
    pending = <int>[];
  }
  if (raw.isEmpty) return [ScriptRun(s, false, false, false)];
  raw.last.$1.write(str(pending));
  return [
    for (final (b, arabic) in raw)
      ScriptRun(
        b.toString().trim(),
        arabic,
        RegExp(r'^\s').hasMatch(b.toString()),
        RegExp(r'\s$').hasMatch(b.toString()),
      ),
  ];
}

Future<ReportPdfResult> buildReportPdf(ReportModel m, ReportFonts f) async {
  pw.Font ttf(Uint8List b) =>
      pw.Font.ttf(b.buffer.asByteData(b.offsetInBytes, b.lengthInBytes));
  final inter = ttf(f.regular);
  final interBold = ttf(f.bold);
  final naskh = ttf(f.arabic);
  final naskhBold = ttf(f.arabicBold);

  pw.Widget t(
    String s, {
    double size = _kBody,
    bool bold = false,
    PdfColor color = PdfColors.black,
    pw.TextAlign? align,
    bool forceLtr = false,
  }) {
    final inter0 = bold ? interBold : inter;
    pw.TextStyle latin() =>
        pw.TextStyle(font: inter0, fontSize: size, color: color);
    // Naskh primary, Inter filling in the Latin letters and digits Naskh
    // lacks. Never Naskh as a fallback: that corrupts its own shaping.
    pw.TextStyle arabic() => pw.TextStyle(
      font: bold ? naskhBold : naskh,
      fontFallback: [inter0],
      fontSize: size,
      color: color,
    );

    if (forceLtr || !hasArabicScript(s)) {
      return pw.Text(
        s,
        textDirection: pw.TextDirection.ltr,
        textAlign: align ?? pw.TextAlign.left,
        style: latin(),
      );
    }

    final runs = splitScriptRuns(s);
    final rtlStart = runs.first.arabic;
    final right =
        (align ?? (rtlStart ? pw.TextAlign.right : pw.TextAlign.left)) ==
        pw.TextAlign.right;

    // Only Arabic-script text: one right-to-left paragraph.
    if (runs.every((r) => r.arabic)) {
      return pw.Text(
        _mirror(s),
        textDirection: pw.TextDirection.rtl,
        textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
        style: arabic(),
      );
    }

    // Mixed: dart_pdf joins Arabic letters only in an rtl paragraph and then
    // mirrors the Latin letters inside it, so each script run is its own
    // paragraph, laid out in a row in the string's base direction.
    final gap = pw.SizedBox(width: size * _kRunGap);
    final children = <pw.Widget>[];
    for (final (i, r) in runs.indexed) {
      if (i > 0 && (runs[i - 1].spaceAfter || r.spaceBefore)) children.add(gap);
      children.add(
        pw.Text(
          r.arabic ? _mirror(r.text) : r.text,
          textDirection: r.arabic ? pw.TextDirection.rtl : pw.TextDirection.ltr,
          style: r.arabic ? arabic() : latin(),
        ),
      );
    }
    return pw.Align(
      alignment: right ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
      child: pw.Row(
        mainAxisSize: pw.MainAxisSize.min,
        // Row has no text direction: an rtl string lays its runs out from the
        // right, which is the logical order reversed.
        children: rtlStart ? children.reversed.toList() : children,
      ),
    );
  }

  pw.Widget cell(pw.Widget child) =>
      pw.Padding(padding: const pw.EdgeInsets.all(_kCellPad), child: child);

  pw.Widget heading(String s) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: _kGapLg, bottom: _kGap),
    child: t(s, size: _kHeading, bold: true),
  );

  final border = pw.TableBorder(
    horizontalInside: const pw.BorderSide(
      color: PdfColors.grey400,
      width: _kHairline,
    ),
    bottom: const pw.BorderSide(color: PdfColors.grey400, width: _kHairline),
  );

  pw.Widget statsTable() => pw.Table(
    border: border,
    columnWidths: const {0: pw.FlexColumnWidth(3), 1: pw.FlexColumnWidth(2)},
    children: [
      for (final s in m.stats)
        pw.TableRow(
          children: [
            cell(t(s.label)),
            cell(
              t(s.text, bold: true, align: pw.TextAlign.right, forceLtr: true),
            ),
          ],
        ),
    ],
  );

  pw.Widget barsTable(List<ReportBar> bars) => pw.Table(
    border: border,
    columnWidths: const {
      0: pw.FlexColumnWidth(3),
      1: pw.FlexColumnWidth(2),
      2: pw.FixedColumnWidth(40),
    },
    children: [
      for (final b in bars)
        pw.TableRow(
          children: [
            cell(t(b.label)),
            cell(t(b.text, align: pw.TextAlign.right, forceLtr: true)),
            cell(
              t(
                '${(b.share * 100).round()}%',
                align: pw.TextAlign.right,
                forceLtr: true,
              ),
            ),
          ],
        ),
    ],
  );

  pw.Widget comparisonTable() => pw.Table(
    border: border,
    columnWidths: const {
      0: pw.FlexColumnWidth(2),
      1: pw.FlexColumnWidth(2),
      2: pw.FlexColumnWidth(2),
      3: pw.FixedColumnWidth(48),
    },
    children: [
      pw.TableRow(
        children: [
          cell(t('', size: _kSmall)),
          cell(
            t(
              'This period',
              size: _kSmall,
              align: pw.TextAlign.right,
              bold: true,
            ),
          ),
          cell(
            t('Previous', size: _kSmall, align: pw.TextAlign.right, bold: true),
          ),
          cell(
            t('Change', size: _kSmall, align: pw.TextAlign.right, bold: true),
          ),
        ],
      ),
      for (final c in m.comparisons)
        pw.TableRow(
          children: [
            cell(t(c.label)),
            cell(t(c.currentText, align: pw.TextAlign.right, forceLtr: true)),
            cell(t(c.previousText, align: pw.TextAlign.right, forceLtr: true)),
            cell(
              t(
                c.deltaPercent == null
                    ? '-'
                    : '${c.deltaPercent! > 0 ? '+' : ''}${c.deltaPercent}%',
                align: pw.TextAlign.right,
                forceLtr: true,
              ),
            ),
          ],
        ),
    ],
  );

  var rowsWritten = 0;
  String day(DateTime? d) => d == null
      ? ''
      : '${d.year}-${d.month.toString().padLeft(2, '0')}-'
            '${d.day.toString().padLeft(2, '0')}';

  pw.Widget rowsTable() {
    final header = pw.TableRow(
      repeat: true,
      decoration: const pw.BoxDecoration(color: PdfColors.grey200),
      children: [
        cell(t('Date', size: _kSmall, bold: true)),
        cell(t('Item', size: _kSmall, bold: true)),
        cell(t('Detail', size: _kSmall, bold: true)),
        cell(t('Amount', size: _kSmall, bold: true, align: pw.TextAlign.right)),
      ],
    );
    final body = <pw.TableRow>[];
    for (final r in m.rows) {
      rowsWritten++;
      body.add(
        pw.TableRow(
          children: [
            cell(t(day(r.date), size: _kSmall, forceLtr: true)),
            cell(t(r.title)),
            cell(t(r.detail, size: _kSmall, color: PdfColors.grey700)),
            cell(t(r.amountText, align: pw.TextAlign.right, forceLtr: true)),
          ],
        ),
      );
    }
    return pw.Table(
      border: border,
      columnWidths: const {
        0: pw.FixedColumnWidth(_kDateCol),
        1: pw.FlexColumnWidth(3),
        2: pw.FlexColumnWidth(2.4),
        3: pw.FixedColumnWidth(_kAmountCol),
      },
      children: [header, ...body],
    );
  }

  final doc = pw.Document(
    title: m.title,
    author: 'Xpense Tracker',
    creator: 'Xpense Tracker',
    theme: pw.ThemeData.withFont(base: inter, bold: interBold),
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      // The default cap is 20 pages (about 1,000 rows). A ledger export has no
      // natural limit: size the cap to the row count, at a generous 15 rows a
      // page so an Urdu row that wraps never trips it.
      maxPages: m.rowCount ~/ 15 + 20,
      margin: const pw.EdgeInsets.symmetric(
        horizontal: _kMarginX,
        vertical: _kMarginY,
      ),
      footer: (ctx) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          t('Xpense Tracker', size: _kSmall, color: PdfColors.grey600),
          t(
            'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            size: _kSmall,
            color: PdfColors.grey600,
            forceLtr: true,
          ),
        ],
      ),
      build: (ctx) => [
        t(m.title, size: _kTitle, bold: true),
        pw.SizedBox(height: _kGap / 2),
        t(
          [
            if (m.periodLabel.isNotEmpty) m.periodLabel,
            'Currency ${m.currencyCode}',
            'Generated ${day(m.generatedAt)}',
          ].join('  |  '),
          size: _kSmall,
          color: PdfColors.grey700,
          forceLtr: true,
        ),
        heading('Filters'),
        if (m.filterSummary.isEmpty)
          t('None. Every record is included.', color: PdfColors.grey700)
        else
          for (final line in m.filterSummary) t(line),
        heading('Totals'),
        statsTable(),
        if (m.comparisons.isNotEmpty) ...[
          heading('Compared with the previous period'),
          comparisonTable(),
        ],
        if (m.categories.isNotEmpty) ...[
          heading(m.categoriesTitle),
          barsTable(m.categories),
        ],
        if (m.people.isNotEmpty) ...[
          heading(m.peopleTitle),
          barsTable(m.people),
        ],
        heading('${m.rowsTitle} (${m.rowCount})'),
        if (m.rows.isEmpty)
          t('Nothing matches these filters.', color: PdfColors.grey700)
        else
          rowsTable(),
      ],
    ),
  );

  final bytes = await doc.save();
  return ReportPdfResult(
    bytes: bytes,
    rowCount: rowsWritten,
    pageCount: doc.document.pdfPageList.pages.length,
  );
}
