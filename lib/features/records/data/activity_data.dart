/// Data helpers for the Activity (records) tab. No UI.
///
/// - [ActivityRecordOps] — undoable delete, its restore, and duplicate, as an
///   extension on [AppDatabase] so the deletion side effects stay the ones
///   `deleteRecord` defines (it also drops a project payment).
/// - [recordMirrorsProvider] — groupExpenseId → the group and whole bill a
///   mirrored record belongs to, for the row's group badge and "of 4,800".
/// - Range helpers: [activityThisMonth], [activityRangeLabel],
///   [activityRangePhrase].
library;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:rxdart/rxdart.dart';
import 'package:uuid/uuid.dart';

import '../../../core/date_range.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';

/// What [ActivityRecordOps.deleteRecordForUndo] removed: the record and, for a
/// project-payment income, the payment row `deleteRecord` dropped with it.
class DeletedRecord {
  const DeletedRecord({
    required this.record,
    this.payment,
    this.loanPayments = const [],
  });
  final RecordRow record;
  final ProjectPaymentRow? payment;

  /// A loan's instalments, which go with it.
  final List<LoanPayment> loanPayments;
}

/// The group side of a mirrored record (my share of a group expense).
class RecordMirror {
  const RecordMirror({
    required this.groupId,
    required this.groupName,
    required this.totalMinor,
    required this.currencyCode,
  });
  final String groupId;
  final String groupName;

  /// The whole bill, in the group's currency (equal to the app currency for
  /// every group that has mirrors at all).
  final int totalMinor;
  final String currencyCode;
}

extension ActivityRecordOps on AppDatabase {
  /// Deletes [id] through `deleteRecord` and returns what is needed to put it
  /// back. Null when the row is already gone. Throws
  /// [GroupMirrorLockedException] for a group mirror, exactly like
  /// `deleteRecord`.
  ///
  /// This is the in-memory path and does **not** write the recycle bin; the
  /// app's own deletes use `deleteRecord` (binned) and `restoreFromBin`.
  /// A loan's instalments go with it and come back in [restoreDeletedRecord].
  Future<DeletedRecord?> deleteRecordForUndo(String id) =>
      transaction(() async {
        final row = await (select(
          records,
        )..where((r) => r.id.equals(id))).getSingleOrNull();
        if (row == null) return null;
        final pid = row.projectPaymentId;
        final payment = pid == null
            ? null
            : await (select(
                projectPayments,
              )..where((p) => p.id.equals(pid))).getSingleOrNull();
        final instalments = await (select(
          loanPayments,
        )..where((p) => p.loanId.equals(id))).get();
        await deleteRecord(id, bin: false);
        return DeletedRecord(
          record: row,
          payment: payment,
          loanPayments: instalments,
        );
      });

  /// Undo for [deleteRecordForUndo]: re-inserts the record with its original
  /// id and, for a project-payment income, the payment too, so the
  /// payment ↔ income invariant holds again. If the project itself was deleted
  /// in the meantime, the payment has nowhere to go: the record comes back as
  /// plain income rather than pointing at a payment that does not exist.
  Future<void> restoreDeletedRecord(DeletedRecord d) => transaction(() async {
    var rec = d.record;
    final pay = d.payment;
    if (pay != null) {
      final project = await (select(
        projects,
      )..where((p) => p.id.equals(pay.projectId))).getSingleOrNull();
      if (project != null) {
        await into(projectPayments).insertOnConflictUpdate(pay);
      } else {
        rec = rec.copyWith(projectPaymentId: const Value(null));
      }
    }
    await into(records).insertOnConflictUpdate(rec);
    for (final p in d.loanPayments) {
      await into(loanPayments).insertOnConflictUpdate(p);
    }
  });

  /// A personal copy of [r] dated [at]. Never a mirror: the copy is not a
  /// project payment or a group share, it is the same spend again. Returns the
  /// new id (the undo deletes it).
  Future<String> duplicateRecord(RecordRow r, {required DateTime at}) async {
    final id = const Uuid().v4();
    await upsertRecord(
      RecordsCompanion.insert(
        id: Value(id),
        amountMinor: r.amountMinor,
        type: r.type,
        description: Value(r.description),
        occurredAt: at,
        counterparty: Value(r.counterparty),
        expectedReturnAt: Value(r.expectedReturnAt),
        categoryId: Value(r.categoryId),
      ),
    );
    return id;
  }

