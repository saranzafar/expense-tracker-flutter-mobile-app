/// The recycle bin: restore, purge, empty and watch. The snapshots are written
/// by the delete methods in `database.dart`, in the same transaction as the
/// delete itself.
///
/// What goes in: records, loans (with their instalments), projects (with their
/// payments and the income records those created), single project payments,
/// single loan payments, categories. What never goes in: group expenses,
/// settlements and group mirrors. They sync, the server has no undelete, and a
/// local restore would lie to the other members.
library;

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database.dart';
import 'providers.dart';
import 'screen_common.dart';

/// How long a deleted thing stays restorable. One edit changes it.
const kBinRetention = Duration(days: 30);

/// Whole days left before [row] is purged, never below 0.
int binDaysLeft(TrashRow row, DateTime now) {
  final left = row.deletedAt.add(kBinRetention).difference(now);
  if (left.isNegative) return 0;
  return (left.inHours / 24).ceil();
}

/// Why a restore did not happen.
enum BinRestoreStatus { restored, blocked, gone }

class BinRestoreResult {
  const BinRestoreResult(this.status, [this.message]);
  final BinRestoreStatus status;

  /// Text for the user when [status] is not [BinRestoreStatus.restored].
  final String? message;
  bool get ok => status == BinRestoreStatus.restored;
}

extension RecycleBin on AppDatabase {
  Stream<List<TrashRow>> watchTrash() => (select(trash)
        ..orderBy([(t) => OrderingTerm.desc(t.deletedAt)]))
      .watch();

  Stream<int> watchTrashCount() {
    final n = trash.id.count();
    return (selectOnly(trash)..addColumns([n]))
        .watchSingle()
        .map((r) => r.read(n) ?? 0);
  }

  /// Restores one entry: puts back identical rows (ids, createdAt,
  /// occurredAt, flags), re-links, and removes the entry, all in one
  /// transaction. A child whose parent is still in the bin is blocked.
  Future<BinRestoreResult> restoreFromBin(String binId) => transaction(() async {
        final row = await (select(trash)..where((t) => t.id.equals(binId)))
            .getSingleOrNull();
        if (row == null) {
          return const BinRestoreResult(
              BinRestoreStatus.gone, 'Already restored or removed.');
        }
        final p = jsonDecode(row.payloadJson) as Map<String, dynamic>;
        BinRestoreResult? blocked;
        switch (row.kind) {
          case 'record':
          case 'loan':
            blocked = await _restoreRecord(p);
          case 'project':
            await _restoreProject(p);
          case 'projectPayment':
            blocked = await _restoreProjectPayment(p);
          case 'loanPayment':
            blocked = await _restoreLoanPayment(p);
          case 'category':
            await _restoreCategory(p);
          default:
            return const BinRestoreResult(
                BinRestoreStatus.gone, 'This item cannot be restored.');
        }
        if (blocked != null) return blocked;
        await (delete(trash)..where((t) => t.id.equals(binId))).go();
        return const BinRestoreResult(BinRestoreStatus.restored);
      });

  /// Entries whose snapshot contains project [projectId] / loan or record
  /// [recordId]: used to tell "parent is binned" from "parent is gone".
  Future<bool> _binned(String kind, String key, String id) async {
    final rows = await (select(trash)..where((t) => t.kind.equals(kind))).get();
    for (final t in rows) {
      final p = jsonDecode(t.payloadJson) as Map<String, dynamic>;
      final inner = p[key] as Map<String, dynamic>?;
      if (inner != null && inner['id'] == id) return true;
    }
    return false;
  }

  Future<BinRestoreResult?> _restoreRecord(Map<String, dynamic> p) async {
    var rec = RecordRow.fromJson(p['record'] as Map<String, dynamic>);
    final payJson = p['payment'] as Map<String, dynamic>?;
    if (payJson != null) {
      final pay = ProjectPaymentRow.fromJson(payJson);
      final project = await (select(projects)
            ..where((x) => x.id.equals(pay.projectId)))
          .getSingleOrNull();
      if (project != null) {
        await into(projectPayments).insertOnConflictUpdate(pay);
      } else if (await _binned('project', 'project', pay.projectId)) {
        return const BinRestoreResult(BinRestoreStatus.blocked,
            'Restore the project first, this payment belongs to it.');
      } else {
        // The project is gone for good: the money still happened, so it
        // comes back as plain income.
        rec = rec.copyWith(projectPaymentId: const Value(null));
      }
    }
    await into(records).insertOnConflictUpdate(rec);
    for (final j in (p['loanPayments'] as List?) ?? const []) {
      await into(loanPayments).insertOnConflictUpdate(
          LoanPayment.fromJson(j as Map<String, dynamic>));
    }
    return null;
  }

  Future<void> _restoreProject(Map<String, dynamic> p) async {
    await into(projects).insertOnConflictUpdate(
        ProjectRow.fromJson(p['project'] as Map<String, dynamic>));
    for (final j in p['payments'] as List) {
      await into(projectPayments).insertOnConflictUpdate(
          ProjectPaymentRow.fromJson(j as Map<String, dynamic>));
    }
    for (final j in p['incomes'] as List) {
      await into(records)
          .insertOnConflictUpdate(RecordRow.fromJson(j as Map<String, dynamic>));
    }
  }

