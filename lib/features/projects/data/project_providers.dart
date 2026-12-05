import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';

/// projectId → payment amounts in date order, for every project at once.
///
/// Feeds the segmented payment bar on each project row (one segment per
/// payment). One shared watch rather than `projectPaymentsProvider` per row:
/// a family would be N subscriptions all re-firing on any payment write.
final projectPaymentAmountsProvider = StreamProvider<Map<String, List<int>>>((
  ref,
) {
  final db = ref.watch(databaseProvider);
  final q = db.select(db.projectPayments)
    ..orderBy([(p) => OrderingTerm.asc(p.paidAt)]);
  return q.watch().map((rows) {
    final out = <String, List<int>>{};
    for (final r in rows) {
      (out[r.projectId] ??= []).add(r.amountMinor);
    }
    return out;
  });
});

/// Where a project stands. Completion is the user's explicit mark
/// (`completedAt`), never derived from payments (CLAUDE.md).
enum ProjectState {
  ongoing,

  /// Past its end date and not marked delivered.
  overdue,

  /// Marked delivered (`completedAt` set), paid in full or not.
  delivered,
}

ProjectState projectState({
  required DateTime? completedAt,
  required DateTime? endDate,
  required DateTime now,
}) {
  if (completedAt != null) return ProjectState.delivered;
  if (endDate != null) {
    final today = DateTime(now.year, now.month, now.day);
    final end = DateTime(endDate.year, endDate.month, endDate.day);
    if (end.isBefore(today)) return ProjectState.overdue;
  }
  return ProjectState.ongoing;
}