  /// groupExpenseId → its group and whole bill, for live (non-deleted)
  /// expenses.
  Stream<Map<String, RecordMirror>> watchRecordMirrors() =>
      Rx.combineLatest2<
        List<GroupExpenseRow>,
        List<GroupRow>,
        Map<String, RecordMirror>
      >(
        (select(groupExpenses)..where((e) => e.deletedAt.isNull())).watch(),
        select(groups).watch(),
        (exps, gs) {
          final byId = {for (final g in gs) g.id: g};
          return {
            for (final e in exps)
              e.id: RecordMirror(
                groupId: e.groupId,
                groupName: byId[e.groupId]?.name ?? 'Group',
                totalMinor: e.amountMinor,
                currencyCode: byId[e.groupId]?.currency ?? '',
              ),
          };
        },
      );
}

/// One shared watch for every row that shows a group badge. Rows `select`
/// their own entry, so a change to one group expense rebuilds one row.
final recordMirrorsProvider = StreamProvider<Map<String, RecordMirror>>(
  (ref) => ref.watch(databaseProvider).watchRecordMirrors(),
);

// ── Date ranges ───────────────────────────────────────────────────────────────

/// The calendar month containing [now], as a custom range. Activity's default
/// ("December"), replacing the rolling 30 days, which the old empty state
/// could not name (audit #1).
DateRangeFilter activityThisMonth(DateTime now) =>
    activityMonthOf(now.year, now.month);

DateRangeFilter activityMonthOf(int year, int month) => DateRangeFilter.custom(
  DateTime(year, month, 1),
  DateTime(year, month + 1, 1).subtract(const Duration(microseconds: 1)),
);

/// The first day of the month [f] covers exactly, or null.
DateTime? _wholeMonth(DateRangeFilter f) {
  if (!isCustomRange(f)) return null;
  final s = f.resolve(DateTime(2000)).start;
  return activityMonthOf(s.year, s.month) == f ? s : null;
}

final _monthName = DateFormat('MMMM');
final _monthYear = DateFormat('MMMM yyyy');
final _shortDay = DateFormat('d MMM');

/// The chip label: "December", "Last 30 days", "All time", "3 Dec – 9 Dec".
String activityRangeLabel(DateRangeFilter f, DateTime now) {
  if (isAllTime(f)) return 'All time';
  final month = _wholeMonth(f);
  if (month != null) {
    return month.year == now.year
        ? _monthName.format(month)
        : _monthYear.format(month);
  }
  final year = calendarYearOf(f);
  if (year != null) return '$year';
  if (f == DateRangeFilter.day) return 'Today';
  if (f == DateRangeFilter.week) return 'Last 7 days';
  if (f == DateRangeFilter.month) return 'Last 30 days';
  if (f == DateRangeFilter.year) return 'Last 12 months';
  final r = f.resolve(now);
  return '${_shortDay.format(r.start)} – ${_shortDay.format(r.end)}';
}

/// The range as the end of a sentence: "in December", "in the last 30 days",
/// "today", "between 3 Dec and 9 Dec". Empty for all time.
String activityRangePhrase(DateRangeFilter f, DateTime now) {
  if (isAllTime(f)) return '';
  if (_wholeMonth(f) != null || calendarYearOf(f) != null) {
    return 'in ${activityRangeLabel(f, now)}';
  }
  if (f == DateRangeFilter.day) return 'today';
  if (f == DateRangeFilter.week) return 'in the last 7 days';
  if (f == DateRangeFilter.month) return 'in the last 30 days';
  if (f == DateRangeFilter.year) return 'in the last 12 months';
  final r = f.resolve(now);
  return 'between ${_shortDay.format(r.start)} and ${_shortDay.format(r.end)}';
}