  Future<BinRestoreResult?> _restoreProjectPayment(
      Map<String, dynamic> p) async {
    final pay = ProjectPaymentRow.fromJson(p['payment'] as Map<String, dynamic>);
    final project = await (select(projects)
          ..where((x) => x.id.equals(pay.projectId)))
        .getSingleOrNull();
    if (project == null) {
      return await _binned('project', 'project', pay.projectId)
          ? const BinRestoreResult(BinRestoreStatus.blocked,
              'Restore the project first, this payment belongs to it.')
          : const BinRestoreResult(BinRestoreStatus.blocked,
              'The project this payment belonged to is gone.');
    }
    await into(projectPayments).insertOnConflictUpdate(pay);
    final incomeJson = p['income'] as Map<String, dynamic>?;
    if (incomeJson != null) {
      await into(records)
          .insertOnConflictUpdate(RecordRow.fromJson(incomeJson));
    } else {
      // Keep the invariant: every payment has its income record.
      await into(records).insert(AppDatabase.projectIncomeFor(project, pay));
    }
    return null;
  }

  Future<BinRestoreResult?> _restoreLoanPayment(Map<String, dynamic> p) async {
    final pay = LoanPayment.fromJson(p['payment'] as Map<String, dynamic>);
    final loan = await (select(records)..where((r) => r.id.equals(pay.loanId)))
        .getSingleOrNull();
    if (loan == null) {
      return await _binned('loan', 'record', pay.loanId)
          ? const BinRestoreResult(BinRestoreStatus.blocked,
              'Restore the loan first, this repayment belongs to it.')
          : const BinRestoreResult(BinRestoreStatus.blocked,
              'The loan this repayment belonged to is gone.');
    }
    await into(loanPayments).insertOnConflictUpdate(pay);
    // Never clear a settled mark: the snapshot is from before the delete and
    // the user may have settled the loan since. Only settle (same rule as
    // addLoanPayment), using the snapshot's own stamp when it had one.
    if (!loan.returned && await repaidTotal(pay.loanId) >= loan.amountMinor) {
      final at = p['loanReturnedAt'] as int?;
      if (p['loanReturned'] as bool? ?? false) {
        await restoreLoanReturned(
          pay.loanId,
          returned: true,
          returnedAt:
              at == null ? null : DateTime.fromMillisecondsSinceEpoch(at),
        );
      } else {
        await markLoanReturned(pay.loanId, returned: true);
      }
    }
    return null;
  }

  Future<void> _restoreCategory(Map<String, dynamic> p) async {
    final cat = CategoryRow.fromJson(p['category'] as Map<String, dynamic>);
    await into(categories).insertOnConflictUpdate(cat);
    // Re-link only rows that are still uncategorised: a row the user has
    // since given another category keeps it.
    final recordIds = [for (final i in p['recordIds'] as List) i as String];
    final projectIds = [for (final i in p['projectIds'] as List) i as String];
    if (recordIds.isNotEmpty) {
      await (update(records)
            ..where((r) => r.id.isIn(recordIds) & r.categoryId.isNull()))
          .write(RecordsCompanion(categoryId: Value(cat.id)));
    }
    if (projectIds.isNotEmpty) {
      await (update(projects)
            ..where((r) => r.id.isIn(projectIds) & r.categoryId.isNull()))
          .write(ProjectsCompanion(categoryId: Value(cat.id)));
    }
  }

  /// Drops entries older than [kBinRetention] and any instalment whose loan
  /// no longer exists (left behind by versions before the bin). Returns the
  /// number of bin entries purged.
  ///
  /// Two plain statements, no transaction: this runs at launch, beside the
  /// first queries, and must never hold the connection against them.
  Future<int> purgeExpiredBin(DateTime now) async {
    final cutoff = now.subtract(kBinRetention);
    final n = await (delete(trash)
          ..where((t) => t.deletedAt.isSmallerThanValue(cutoff)))
        .go();
    await customStatement(
        'DELETE FROM loan_payments WHERE loan_id NOT IN (SELECT id FROM records)');
    return n;
  }

  /// Permanently removes one entry.
  Future<void> purgeBinEntry(String binId) =>
      (delete(trash)..where((t) => t.id.equals(binId))).go();

  Future<int> emptyBin() => delete(trash).go();
}

/// Entries, newest first.
final trashProvider = StreamProvider<List<TrashRow>>(
  (ref) => ref.watch(databaseProvider).watchTrash(),
);

final trashCountProvider = StreamProvider<int>(
  (ref) => ref.watch(databaseProvider).watchTrashCount(),
);

/// Purges expired entries. Called on launch and resume. [clockProvider] keeps
/// it testable.
Future<void> purgeBinNow(WidgetRef ref) =>
    ref.read(databaseProvider).purgeExpiredBin(ref.read(clockProvider)());
