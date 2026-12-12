/// The plain-data shape of a report, shared by the on-screen report sheet and
/// the PDF. Nothing here touches the database or Flutter, so a model can be
/// sent to another isolate as it is.
///
/// Amounts are carried twice on purpose: the integer minor units (for tests,
/// shares and the "numbers match the screen" guarantee) and the text already
/// formatted for the ledger currency, so the PDF isolate never needs locale
/// data.
library;

/// How an amount is coloured on screen. The PDF stays monochrome plus a
/// minus sign; colour is never the only carrier of meaning.
enum ReportTone { neutral, positive, negative }

/// A headline number: "Spent  Rs 4,200", or a count ([isCount]).
class ReportStat {
  const ReportStat(
    this.label,
    this.value,
    this.text, {
    this.tone = ReportTone.neutral,
    this.isCount = false,
  });

  final String label;

  /// Minor units, or a plain count when [isCount].
  final int value;
  final String text;
  final ReportTone tone;
  final bool isCount;
}

/// One bar of a "top categories" / "top people" list.
class ReportBar {
  const ReportBar(this.label, this.value, this.text, this.share);

  final String label;
  final int value;
  final String text;

  /// Fraction of the whole (0 to 1), not of the largest bar, so the bars read
  /// as a share of the total.
  final double share;
}

/// This period against the one before it.
class ReportComparison {
  const ReportComparison({
    required this.label,
    required this.currentMinor,
    required this.previousMinor,
    required this.currentText,
    required this.previousText,
  });

  final String label;
  final int currentMinor;
  final int previousMinor;
  final String currentText;
  final String previousText;

  int get deltaMinor => currentMinor - previousMinor;

  /// Whole percent change, or null when there is nothing to compare with.
  int? get deltaPercent => previousMinor == 0
      ? null
      : (deltaMinor * 100 / previousMinor).round();
}

/// One line of the table: a record, loan, project or group.
class ReportRow {
  const ReportRow({
    required this.date,
    required this.title,
    required this.detail,
    required this.amountMinor,
    required this.amountText,
    this.tone = ReportTone.neutral,
  });

  final DateTime? date;
  final String title;
  final String detail;
  final int amountMinor;
  final String amountText;
  final ReportTone tone;
}

class ReportModel {
  const ReportModel({
    required this.title,
    required this.periodLabel,
    required this.generatedAt,
    required this.currencyCode,
    required this.filterSummary,
    required this.stats,
    this.categoriesTitle = 'Top categories',
    this.categories = const [],
    this.peopleTitle = 'Top people',
    this.people = const [],
    this.comparisons = const [],
    this.rowsTitle = 'Rows',
    required this.rows,
  });

  final String title;

  /// "December", "All time", or empty.
  final String periodLabel;
  final DateTime generatedAt;
  final String currencyCode;

  /// One line per active filter. Empty means no filters.
  final List<String> filterSummary;
  final List<ReportStat> stats;
  final String categoriesTitle;
  final List<ReportBar> categories;
  final String peopleTitle;
  final List<ReportBar> people;
  final List<ReportComparison> comparisons;
  final String rowsTitle;

  /// Every row the filter matches, not one page of them.
  final List<ReportRow> rows;

  int get rowCount => rows.length;
}
