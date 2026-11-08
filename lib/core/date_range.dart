import 'package:flutter/material.dart' show DateTimeRange;

sealed class DateRangeFilter {
  const DateRangeFilter();

  /// A concrete window. Every variant can produce one; [_All] returns a
  /// deliberately huge window as a safety net for callers that cannot handle
  /// "no bound".
  DateTimeRange resolve(DateTime now);

  /// The window to apply, or `null` when this filter imposes **no** date bound
  /// at all. Query layers should prefer this and pass
  /// `from: r?.start, to: r?.end` — [AppDatabase.watchRecords] skips null
  /// bounds, so an unbounded filter emits no date predicates at all.
  DateTimeRange? resolveOrNull(DateTime now) => resolve(now);

  static const DateRangeFilter all = _All();
  static const DateRangeFilter day = _Rolling.day();
  static const DateRangeFilter week = _Rolling(days: 7, label: '1W');
  static const DateRangeFilter month = _Rolling(days: 30, label: '1M');
  static const DateRangeFilter year = _Rolling(days: 365, label: '1Y');

  factory DateRangeFilter.calendarYear(int year) = _CalendarYear;
  factory DateRangeFilter.custom(DateTime start, DateTime end) = _Custom;

  String get label;
}

/// No date bound at all. The default on the Loans and Projects screens so that
/// long-outstanding rows are never invisible.
class _All extends DateRangeFilter {
  const _All();

  @override
  String get label => 'All';

  /// Safety net only — real query paths use [resolveOrNull].
  @override
  DateTimeRange resolve(DateTime now) => DateTimeRange(
        start: DateTime(1970),
        end: DateTime(now.year + 100),
      );

  @override
  DateTimeRange? resolveOrNull(DateTime _) => null;

  @override
  bool operator ==(Object o) => o is _All;

  @override
  int get hashCode => 0x0A11;
}

class _Rolling extends DateRangeFilter {
  final int days;
  @override
  final String label;
  final bool snapToToday;

  const _Rolling({required this.days, required this.label})
      : snapToToday = false;
  const _Rolling.day()
      : days = 1,
        label = '1D',
        snapToToday = true;

  @override
  DateTimeRange resolve(DateTime now) {
    final start = snapToToday
        ? DateTime(now.year, now.month, now.day)
        : now.subtract(Duration(days: days));
    // End of today, not `now`. Families resolve the window once, when the
    // provider is created, and a kept-alive tab keeps that provider — so an
    // end of `now` silently hid every record stamped after the tab was first
    // built (a fresh expense never appeared in Records until the filter
    // changed).
    final endOfToday = DateTime(now.year, now.month, now.day + 1)
        .subtract(const Duration(microseconds: 1));
    return DateTimeRange(start: start, end: endOfToday);
  }

  @override
  bool operator ==(Object o) =>
      o is _Rolling &&
      o.days == days &&
      o.label == label &&
      o.snapToToday == snapToToday;

  @override
  int get hashCode => Object.hash(days, label, snapToToday);
}

class _CalendarYear extends DateRangeFilter {
  final int year;
  const _CalendarYear(this.year);

  @override
  String get label => '$year';

  @override
  DateTimeRange resolve(DateTime _) => DateTimeRange(
        start: DateTime(year, 1, 1),
        end: DateTime(year, 12, 31, 23, 59, 59, 999),
      );

  @override
  bool operator ==(Object o) => o is _CalendarYear && o.year == year;

  @override
  int get hashCode => year.hashCode;
}

class _Custom extends DateRangeFilter {
  final DateTime start;
  final DateTime end;
  const _Custom(this.start, this.end);

  @override
  String get label => 'Custom';

  @override
  DateTimeRange resolve(DateTime _) => DateTimeRange(start: start, end: end);

  @override
  bool operator ==(Object o) =>
      o is _Custom && o.start == start && o.end == end;

  @override
  int get hashCode => Object.hash(start, end);
}

/// True iff this filter imposes no date bound at all.
bool isAllTime(DateRangeFilter f) => f is _All;

/// True iff this filter is a specific calendar year (not a rolling window).
bool isCalendarYear(DateRangeFilter f) => f is _CalendarYear;
int? calendarYearOf(DateRangeFilter f) => f is _CalendarYear ? f.year : null;
bool isCustomRange(DateRangeFilter f) => f is _Custom;
