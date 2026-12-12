/// The filters on one group's activity feed (Group detail). Pure.
library;

import '../../../core/date_range.dart';
import '../ui/group_ledger.dart';

enum GroupFeedKind { all, expenses, settlements }

const Object _keep = Object();

class GroupFeedFilter {
  const GroupFeedFilter({
    this.memberId,
    this.kind = GroupFeedKind.all,
    this.range = DateRangeFilter.all,
    this.minAmountMinor,
    this.maxAmountMinor,
  });

  static const none = GroupFeedFilter();

  /// Narrows the feed to what this member paid for or shares in (tapping an
  /// avatar in the hero sets it too).
  final String? memberId;
  final GroupFeedKind kind;
  final DateRangeFilter range;
  final int? minAmountMinor;
  final int? maxAmountMinor;

  int get activeCount =>
      (memberId != null ? 1 : 0) +
      (kind != GroupFeedKind.all ? 1 : 0) +
      (!isAllTime(range) ? 1 : 0) +
      (minAmountMinor != null || maxAmountMinor != null ? 1 : 0);

  GroupFeedFilter copyWith({
    Object? memberId = _keep,
    GroupFeedKind? kind,
    DateRangeFilter? range,
    Object? minAmountMinor = _keep,
    Object? maxAmountMinor = _keep,
  }) =>
      GroupFeedFilter(
        memberId:
            identical(memberId, _keep) ? this.memberId : memberId as String?,
        kind: kind ?? this.kind,
        range: range ?? this.range,
        minAmountMinor: identical(minAmountMinor, _keep)
            ? this.minAmountMinor
            : minAmountMinor as int?,
        maxAmountMinor: identical(maxAmountMinor, _keep)
            ? this.maxAmountMinor
            : maxAmountMinor as int?,
      );

  @override
  bool operator ==(Object other) =>
      other is GroupFeedFilter &&
      other.memberId == memberId &&
      other.kind == kind &&
      other.range == range &&
      other.minAmountMinor == minAmountMinor &&
      other.maxAmountMinor == maxAmountMinor;

  @override
  int get hashCode =>
      Object.hash(memberId, kind, range, minAmountMinor, maxAmountMinor);
}

/// The ledger with only what [f] lets through. Shares are kept as they are
/// (an expense still knows its split); order is unchanged.
GroupLedger applyGroupFeedFilter(
  GroupLedger ledger,
  GroupFeedFilter f,
  DateTime now,
) {
  final r = f.range.resolveOrNull(now);
  bool inRange(DateTime t) =>
      r == null || (!t.isBefore(r.start) && !t.isAfter(r.end));
  bool amountOk(int a) =>
      (f.minAmountMinor == null || a >= f.minAmountMinor!) &&
      (f.maxAmountMinor == null || a <= f.maxAmountMinor!);
  final m = f.memberId;
  return GroupLedger(
    expenses: [
      if (f.kind != GroupFeedKind.settlements)
        for (final e in ledger.expenses)
          if (inRange(e.occurredAt) &&
              amountOk(e.amountMinor) &&
              (m == null || ledger.involves(e, m)))
            e,
    ],
    shares: ledger.shares,
    settlements: [
      if (f.kind != GroupFeedKind.expenses)
        for (final s in ledger.settlements)
          if (inRange(s.occurredAt) &&
              amountOk(s.amountMinor) &&
              (m == null || s.fromMemberId == m || s.toMemberId == m))
            s,
    ],
  );
}
