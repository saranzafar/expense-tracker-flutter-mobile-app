/// A one-shot filter request for the Activity (records) tab. No UI.
///
/// API:
/// - [ActivityFilter] — `{type?, categoryIds?, range?}`; a null field means
///   "leave the page's current value alone".
/// - [activityFilterProvider] — `NotifierProvider<ActivityFilterNotifier,
///   ActivityFilter?>`. Other screens call
///   `ref.read(activityFilterProvider.notifier).request(ActivityFilter(...))`
///   and then switch the shell to the Activity tab. Examples: Home "Income ·
///   month" tile → `ActivityFilter(type: RecordsFilter.incomeOnly, range:
///   DateRangeFilter.month)`; an Insights category row →
///   `ActivityFilter.category(id, range: ...)`.
///
/// How the records page consumes it — the same pattern as
/// `pendingSearchProvider`, and for the same reason:
///
/// ```dart
/// // In build(). ref.watch, NOT ref.listen: the shell builds each tab on its
/// // first visit, so a page that has never been built would miss a
/// // listen-only change.
/// final req = ref.watch(activityFilterProvider);
/// if (req != null) {
///   WidgetsBinding.instance.addPostFrameCallback((_) {
///     if (!mounted) return;
///     final r = ref.read(activityFilterProvider.notifier).consume();
///     if (r == null) return; // another frame already applied it
///     setState(() {
///       if (r.type != null) _filter = r.type!;
///       if (r.categoryIds != null) _selectedCategoryIds = r.categoryIds!.toSet();
///       if (r.range != null) _range = r.range!;
///       _limit = _pageSize; // reset pagination
///     });
///   });
/// }
/// ```
///
/// `consume()` clears the request, so it applies exactly once and a later
/// visit to the tab keeps whatever the user changed since.
library;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/date_range.dart';
import 'providers.dart';

class ActivityFilter {
  /// [categoryIds] is stored sorted (see `categoryKey`) so two equal
  /// selections compare equal regardless of tap order.
  ActivityFilter({this.type, Iterable<String>? categoryIds, this.range})
      : categoryIds = categoryIds == null ? null : categoryKey(categoryIds.toSet());

  /// Expenses in one category; the Insights "By category" row.
  factory ActivityFilter.category(String categoryId, {DateRangeFilter? range}) =>
      ActivityFilter(
        type: RecordsFilter.expenseOnly,
        categoryIds: [categoryId],
        range: range,
      );

  final RecordsFilter? type;

  /// Replaces the page's category selection when non-null; an empty list
  /// clears it.
  final List<String>? categoryIds;
  final DateRangeFilter? range;

  @override
  bool operator ==(Object other) =>
      other is ActivityFilter &&
      other.type == type &&
      listEquals(other.categoryIds, categoryIds) &&
      other.range == range;

  @override
  int get hashCode => Object.hash(
      type, categoryIds == null ? null : Object.hashAll(categoryIds!), range);
}

class ActivityFilterNotifier extends Notifier<ActivityFilter?> {
  @override
  ActivityFilter? build() => null;

  /// Queue [filter] for the Activity page; replaces any unconsumed request.
  void request(ActivityFilter filter) => state = filter;

  /// Returns the pending request and clears it (null if there is none).
  ActivityFilter? consume() {
    final r = state;
    state = null;
    return r;
  }
}

final activityFilterProvider =
    NotifierProvider<ActivityFilterNotifier, ActivityFilter?>(
        ActivityFilterNotifier.new);
