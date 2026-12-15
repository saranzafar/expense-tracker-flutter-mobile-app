import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:rxdart/rxdart.dart';
import 'package:uuid/uuid.dart';

import '../core/balances.dart';

part 'database.g.dart';

const _uuid = Uuid();

enum RecordType { expense, income, loanGiven, loanTaken }

/// Row order for [AppDatabase.watchRecords]. Newest is the default everywhere;
/// Activity's filter drawer offers the rest. [dueDate] is opt-in and puts open
/// loans that have an expected-return date first, soonest first (so overdue
/// ones lead), then everything else newest first.
enum RecordSort { newest, oldest, largest, smallest, dueDate }

@DataClassName('CategoryRow')
class Categories extends Table {
  TextColumn get id => text().clientDefault(() => _uuid.v4())();
  TextColumn get name => text()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('RecordRow')
class Records extends Table {
  TextColumn get id => text().clientDefault(() => _uuid.v4())();
  IntColumn get amountMinor => integer()();
  TextColumn get type => textEnum<RecordType>()();
  TextColumn get description => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  TextColumn get counterparty => text().nullable()();
  DateTimeColumn get expectedReturnAt => dateTime().nullable()();
  BoolColumn get returned => boolean().withDefault(const Constant(false))();
  DateTimeColumn get returnedAt => dateTime().nullable()();
  TextColumn get categoryId => text().nullable()();

  /// When set, this income record is the money side of a project payment
  /// (see [ProjectPayments]). Used to keep the two in sync on edit/delete.
  TextColumn get projectPaymentId => text().nullable()();

  /// When set, this expense record is **my share** of a group expense (see
  /// [GroupExpenses]). Amount and date are owned by the group; only the local
  /// category may be edited. See `applyGroupExpense`.
  TextColumn get groupExpenseId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class DashboardStats {
  final int incomeMinor;
  final int expenseMinor;
  final int outstandingLoanMinor;
  final int outstandingBorrowedMinor;
  final int monthIncomeMinor;
  final int monthExpenseMinor;
  final int outstandingLoanCount;
  final int outstandingBorrowedCount;

  /// Σ over groups (in the app currency) of positive net positions: what
  /// others owe you. Cash is not counted in [availableBalance] separately,
  /// see there.
  final int groupOwedToYou;

  /// Σ over groups (in the app currency) of negative net positions, as a
  /// positive number: what you owe others.
  final int groupYouOwe;

  const DashboardStats({
    required this.incomeMinor,
    required this.expenseMinor,
    required this.outstandingLoanMinor,
    required this.outstandingBorrowedMinor,
    required this.monthIncomeMinor,
    required this.monthExpenseMinor,
    required this.outstandingLoanCount,
    required this.outstandingBorrowedCount,
    this.groupOwedToYou = 0,
    this.groupYouOwe = 0,
  });

  /// Cash you can actually spend right now.
  ///
  /// Money you **lent** is subtracted: it left your pocket and hasn't come
  /// back. Money you **borrowed** is added: it is sitting in your pocket, and
  /// you owe it — the debt is real but it is not a reduction in available cash.
  ///
  /// Borrowed money used to be subtracted here, which double-counted it: the
  /// cash was never credited on the way in, and then the liability was
  /// deducted on top. It stayed invisible while the number could only move
  /// once. Instalments make it obvious — every repayment you made would have
  /// *raised* your balance, which is backwards — so the sign is fixed here.
  ///
  /// Groups: the ledger only holds **your share** of a group expense, but if
  /// you paid for everyone the whole amount left your pocket. Subtracting your
  /// net group position (owed to you minus what you owe) makes the number
  /// cash-correct: paying 1000 for five takes 200 (share) + 800 (owed to you)
  /// off. Settlements are not ledger records, so they move only the position.
  int get availableBalance =>
      incomeMinor -
      expenseMinor -
      outstandingLoanMinor +
      outstandingBorrowedMinor -
      (groupOwedToYou - groupYouOwe);

  static const empty = DashboardStats(
    incomeMinor: 0,
    expenseMinor: 0,
    outstandingLoanMinor: 0,
    outstandingBorrowedMinor: 0,
    monthIncomeMinor: 0,
    monthExpenseMinor: 0,
    outstandingLoanCount: 0,
    outstandingBorrowedCount: 0,
  );
}

@DataClassName('ProjectRow')
class Projects extends Table {
  TextColumn get id => text().clientDefault(() => _uuid.v4())();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  TextColumn get categoryId => text().nullable()();
  IntColumn get totalAmountMinor => integer()();
  DateTimeColumn get startDate => dateTime()();
  DateTimeColumn get endDate => dateTime().nullable()();

  /// Set when the user **explicitly** marks the project complete; null means
  /// ongoing. Deliberately not derived from payments — a project can be
  /// delivered while money is still owed, and fully paid while work continues.
  DateTimeColumn get completedAt => dateTime().nullable()();

  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ProjectPaymentRow')
class ProjectPayments extends Table {
  TextColumn get id => text().clientDefault(() => _uuid.v4())();
  TextColumn get projectId => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get paidAt => dateTime()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}

/// Instalments against a loan — money coming back on something you lent, or
/// money you paid back on something you borrowed.
///
/// Deliberately **not** mirrored into [Records], which is where this differs
/// from [ProjectPayments]. A project payment is new income entering your
/// finances, so it needs a record. A loan repayment is your own money
/// returning: minting an income record for it would inflate your lifetime
/// income and double-count against the balance, since the loan principal is
/// already carried in `outstanding*`. Instalments move the outstanding number
/// instead — see `watchStats`.
class LoanPayments extends Table {
  TextColumn get id => text().clientDefault(() => _uuid.v4())();

  /// The `records.id` of the loan row this repays.
  TextColumn get loanId => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get paidAt => dateTime()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {id};
}

// ── Groups (local cache of the Supabase schema, v8) ───────────────────────────
// Column names mirror the server (see supabase/migrations). Timestamps from the
// server are stored as drift DateTime (second precision); `updatedAt` is the
// server stamp once synced and the device clock for a not-yet-synced local edit.

@DataClassName('GroupRow')
class Groups extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get currency => text()();

  /// Null until the server has confirmed the group (the code is server-made).
  TextColumn get joinCode => text().nullable()();
  BoolColumn get simplifyDebts =>
      boolean().withDefault(const Constant(false))();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  /// LOCAL ONLY. My `GroupMembers.id` in this group. Stored rather than derived
  /// from the signed-in user so the balance stays correct while signed out or
  /// signed in as a different account. Never overwritten by a pull.
  TextColumn get myMemberId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('GroupMemberRow')
class GroupMembers extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text()();

  /// Null = placeholder (a person without the app).
  TextColumn get userId => text().nullable()();
  TextColumn get displayName => text()();
  TextColumn get role => text().withDefault(const Constant('member'))();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get leftAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('GroupExpenseRow')
class GroupExpenses extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text()();
  TextColumn get paidByMemberId => text()();
  IntColumn get amountMinor => integer()();
  TextColumn get description => text().nullable()();

  /// A name, not an id: categories are per-device.
  TextColumn get categoryName => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  TextColumn get splitMode => text()();
  TextColumn get createdByMemberId => text()();
  TextColumn get updatedByMemberId => text()();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('ExpenseShareRow')
class ExpenseShares extends Table {
  TextColumn get expenseId => text()();
  TextColumn get memberId => text()();
  IntColumn get owedMinor => integer()();

  /// Percent / shares input, kept only so the split can be re-edited.
  RealColumn get weight => real().nullable()();

  @override
  Set<Column> get primaryKey => {expenseId, memberId};
}

@DataClassName('SettlementRow')
class Settlements extends Table {
  TextColumn get id => text()();
  TextColumn get groupId => text()();
  TextColumn get fromMemberId => text()();
  TextColumn get toMemberId => text()();
  IntColumn get amountMinor => integer()();
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get deletedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// The outbox. One row per queued RPC, drained in `id` order.
///
/// [lastError] is set **only** for a permanent (validation / permission /
/// conflict) rejection: such a row is parked, never retried, and does not block
/// the ones behind it. A transient failure only bumps [attempts].
@DataClassName('PendingOpRow')
class PendingOps extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// `createGroup`, `addPlaceholder`, `claimPlaceholder`, `leaveGroup`,
  /// `upsertExpense`, `deleteExpense`, `upsertSettlement`, `deleteSettlement`,
  /// `setSimplify`.
  TextColumn get kind => text()();

  /// The RPC arguments, as the PostgREST named-param map.
  TextColumn get payloadJson => text()();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();

  /// The row this op is about (expense / settlement / member / group id). Lets
  /// a pull skip a row whose newer local edit is still queued.
  TextColumn get entityId => text().nullable()();
  TextColumn get groupId => text().nullable()();

  /// The Supabase user that was signed in when the op was queued. Drain only
  /// sends ops whose [userId] is the signed-in user, so a second account on the
  /// same device can never push the first one's queue. Null = queued with no
  /// known user; such an op is never sent.
  TextColumn get userId => text().nullable()();
}

@DataClassName('SyncStateRow')
class SyncState extends Table {
  TextColumn get groupId => text()();
  DateTimeColumn get lastPulledAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {groupId};
}

/// Thrown when something tries to delete a group-mirrored record, or change its
/// amount / date, from the personal side. The group owns those facts.
class GroupMirrorLockedException implements Exception {
  GroupMirrorLockedException(this.groupExpenseId, this.recordId);
  final String groupExpenseId;
  final String recordId;
  @override
  String toString() =>
      'GroupMirrorLockedException(record $recordId mirrors group expense $groupExpenseId)';
}

/// The label a binned record shows: its description, or the loan's
/// counterparty, or the type.
String recordBinTitle(RecordRow r) {
  final isLoan =
      r.type == RecordType.loanGiven || r.type == RecordType.loanTaken;
  final s = (isLoan ? r.counterparty : r.description)?.trim();
  if (s != null && s.isNotEmpty) return s;
  return switch (r.type) {
    RecordType.income => 'Income',
    RecordType.expense => 'Expense',
    RecordType.loanGiven => 'Loan given',
    RecordType.loanTaken => 'Loan taken',
  };
}

/// The recycle bin: one JSON snapshot per deleted thing (v9).
///
/// Snapshots, not soft-delete columns: the live tables never hold a deleted
/// row, so every balance / search / chart / invariant stays exactly as it was.
/// `kind` is one of `record · loan · project · projectPayment · loanPayment ·
/// category`. Group expenses and settlements never come here (the server has no
/// undelete). See `recycle_bin.dart`.
@DataClassName('TrashRow')
class Trash extends Table {
  TextColumn get id => text().clientDefault(() => _uuid.v4())();
  TextColumn get kind => text()();
  TextColumn get title => text()();
  IntColumn get amountMinor => integer().nullable()();
  DateTimeColumn get deletedAt =>
      dateTime().clientDefault(() => DateTime.now())();
  TextColumn get payloadJson => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
    tables: [
      Records,
      Categories,
      Projects,
      ProjectPayments,
      LoanPayments,
      Groups,
      GroupMembers,
      GroupExpenses,
      ExpenseShares,
      Settlements,
      PendingOps,
      SyncState,
      Trash,
    ])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());
  AppDatabase.forTesting(super.e);

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            // v1 dev data: drop old tables and create new schema.
            await customStatement('DROP TABLE IF EXISTS transactions');
            await customStatement('DROP TABLE IF EXISTS categories');
            await m.createTable(records);
          }
          if (from < 3) {
            await _addColumnIfMissing(m, records, records.categoryId);
            await m.createTable(categories);
          }
          if (from < 4) {
            await m.createTable(projects);
            await m.createTable(projectPayments);
          }
          if (from < 5) {
            await _addColumnIfMissing(m, records, records.projectPaymentId);
            // Backfill: every existing project payment becomes an income
            // record so older projects also count toward the balance.
            final pays = await select(projectPayments).get();
            for (final pay in pays) {
              final proj = await (select(projects)
                    ..where((p) => p.id.equals(pay.projectId)))
                  .getSingleOrNull();
              await into(records).insert(
                _projectIncomeCompanion(
                  projectName: proj?.name ?? 'Project',
                  projectCategoryId: proj?.categoryId,
                  amountMinor: pay.amountMinor,
                  note: pay.note,
                  paidAt: pay.paidAt,
                  paymentId: pay.id,
                ),
              );
            }
          }
          if (from < 6) {
            // Explicit project completion. No backfill: completion is a user
            // decision, so every pre-existing project starts as "Ongoing"
            // even if it is already fully paid.
            await _addColumnIfMissing(m, projects, projects.completedAt);
          }
          if (from < 7) {
            // Loan instalments. No backfill and no data rewrite: a loan that
            // was already marked returned stays returned, and one that wasn't
            // simply starts with no instalments, which reads as "nothing
            // repaid yet" — exactly what it meant before this table existed.
            await m.createTable(loanPayments);
          }
          if (from < 8) {
            // Groups cache + outbox. No backfill: there were no groups before
            // v8. Existing records are untouched; groupExpenseId is NULL for
            // all of them, which is exactly "not a group mirror".
            await m.createTable(groups);
            await m.createTable(groupMembers);
            await m.createTable(groupExpenses);
            await m.createTable(expenseShares);
            await m.createTable(settlements);
            await m.createTable(pendingOps);
            await m.createTable(syncState);
            await _addColumnIfMissing(m, records, records.groupExpenseId);
          }
          if (from < 9) {
            // Recycle bin. Additive and empty: nothing is backfilled and no
            // existing row is touched.
            await m.createTable(trash);
          }
        },
      );

  /// `ALTER TABLE ADD COLUMN` that is a no-op when the column is already
  /// there.
  ///
  /// A file can claim an older user_version than its tables: 1.0.x restores a
  /// Drive backup by swapping in the whole file 2.1 uploaded (a full v9
  /// database), then stamps it with its own version 7. Installing 2.1 over
  /// that re-ran the v8 step and failed on "duplicate column name:
  /// group_expense_id", so the database never opened. `createTable` is
  /// already IF NOT EXISTS; this makes the column steps match.
  Future<void> _addColumnIfMissing(
    Migrator m,
    TableInfo table,
    GeneratedColumn column,
  ) async {
    final cols = await customSelect(
      'SELECT name FROM pragma_table_info(?)',
      variables: [Variable.withString(table.actualTableName)],
    ).get();
    if (cols.any((r) => r.read<String>('name') == column.name)) return;
    await m.addColumn(table, column);
  }

  // --- Backup helpers ---
  /// Run a checkpointed snapshot of the DB into [destPath] via VACUUM INTO.
  /// Produces a consistent, app-stable copy without closing connections.
  Future<void> snapshotTo(String destPath) async {
    await customStatement("VACUUM INTO ?", [destPath]);
  }

  Future<int> countRecords() async {
    final row = await customSelect('SELECT COUNT(*) AS c FROM records')
        .getSingle();
    return row.read<int>('c');
  }

  Future<bool> isEmpty() async => (await countRecords()) == 0;

  /// Emits once whenever any table changes (insert/update/delete). Powers the
  /// debounced auto-backup so edits are saved to Drive without a button press.
  Stream<void> watchAnyChange() => tableUpdates();

  /// Case-insensitive "this column contains this text", with **no pattern
  /// language at all**.
  ///
  /// Deliberately `instr()` rather than `LIKE '%…%'`: LIKE would treat `%` and
  /// `_` in *user input* as wildcards — the seed data contains "Advance — 30%",
  /// so searching `30%` would match every row — and drift 2.21's `like()`
  /// exposes no ESCAPE clause. `instr` has no wildcards, so there is nothing to
  /// escape and no injection surface.
  ///
  /// A NULL column yields NULL, which is false in a WHERE — exactly right for
  /// the nullable description/counterparty columns.
  static Expression<bool> _containsCI(
          Expression<String> column, String needle) =>
      FunctionCallExpression<int>('instr', [
        column.lower(),
        Variable.withString(needle.toLowerCase()),
      ]).isBiggerThanValue(0);

  Stream<List<RecordRow>> watchRecords({
    RecordType? type,
    Set<RecordType>? typesIn,
    bool? loanReturned,
    DateTime? from,
    DateTime? to,
    int? limit,
    /// Category *filter* — an OR across the chosen categories, ANDed with
    /// everything else. Distinct from [categoryIdsIn], which is part of the
    /// free-text search's OR group; empty means "no category filter".
    List<String>? categoryIds,
    String? query,
    List<String>? categoryIdsIn,
    /// Inclusive amount bounds, minor units.
    int? minAmountMinor,
    int? maxAmountMinor,
    RecordSort sort = RecordSort.newest,
  }) {
    final q = select(records);
    if (type != null) q.where((r) => r.type.equalsValue(type));
    if (typesIn != null && typesIn.isNotEmpty) {
      q.where((r) => r.type.isInValues(typesIn.toList()));
    }
    if (loanReturned != null) {
      q.where((r) => r.returned.equals(loanReturned));
    }
    if (from != null) {
      q.where((r) => r.occurredAt.isBiggerOrEqualValue(from));
    }
    if (to != null) {
      q.where((r) => r.occurredAt.isSmallerOrEqualValue(to));
    }
    if (categoryIds != null && categoryIds.isNotEmpty) {
      q.where((r) => r.categoryId.isIn(categoryIds));
    }
    if (minAmountMinor != null) {
      q.where((r) => r.amountMinor.isBiggerOrEqualValue(minAmountMinor));
    }
    if (maxAmountMinor != null) {
      q.where((r) => r.amountMinor.isSmallerOrEqualValue(maxAmountMinor));
    }
    // Free-text search: ORed across the searchable text columns, then ANDed
    // with every filter above. `type` is a TEXT enum column and is deliberately
    // never searched. Category *names* live in another table and cannot be
    // joined here, so callers resolve matching ids and pass [categoryIdsIn].
    if (query != null && query.isNotEmpty) {
      q.where((r) => Expression.or([
            _containsCI(r.description, query),
            _containsCI(r.counterparty, query),
            if (categoryIdsIn != null && categoryIdsIn.isNotEmpty)
              r.categoryId.isIn(categoryIdsIn),
          ]));
    }
    q.orderBy(switch (sort) {
      RecordSort.newest => [
          (r) => OrderingTerm.desc(r.occurredAt),
          (r) => OrderingTerm.desc(r.createdAt),
        ],
      RecordSort.oldest => [
          (r) => OrderingTerm.asc(r.occurredAt),
          (r) => OrderingTerm.asc(r.createdAt),
        ],
      RecordSort.largest => [
          (r) => OrderingTerm.desc(r.amountMinor),
          (r) => OrderingTerm.desc(r.occurredAt),
        ],
      RecordSort.smallest => [
          (r) => OrderingTerm.asc(r.amountMinor),
          (r) => OrderingTerm.desc(r.occurredAt),
        ],
      RecordSort.dueDate => [
          // 0 = an open loan with a due date, 1 = everything else.
          (r) => OrderingTerm.asc(r.expectedReturnAt.isNull() | r.returned),
          // Soonest due first inside the first group; a constant 0 for the
          // rest so they fall through to newest-first below.
          (r) => OrderingTerm.asc(CustomExpression<int>(
              'CASE WHEN expected_return_at IS NOT NULL AND returned = 0 '
              'THEN expected_return_at ELSE 0 END')),
          (r) => OrderingTerm.desc(r.occurredAt),
          (r) => OrderingTerm.desc(r.createdAt),
        ],
    });
    if (limit != null) q.limit(limit);
    return q.watch();
  }

  Future<int?> earliestRecordYear() async {
    final q = selectOnly(records)
      ..addColumns([records.occurredAt.min()])
      ..limit(1);
    final row = await q.getSingleOrNull();
    final v = row?.read(records.occurredAt.min());
    return v?.year;
  }

  /// Insert or update a record.
  ///
  /// A group-mirrored record (my share of a group expense) may only change its
  /// category: amount, date, type and description belong to the group, so a
  /// personal edit of them would silently diverge from what everyone else
  /// sees. Throws [GroupMirrorLockedException]; the form should route to the
  /// group instead.
  Future<void> upsertRecord(RecordsCompanion data) async {
    if (data.id.present) {
      final existing = await (select(records)
            ..where((r) => r.id.equals(data.id.value)))
          .getSingleOrNull();
      final gid = existing?.groupExpenseId;
      if (existing != null && gid != null) {
        final changesLocked =
            (data.amountMinor.present &&
                data.amountMinor.value != existing.amountMinor) ||
            (data.occurredAt.present &&
                !data.occurredAt.value.isAtSameMomentAs(existing.occurredAt)) ||
            (data.type.present && data.type.value != existing.type) ||
            (data.description.present &&
                data.description.value != existing.description) ||
            (data.groupExpenseId.present && data.groupExpenseId.value != gid);
        if (changesLocked) throw GroupMirrorLockedException(gid, existing.id);
        // Only the local category is editable.
        await (update(records)..where((r) => r.id.equals(existing.id))).write(
          RecordsCompanion(
            categoryId: data.categoryId.present
                ? data.categoryId
                : const Value.absent(),
          ),
        );
        return;
      }
    }
    await transaction(() async {
      final before = data.id.present
          ? await (select(records)..where((r) => r.id.equals(data.id.value)))
              .getSingleOrNull()
          : null;
      await into(records).insertOnConflictUpdate(data);
      if (before != null) await _resettleAfterPrincipalEdit(before);
    });
  }

  /// Re-checks the settled mark after a loan's principal was edited.
  ///
  /// Like [addLoanPayment], it only acts on a transition: a loan that was
  /// covered by its instalments and no longer is re-opens, and one that was
  /// not covered and now is settles. A loan settled early by hand (repaid
  /// below the old principal) stays settled, and one re-opened by hand while
  /// covered stays open: an edit never overrides an explicit mark.
  Future<void> _resettleAfterPrincipalEdit(RecordRow before) async {
    final after = await (select(records)..where((r) => r.id.equals(before.id)))
        .getSingleOrNull();
    if (after == null || after.amountMinor == before.amountMinor) return;
    final isLoan = after.type == RecordType.loanGiven ||
        after.type == RecordType.loanTaken;
    if (!isLoan) return;
    final repaid = await repaidTotal(after.id);
    final wasCovered = repaid >= before.amountMinor;
    final isCovered = repaid >= after.amountMinor;
    if (wasCovered == isCovered) return;
    // Only move a mark that agreed with the old coverage.
    if (after.returned != wasCovered) return;
    await (update(records)..where((r) => r.id.equals(after.id))).write(
      RecordsCompanion(
        returned: Value(isCovered),
        returnedAt: Value(isCovered ? DateTime.now() : null),
      ),
    );
  }

  /// Writes one bin snapshot (same transaction as the delete that calls it).
  Future<String> _toBin({
    required String kind,
    required String title,
    int? amountMinor,
    required Map<String, Object?> payload,
  }) async {
    final id = _uuid.v4();
    await into(trash).insert(
      TrashCompanion.insert(
        id: Value(id),
        kind: kind,
        title: title,
        amountMinor: Value(amountMinor),
        deletedAt: Value(binClock()),
        payloadJson: jsonEncode(payload),
      ),
    );
    return id;
  }

  /// "Now" for bin stamps. Tests replace it; the app leaves it alone.
  DateTime Function() binClock = DateTime.now;

  /// Deletes a record (a loan takes its instalments with it) and, unless
  /// [bin] is false, snapshots everything removed into the recycle bin in the
  /// same transaction. Returns the bin id, or null when nothing was binned.
  /// Pass `bin: false` only to undo an add (a duplicate, a fresh payment).
  Future<String?> deleteRecord(String id, {bool bin = true}) async {
    return transaction(() async {
      final row =
          await (select(records)..where((r) => r.id.equals(id))).getSingleOrNull();
      final groupExpenseId = row?.groupExpenseId;
      if (groupExpenseId != null) {
        // A personal delete must not secretly remove a shared expense.
        throw GroupMirrorLockedException(groupExpenseId, id);
      }
      // If this record is the money side of a project payment, drop the
      // payment too so the project's "Paid" total stays consistent.
      final paymentId = row?.projectPaymentId;
      ProjectPaymentRow? payment;
      if (paymentId != null) {
        payment = await (select(projectPayments)
              ..where((p) => p.id.equals(paymentId)))
            .getSingleOrNull();
        await (delete(projectPayments)..where((p) => p.id.equals(paymentId)))
            .go();
      }
      // A loan's instalments key on its id: without this they were orphaned
      // forever once the loan was deleted.
      var instalments = const <LoanPayment>[];
      final isLoan = row != null &&
          (row.type == RecordType.loanGiven ||
              row.type == RecordType.loanTaken);
      if (isLoan) {
        instalments = await (select(loanPayments)
              ..where((p) => p.loanId.equals(id)))
            .get();
        await (delete(loanPayments)..where((p) => p.loanId.equals(id))).go();
      }
      await (delete(records)..where((r) => r.id.equals(id))).go();
      if (!bin || row == null) return null;
      return _toBin(
        kind: isLoan ? 'loan' : 'record',
        title: recordBinTitle(row),
        amountMinor: row.amountMinor,
        payload: {
          'record': row.toJson(),
          if (payment != null) 'payment': payment.toJson(),
          if (instalments.isNotEmpty)
            'loanPayments': [for (final p in instalments) p.toJson()],
        },
      );
    });
  }

  /// Keep a project payment in sync when its linked income record is edited
  /// from the Records screen.
  Future<void> syncProjectPaymentFromRecord(
    String paymentId, {
    required int amountMinor,
    required DateTime paidAt,
  }) =>
      (update(projectPayments)..where((p) => p.id.equals(paymentId))).write(
        ProjectPaymentsCompanion(
          amountMinor: Value(amountMinor),
          paidAt: Value(paidAt),
        ),
      );

  Future<void> markLoanReturned(String id, {required bool returned}) async {
    await (update(records)..where((r) => r.id.equals(id))).write(
      RecordsCompanion(
        returned: Value(returned),
        returnedAt: Value(returned ? DateTime.now() : null),
      ),
    );
  }

  /// Undo for a settle / re-open: writes back exactly what was there before
  /// ([returnedAt] included), rather than re-deriving the date from now.
  Future<void> restoreLoanReturned(
    String id, {
    required bool returned,
    required DateTime? returnedAt,
  }) async {
    await (update(records)..where((r) => r.id.equals(id))).write(
      RecordsCompanion(
        returned: Value(returned),
        returnedAt: Value(returned ? returnedAt : null),
      ),
    );
  }

  // ── Loan instalments ────────────────────────────────────────────────────────

  Stream<RecordRow?> watchLoan(String id) =>
      (select(records)..where((r) => r.id.equals(id))).watchSingleOrNull();

  Stream<List<LoanPayment>> watchLoanPayments(String loanId) =>
      (select(loanPayments)
            ..where((p) => p.loanId.equals(loanId))
            ..orderBy([(p) => OrderingTerm.asc(p.paidAt)]))
          .watch();

  /// Total repaid per loan id, for every loan at once.
  ///
  /// One grouped query rather than one per row: the loans list renders every
  /// outstanding loan, and a per-row query would be N subscriptions that all
  /// re-fire on any write.
  Stream<Map<String, int>> watchRepaidTotals() {
    final loanId = loanPayments.loanId;
    final total = loanPayments.amountMinor.sum();
    final q = selectOnly(loanPayments)
      ..addColumns([loanId, total])
      ..groupBy([loanId]);
    return q.watch().map((rows) => {
          for (final row in rows) row.read(loanId)!: row.read(total) ?? 0,
        });
  }

  /// Adds an instalment and, when the loan is now fully covered, marks it
  /// settled in the same transaction.
  ///
  /// Auto-settling is a convenience, not a derivation: [markLoanReturned] can
  /// still settle a loan early (you forgave the rest) or re-open one, and this
  /// never contradicts that — it only fires on the transition into fully-paid.
  Future<void> addLoanPayment({
    required String loanId,
    required int amountMinor,
    String? note,
    required DateTime paidAt,
  }) async {
    await transaction(() async {
      await into(loanPayments).insert(
        LoanPaymentsCompanion.insert(
          loanId: loanId,
          amountMinor: amountMinor,
          note: Value(note),
          paidAt: paidAt,
        ),
      );
      await _settleIfCovered(loanId);
    });
  }

  /// Undo for [deleteLoanPayment]: puts [payment] back as it was (same id and
  /// createdAt) and the loan's settled mark exactly as it was before the
  /// delete, rather than re-deriving it from the new total.
  Future<void> restoreLoanPayment(
    LoanPayment payment, {
    required bool loanReturned,
    required DateTime? loanReturnedAt,
  }) async {
    await transaction(() async {
      await into(loanPayments).insertOnConflictUpdate(payment);
      await restoreLoanReturned(
        payment.loanId,
        returned: loanReturned,
        returnedAt: loanReturnedAt,
      );
    });
  }

  /// Deletes one instalment (re-opening the loan if it no longer covers it).
  /// Binned unless [bin] is false; the snapshot keeps the loan's settled mark
  /// from before, so a restore puts it back exactly. Returns the bin id.
  Future<String?> deleteLoanPayment(String paymentId, {bool bin = true}) {
    return transaction(() async {
      final pay = await (select(loanPayments)
            ..where((p) => p.id.equals(paymentId)))
          .getSingleOrNull();
      if (pay == null) return null;
      final loan = await (select(records)
            ..where((r) => r.id.equals(pay.loanId)))
          .getSingleOrNull();
      await (delete(loanPayments)..where((p) => p.id.equals(paymentId))).go();
      await _reopenIfUncovered(pay.loanId, removedMinor: pay.amountMinor);
      if (!bin) return null;
      return _toBin(
        kind: 'loanPayment',
        title: loan == null ? 'Repayment' : 'Repayment · ${recordBinTitle(loan)}',
        amountMinor: pay.amountMinor,
        payload: {
          'payment': pay.toJson(),
          'loanId': pay.loanId,
          'loanReturned': loan?.returned ?? false,
          'loanReturnedAt': loan?.returnedAt?.millisecondsSinceEpoch,
        },
      );
    });
  }

  /// Sum of instalments against one loan.
  Future<int> repaidTotal(String loanId) async {
    final total = loanPayments.amountMinor.sum();
    final row = await (selectOnly(loanPayments)
          ..addColumns([total])
          ..where(loanPayments.loanId.equals(loanId)))
        .getSingle();
    return row.read(total) ?? 0;
  }

  /// Settles an open loan once its instalments cover the principal. Never
  /// re-opens: a loan settled early by [markLoanReturned] (the rest forgiven)
  /// stays settled whatever is added to it.
  Future<void> _settleIfCovered(String loanId) async {
    final loan = await (select(records)..where((r) => r.id.equals(loanId)))
        .getSingleOrNull();
    if (loan == null || loan.returned) return;
    final repaid = await repaidTotal(loanId);
    if (repaid < loan.amountMinor) return;
    await (update(records)..where((r) => r.id.equals(loanId))).write(
      RecordsCompanion(
        returned: const Value(true),
        returnedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Re-opens a settled loan that removing [removedMinor] of instalments has
  /// dropped below its principal, but only when the instalments covered it
  /// before the removal (the settle was, or could have been, automatic). A
  /// loan settled while still short was forgiven by hand, and that mark is
  /// never overridden.
  Future<void> _reopenIfUncovered(
    String loanId, {
    required int removedMinor,
  }) async {
    final loan = await (select(records)..where((r) => r.id.equals(loanId)))
        .getSingleOrNull();
    if (loan == null || !loan.returned) return;
    final repaid = await repaidTotal(loanId);
    final wasCovered = repaid + removedMinor >= loan.amountMinor;
    if (!wasCovered || repaid >= loan.amountMinor) return;
    await (update(records)..where((r) => r.id.equals(loanId))).write(
      const RecordsCompanion(returned: Value(false), returnedAt: Value(null)),
    );
  }

  Stream<List<CategoryRow>> watchCategories() =>
      (select(categories)..orderBy([(c) => OrderingTerm.asc(c.name)])).watch();

  Future<CategoryRow> addCategory(String name) async {
    final id = _uuid.v4();
    await into(categories).insert(
      CategoriesCompanion.insert(id: Value(id), name: name),
    );
    return (select(categories)..where((c) => c.id.equals(id))).getSingle();
  }

  Future<void> renameCategory(String id, String name) =>
      (update(categories)..where((c) => c.id.equals(id)))
          .write(CategoriesCompanion(name: Value(name)));

  /// Deletes a category. The bin snapshot also records which records and
  /// projects pointed at it, so a restore can re-link exactly those.
  Future<String?> deleteCategory(String id) => transaction(() async {
        final cat = await (select(categories)..where((c) => c.id.equals(id)))
            .getSingleOrNull();
        final recordIds = await (selectOnly(records)
              ..addColumns([records.id])
              ..where(records.categoryId.equals(id)))
            .map((r) => r.read(records.id)!)
            .get();
        final projectIds = await (selectOnly(projects)
              ..addColumns([projects.id])
              ..where(projects.categoryId.equals(id)))
            .map((r) => r.read(projects.id)!)
            .get();
        // Null out references so existing records/projects don't become orphaned.
        await (update(records)..where((r) => r.categoryId.equals(id)))
            .write(const RecordsCompanion(categoryId: Value(null)));
        await (update(projects)..where((p) => p.categoryId.equals(id)))
            .write(const ProjectsCompanion(categoryId: Value(null)));
        await (delete(categories)..where((c) => c.id.equals(id))).go();
        if (cat == null) return null;
        return _toBin(
          kind: 'category',
          title: cat.name,
          payload: {
            'category': cat.toJson(),
            'recordIds': recordIds,
            'projectIds': projectIds,
          },
        );
      });

  /// [currencyCode] limits the group position to groups in the app currency
  /// (there is no FX conversion; other-currency groups are shown separately).
  /// Null includes every group.
  Stream<DashboardStats> watchStats({String? currencyCode}) {
    // Three streams: records, loan repaid totals (outstanding is `principal -
    // repaid`) and the group position (settlements are not ledger records, so
    // a records-only watch would go stale after one).
    return Rx.combineLatest3<List<RecordRow>, Map<String, int>,
            Map<String, int>, DashboardStats>(
        select(records).watch(),
        watchRepaidTotals(),
        watchGroupPositions(currencyCode: currencyCode),
        (rows, repaidBy, positions) {
      int owedToYou = 0, youOwe = 0;
      for (final v in positions.values) {
        if (v > 0) owedToYou += v;
        if (v < 0) youOwe += -v;
      }
      final now = DateTime.now();
      final monthStart = DateTime(now.year, now.month, 1);
      final nextMonth = DateTime(now.year, now.month + 1, 1);

      int income = 0, expense = 0, outLoan = 0, outCount = 0;
      int outBorrowed = 0, outBorrowedCount = 0;
      int monthInc = 0, monthExp = 0;
      for (final r in rows) {
        switch (r.type) {
          case RecordType.income:
            income += r.amountMinor;
            if (!r.occurredAt.isBefore(monthStart) &&
                r.occurredAt.isBefore(nextMonth)) {
              monthInc += r.amountMinor;
            }
            break;
          case RecordType.expense:
            expense += r.amountMinor;
            if (!r.occurredAt.isBefore(monthStart) &&
                r.occurredAt.isBefore(nextMonth)) {
              monthExp += r.amountMinor;
            }
            break;
          // Outstanding is what is *still* owed. Clamped at zero so an
          // overpayment can't turn into negative debt and quietly inflate the
          // balance; the surplus is the loan's business, not the dashboard's.
          case RecordType.loanGiven:
            if (!r.returned) {
              final left = r.amountMinor - (repaidBy[r.id] ?? 0);
              if (left > 0) {
                outLoan += left;
                outCount += 1;
              }
            }
            break;
          case RecordType.loanTaken:
            if (!r.returned) {
              final left = r.amountMinor - (repaidBy[r.id] ?? 0);
              if (left > 0) {
                outBorrowed += left;
                outBorrowedCount += 1;
              }
            }
            break;
        }
      }
      return DashboardStats(
        incomeMinor: income,
        expenseMinor: expense,
        outstandingLoanMinor: outLoan,
        outstandingBorrowedMinor: outBorrowed,
        monthIncomeMinor: monthInc,
        monthExpenseMinor: monthExp,
        outstandingLoanCount: outCount,
        outstandingBorrowedCount: outBorrowedCount,
        groupOwedToYou: owedToYou,
        groupYouOwe: youOwe,
      );
    });
  }

  // ── Groups ──────────────────────────────────────────────────────────────────
  //
  // Local-first: every write is ONE transaction that changes the local cache,
  // maintains the share record (the mirror invariant) and enqueues the RPC in
  // `pending_ops`. Callers then kick `GroupSyncService.drain()`.

  /// Groups I am still in. A group I have left stays cached (history, mirror
  /// records) but drops out of the list.
  Stream<List<GroupRow>> watchGroups() => (select(groups)
        ..where((g) =>
            g.deletedAt.isNull() &
            notExistsQuery(select(groupMembers)
              ..where((m) =>
                  m.id.equalsExp(g.myMemberId) & m.leftAt.isNotNull())))
        ..orderBy([(g) => OrderingTerm.asc(g.name)]))
      .watch();

  Stream<GroupRow?> watchGroup(String id) =>
      (select(groups)..where((g) => g.id.equals(id))).watchSingleOrNull();

  /// Ids of the groups [userId] is an active (not left) member of. Cached
  /// groups of another account on this phone are not in it: writes there
  /// would be queued under the wrong user and rejected by the server.
  Stream<Set<String>> watchGroupIdsForUser(String userId) =>
      (selectOnly(groupMembers)
            ..addColumns([groupMembers.groupId])
            ..where(groupMembers.userId.equals(userId) &
                groupMembers.leftAt.isNull()))
          .watch()
          .map((rows) => {for (final r in rows) r.read(groupMembers.groupId)!});

  /// One-shot read (the join flow needs the members right after the pull).
  Future<List<GroupMemberRow>> groupMembersOnce(String groupId) =>
      (select(groupMembers)..where((m) => m.groupId.equals(groupId))).get();

  Stream<List<GroupMemberRow>> watchGroupMembers(String groupId) =>
      (select(groupMembers)
            ..where((m) => m.groupId.equals(groupId))
            ..orderBy([(m) => OrderingTerm.asc(m.displayName)]))
          .watch();

  /// Live (non-deleted) expenses, newest first. [limit] paginates like Records.
  Stream<List<GroupExpenseRow>> watchGroupExpenses(String groupId,
      {int? limit}) {
    final q = select(groupExpenses)
      ..where((e) => e.groupId.equals(groupId) & e.deletedAt.isNull())
      ..orderBy([
        (e) => OrderingTerm.desc(e.occurredAt),
        (e) => OrderingTerm.desc(e.updatedAt),
      ]);
    if (limit != null) q.limit(limit);
    return q.watch();
  }

  Stream<List<ExpenseShareRow>> watchSharesForExpense(String expenseId) =>
      (select(expenseShares)..where((s) => s.expenseId.equals(expenseId)))
          .watch();

  Stream<List<SettlementRow>> watchGroupSettlements(String groupId) =>
      (select(settlements)
            ..where((s) => s.groupId.equals(groupId) & s.deletedAt.isNull())
            ..orderBy([(s) => OrderingTerm.desc(s.occurredAt)]))
          .watch();

  /// My member id in [groupId], or null if unknown (not yet synced).
  Stream<String?> watchMyMemberId(String groupId) => (selectOnly(groups)
        ..addColumns([groups.myMemberId])
        ..where(groups.id.equals(groupId)))
      .watchSingleOrNull()
      .map((r) => r?.read(groups.myMemberId));

  /// Inputs for `netBalances` / `simplifyDebts` for one group.
  Stream<({List<GroupExpenseLite> expenses, List<SettlementLite> settlements})>
      watchGroupBalanceInputs(String groupId) {
    final exp = (select(groupExpenses)
          ..where((e) => e.groupId.equals(groupId) & e.deletedAt.isNull()))
        .watch();
    final shares = (select(expenseShares)).watch();
    final sett = (select(settlements)
          ..where((s) => s.groupId.equals(groupId) & s.deletedAt.isNull()))
        .watch();
    return Rx.combineLatest3(exp, shares, sett, (e, sh, st) {
      final byExpense = <String, Map<String, int>>{};
      for (final s in sh) {
        (byExpense[s.expenseId] ??= {})[s.memberId] = s.owedMinor;
      }
      return (
        expenses: [
          for (final x in e)
            GroupExpenseLite(
                paidBy: x.paidByMemberId, shares: byExpense[x.id] ?? const {}),
        ],
        settlements: [
          for (final x in st)
            SettlementLite(
                from: x.fromMemberId, to: x.toMemberId, amountMinor: x.amountMinor),
        ],
      );
    });
  }

  /// groupId → my net position, for groups with a known `myMemberId` whose
  /// currency equals [currencyCode] (null = every currency).
  ///
  /// `Σ(expenses I paid) − Σ(my shares) + Σ(settlements I paid out) −
  /// Σ(settlements paid to me)`. Positive = others owe me.
  Stream<Map<String, int>> watchGroupPositions({String? currencyCode}) {
    return Rx.combineLatest4<List<GroupRow>, List<GroupExpenseRow>,
        List<ExpenseShareRow>, List<SettlementRow>, Map<String, int>>(
      (select(groups)..where((g) => g.deletedAt.isNull())).watch(),
      (select(groupExpenses)..where((e) => e.deletedAt.isNull())).watch(),
      select(expenseShares).watch(),
      (select(settlements)..where((s) => s.deletedAt.isNull())).watch(),
      (gs, es, shares, ss) {
        final want = currencyCode?.toUpperCase();
        final mine = <String, String>{}; // groupId -> my member id
        for (final g in gs) {
          final m = g.myMemberId;
          if (m == null) continue;
          if (want != null && g.currency.toUpperCase() != want) continue;
          mine[g.id] = m;
        }
        final pos = <String, int>{for (final id in mine.keys) id: 0};
        final groupOf = <String, String>{};
        for (final e in es) {
          final me = mine[e.groupId];
          if (me == null) continue;
          groupOf[e.id] = e.groupId;
          if (e.paidByMemberId == me) {
            pos[e.groupId] = pos[e.groupId]! + e.amountMinor;
          }
        }
        for (final s in shares) {
          final gid = groupOf[s.expenseId];
          if (gid == null || s.memberId != mine[gid]) continue;
          pos[gid] = pos[gid]! - s.owedMinor;
        }
        for (final s in ss) {
          final me = mine[s.groupId];
          if (me == null) continue;
          if (s.fromMemberId == me) pos[s.groupId] = pos[s.groupId]! + s.amountMinor;
          if (s.toMemberId == me) pos[s.groupId] = pos[s.groupId]! - s.amountMinor;
        }
        return pos;
      },
    );
  }

  // ── Outbox ──

  /// Ops still waiting to be sent (excludes parked, permanently-failed ones).
  Stream<int> watchPendingOpsCount() {
    final c = pendingOps.id.count();
    return (selectOnly(pendingOps)
          ..addColumns([c])
          ..where(pendingOps.lastError.isNull()))
        .watchSingle()
        .map((r) => r.read(c) ?? 0);
  }

  /// [watchPendingOpsCount] for [userId] only: the ops that will actually go
  /// out under this account. Other accounts' ops and ops with no user stay
  /// parked (see [sendableOpsFor]), so they are not "waiting to sync".
  Stream<int> watchPendingOpsCountFor(String userId) {
    final c = pendingOps.id.count();
    return (selectOnly(pendingOps)
          ..addColumns([c])
          ..where(pendingOps.lastError.isNull() &
              pendingOps.userId.equals(userId)))
        .watchSingle()
        .map((r) => r.read(c) ?? 0);
  }

  Stream<List<PendingOpRow>> watchFailedOps() => (select(pendingOps)
        ..where((o) => o.lastError.isNotNull())
        ..orderBy([(o) => OrderingTerm.asc(o.id)]))
      .watch();

  /// Sendable ops in enqueue order.
  Future<List<PendingOpRow>> sendableOps() => (select(pendingOps)
        ..where((o) => o.lastError.isNull())
        ..orderBy([(o) => OrderingTerm.asc(o.id)]))
      .get();

  /// [sendableOps] queued by [userId]. Everyone else's stay parked, untouched.
  Future<List<PendingOpRow>> sendableOpsFor(String userId) =>
      (select(pendingOps)
            ..where((o) => o.lastError.isNull() & o.userId.equals(userId))
            ..orderBy([(o) => OrderingTerm.asc(o.id)]))
          .get();

  /// Resolves the signed-in user id at enqueue time. Bound by
  /// `GroupSyncService` so no write path has to thread the id by hand.
  String? Function()? opUserId;

  Future<Set<String>> pendingEntityIds() async {
    final rows = await sendableOps();
    return {
      for (final o in rows)
        if (o.entityId != null) o.entityId!,
    };
  }

  Future<void> deleteOp(int id) =>
      (delete(pendingOps)..where((o) => o.id.equals(id))).go();

  Future<void> markOpFailed(int id, String error) =>
      (update(pendingOps)..where((o) => o.id.equals(id))).write(
        PendingOpsCompanion(
          lastError: Value(error),
          attempts: const Value.absent(),
        ),
      );

  Future<void> bumpOpAttempts(int id) => customStatement(
      'UPDATE pending_ops SET attempts = attempts + 1 WHERE id = ?', [id]);

  /// Un-park permanently failed ops so the next drain tries them again.
  Future<void> retryFailedOps() =>
      (update(pendingOps)..where((o) => o.lastError.isNotNull()))
          .write(const PendingOpsCompanion(lastError: Value(null)));

  Future<void> discardOp(int id) => deleteOp(id);

  Future<void> _enqueue(
    String kind,
    Map<String, dynamic> payload, {
    String? entityId,
    String? groupId,
    String? userId,
  }) =>
      into(pendingOps).insert(PendingOpsCompanion.insert(
        kind: kind,
        payloadJson: jsonEncode(payload),
        entityId: Value(entityId),
        groupId: Value(groupId),
        userId: Value(userId ?? opUserId?.call()),
      ));

  // ── Local-first writes ──

  /// Creates a group locally (owner + placeholders, all ids client-made so the
  /// server rows match the cache) and queues `create_group`. Returns the id.
  Future<String> createGroupLocal({
    String? id,
    required String name,
    required String currency,
    required String ownerUserId,
    required String ownerDisplayName,
    List<String> placeholderNames = const [],
  }) async {
    final gid = id ?? _uuid.v4();
    final ownerMemberId = _uuid.v4();
    final names = [for (final n in placeholderNames) n.trim()];
    final placeholderIds = [for (final _ in names) _uuid.v4()];
    final cleanName = name.trim();
    final cleanCurrency = currency.trim();
    await transaction(() async {
      await into(groups).insert(GroupsCompanion.insert(
        id: gid,
        name: cleanName,
        currency: cleanCurrency,
        createdBy: Value(ownerUserId),
        myMemberId: Value(ownerMemberId),
      ));
      await into(groupMembers).insert(GroupMembersCompanion.insert(
        id: ownerMemberId,
        groupId: gid,
        userId: Value(ownerUserId),
        displayName: ownerDisplayName,
        role: const Value('owner'),
      ));
      for (var i = 0; i < names.length; i++) {
        await into(groupMembers).insert(GroupMembersCompanion.insert(
          id: placeholderIds[i],
          groupId: gid,
          displayName: names[i],
        ));
      }
      await _enqueue(
        'createGroup',
        {
          'p_id': gid,
          'p_name': cleanName,
          'p_currency': cleanCurrency,
          'p_placeholder_names': names,
          'p_owner_member_id': ownerMemberId,
          'p_placeholder_ids': placeholderIds,
        },
        entityId: gid,
        groupId: gid,
        userId: ownerUserId,
      );
    });
    return gid;
  }

  /// Adds a placeholder person to a group. Returns the new member id.
  Future<String> addPlaceholder(String groupId, String name) async {
    final mid = _uuid.v4();
    final clean = name.trim();
    await transaction(() async {
      await into(groupMembers).insert(GroupMembersCompanion.insert(
        id: mid,
        groupId: groupId,
        displayName: clean,
      ));
      await _enqueue(
        'addPlaceholder',
        {'p_group_id': groupId, 'p_name': clean, 'p_id': mid},
        entityId: mid,
        groupId: groupId,
      );
    });
    return mid;
  }

  /// "That placeholder is me." Binds the placeholder to [myUserId], drops my
  /// fresh membership row (the server deletes it too) and points `myMemberId`
  /// at the placeholder so its expense history is mine. Requires that I already
  /// joined the group (the server rejects a claim from a non-member).
  Future<void> claimPlaceholder({
    required String placeholderId,
    required String myUserId,
  }) async {
    await transaction(() async {
      final target = await (select(groupMembers)
            ..where((m) => m.id.equals(placeholderId)))
          .getSingle();
      final g = await (select(groups)..where((g) => g.id.equals(target.groupId)))
          .getSingleOrNull();
      final oldMe = g?.myMemberId;
      await (update(groupMembers)..where((m) => m.id.equals(placeholderId)))
          .write(GroupMembersCompanion(
        userId: Value(myUserId),
        updatedAt: Value(DateTime.now()),
      ));
      if (oldMe != null && oldMe != placeholderId) {
        await (delete(groupMembers)..where((m) => m.id.equals(oldMe))).go();
      }
      await (update(groups)..where((x) => x.id.equals(target.groupId)))
          .write(GroupsCompanion(myMemberId: Value(placeholderId)));
      await _enqueue(
        'claimPlaceholder',
        {'p_member_id': placeholderId},
        entityId: placeholderId,
        groupId: target.groupId,
      );
    });
  }

  /// Saves (creates or edits) a group expense. ONE transaction: upsert the
  /// expense, replace its shares, write/update/remove **my** mirror record,
  /// enqueue `upsert_expense`. [shares] is memberId → owed minor units and must
  /// sum to the amount (the server rejects anything else permanently).
  Future<void> saveGroupExpense({
    required GroupExpensesCompanion expense,
    required Map<String, int> shares,
    required String myMemberId,
    String? localCategoryId,
    Map<String, double>? weights,
    String? appCurrencyCode,
  }) async {
    if (!expense.id.present || !expense.amountMinor.present) {
      throw ArgumentError('expense needs id and amountMinor');
    }
    if (shares.isEmpty) throw ArgumentError('shares must not be empty');
    if (shares.values.fold(0, (a, b) => a + b) != expense.amountMinor.value) {
      throw ArgumentError('shares must sum to the expense amount');
    }
    await transaction(() async {
      final id = expense.id.value;
      final existing = await (select(groupExpenses)
            ..where((e) => e.id.equals(id)))
          .getSingleOrNull();
      var c = expense.copyWith(updatedAt: Value(DateTime.now()));
      if (existing != null) {
        c = c.copyWith(createdByMemberId: const Value.absent());
      } else if (!c.createdByMemberId.present) {
        c = c.copyWith(createdByMemberId: Value(myMemberId));
      }
      if (!c.updatedByMemberId.present) {
        c = c.copyWith(updatedByMemberId: Value(myMemberId));
      }
      await applyGroupExpense(c, shares,
          weights: weights,
          myMemberId: myMemberId,
          localCategoryId: localCategoryId,
          appCurrencyCode: appCurrencyCode);
      final row =
          await (select(groupExpenses)..where((e) => e.id.equals(id))).getSingle();
      await _enqueue(
        'upsertExpense',
        {
          'p_expense': {
            'id': row.id,
            'group_id': row.groupId,
            'paid_by_member_id': row.paidByMemberId,
            'amount_minor': row.amountMinor,
            'description': row.description,
            'category_name': row.categoryName,
            'occurred_at': row.occurredAt.toUtc().toIso8601String(),
            'split_mode': row.splitMode,
          },
          'p_shares': [
            for (final e in shares.entries)
              {
                'member_id': e.key,
                'owed_minor': e.value,
                if (weights?[e.key] != null) 'weight': weights![e.key],
              },
          ],
        },
        entityId: row.id,
        groupId: row.groupId,
      );
    });
  }

  /// Soft-deletes a group expense locally (tombstone), drops my mirror and
  /// queues `delete_expense`.
  Future<void> deleteGroupExpense(String id) async {
    await transaction(() async {
      final row = await (select(groupExpenses)..where((e) => e.id.equals(id)))
          .getSingleOrNull();
      if (row == null) return;
      await applyGroupExpenseDeleted(id);
      await _enqueue('deleteExpense', {'p_id': id},
          entityId: id, groupId: row.groupId);
    });
  }

  /// Records "from paid to" locally and queues `record_settlement`.
  Future<String> recordSettlement({
    String? id,
    required String groupId,
    required String fromMemberId,
    required String toMemberId,
    required int amountMinor,
    DateTime? occurredAt,
  }) async {
    final sid = id ?? _uuid.v4();
    final when = occurredAt ?? DateTime.now();
    await transaction(() async {
      await into(settlements).insertOnConflictUpdate(SettlementsCompanion.insert(
        id: sid,
        groupId: groupId,
        fromMemberId: fromMemberId,
        toMemberId: toMemberId,
        amountMinor: amountMinor,
        occurredAt: when,
        updatedAt: Value(DateTime.now()),
      ));
      await _enqueue(
        'upsertSettlement',
        {
          'p_row': {
            'id': sid,
            'group_id': groupId,
            'from_member_id': fromMemberId,
            'to_member_id': toMemberId,
            'amount_minor': amountMinor,
            'occurred_at': when.toUtc().toIso8601String(),
          },
        },
        entityId: sid,
        groupId: groupId,
      );
    });
    return sid;
  }

  Future<void> deleteSettlement(String id) async {
    await transaction(() async {
      final row = await (select(settlements)..where((s) => s.id.equals(id)))
          .getSingleOrNull();
      if (row == null) return;
      final now = DateTime.now();
      await (update(settlements)..where((s) => s.id.equals(id))).write(
          SettlementsCompanion(deletedAt: Value(now), updatedAt: Value(now)));
      await _enqueue('deleteSettlement', {'p_id': id},
          entityId: id, groupId: row.groupId);
    });
  }

  /// Owner-only on the server. Flips the cached flag now (so the plan list
  /// re-renders at once) and queues `set_simplify_debts`.
  Future<void> setSimplifyDebts(String groupId, bool value) async {
    await transaction(() async {
      await (update(groups)..where((g) => g.id.equals(groupId))).write(
          GroupsCompanion(
              simplifyDebts: Value(value), updatedAt: Value(DateTime.now())));
      await _enqueue(
          'setSimplify', {'p_group_id': groupId, 'p_value': value},
          entityId: groupId, groupId: groupId);
    });
  }

  /// Marks me as having left (mirrors stay: they are my history) and queues
  /// `leave_group`. The server refuses while my balance is non-zero; the sync
  /// service then re-pulls so this local mark is reverted.
  Future<void> leaveGroup(String groupId) async {
    await transaction(() async {
      final g = await (select(groups)..where((g) => g.id.equals(groupId)))
          .getSingleOrNull();
      final me = g?.myMemberId;
      if (me != null) {
        final now = DateTime.now();
        await (update(groupMembers)..where((m) => m.id.equals(me))).write(
            GroupMembersCompanion(leftAt: Value(now), updatedAt: Value(now)));
      }
      await _enqueue('leaveGroup', {'p_group_id': groupId},
          entityId: groupId, groupId: groupId);
    });
  }

  // ── The mirror invariant ──

  /// Writes an expense + its shares and brings **my** mirror record in line.
  /// Used by local saves and sync pulls alike.
  ///
  /// Every non-deleted expense with a share for me where `owedMinor > 0` has
  /// exactly one expense [Records] row pointing back at it; otherwise none.
  /// [myMemberId] defaults to the group's stored `myMemberId`.
  /// [localCategoryId] wins; otherwise an existing mirror keeps its category
  /// (the category is local-only); otherwise it is resolved from `categoryName`.
  ///
  /// [appCurrencyCode] is the app's display currency. The ledger is single
  /// currency, so a group in any other currency gets **no** mirror (and loses
  /// an existing one): its amounts must not be summed into a ledger in a
  /// different currency. Null skips the check (tests, callers with no app
  /// context). Production callers get it from `GroupSyncService.appCurrency`.
  Future<void> applyGroupExpense(
    GroupExpensesCompanion expense,
    Map<String, int> shares, {
    Map<String, double>? weights,
    String? myMemberId,
    String? localCategoryId,
    String? appCurrencyCode,
  }) {
    return transaction(() async {
      final id = expense.id.value;
      final had = await (select(groupExpenses)..where((x) => x.id.equals(id)))
          .getSingleOrNull();
      if (had == null) {
        await into(groupExpenses).insert(expense);
      } else {
        // Partial companions are fine for an edit (e.g. createdBy is kept).
        await (update(groupExpenses)..where((x) => x.id.equals(id)))
            .write(expense);
      }
      await (delete(expenseShares)..where((s) => s.expenseId.equals(id))).go();
      for (final e in shares.entries) {
        await into(expenseShares).insert(ExpenseSharesCompanion.insert(
          expenseId: id,
          memberId: e.key,
          owedMinor: e.value,
          weight: Value(weights?[e.key]),
        ));
      }
      final row =
          await (select(groupExpenses)..where((x) => x.id.equals(id))).getSingle();
      await _syncMirror(
          row, shares, myMemberId, localCategoryId, appCurrencyCode);
    });
  }

  /// Tombstones an expense and removes my mirror. [deletedAt]/[updatedAt]
  /// default to now (local delete); a sync pull passes the server's.
  Future<void> applyGroupExpenseDeleted(String id,
      {DateTime? deletedAt, DateTime? updatedAt}) {
    return transaction(() async {
      final now = DateTime.now();
      await (update(groupExpenses)..where((e) => e.id.equals(id))).write(
        GroupExpensesCompanion(
          deletedAt: Value(deletedAt ?? now),
          updatedAt: Value(updatedAt ?? now),
        ),
      );
      await (delete(records)..where((r) => r.groupExpenseId.equals(id))).go();
    });
  }

  Future<void> _syncMirror(GroupExpenseRow row, Map<String, int> shares,
      String? myMemberId, String? localCategoryId, String? appCurrencyCode) async {
    final existing = await (select(records)
          ..where((r) => r.groupExpenseId.equals(row.id))
          ..orderBy([(r) => OrderingTerm.asc(r.createdAt)]))
        .get();
    final group = await (select(groups)..where((g) => g.id.equals(row.groupId)))
        .getSingleOrNull();
    var me = myMemberId;
    me ??= group?.myMemberId;
    final sameCurrency = appCurrencyCode == null ||
        group == null ||
        group.currency == appCurrencyCode;
    final mine = (row.deletedAt == null && me != null && sameCurrency)
        ? (shares[me] ?? 0)
        : 0;
    if (mine <= 0) {
      if (existing.isNotEmpty) {
        await (delete(records)..where((r) => r.groupExpenseId.equals(row.id)))
            .go();
      }
      return;
    }
    final categoryId = localCategoryId ??
        (existing.isEmpty ? null : existing.first.categoryId) ??
        await _categoryIdByName(row.categoryName);
    if (existing.isEmpty) {
      await into(records).insert(RecordsCompanion.insert(
        amountMinor: mine,
        type: RecordType.expense,
        description: Value(row.description),
        occurredAt: row.occurredAt,
        categoryId: Value(categoryId),
        groupExpenseId: Value(row.id),
      ));
      return;
    }
    await (update(records)..where((r) => r.id.equals(existing.first.id))).write(
      RecordsCompanion(
        amountMinor: Value(mine),
        description: Value(row.description),
        occurredAt: Value(row.occurredAt),
        categoryId: Value(categoryId),
      ),
    );
    for (final extra in existing.skip(1)) {
      await (delete(records)..where((r) => r.id.equals(extra.id))).go();
    }
  }

  Future<String?> _categoryIdByName(String? name) async {
    final n = name?.trim().toLowerCase();
    if (n == null || n.isEmpty) return null;
    final rows = await (select(categories)
          ..where((c) => c.name.lower().equals(n))
          ..orderBy([(c) => OrderingTerm.asc(c.createdAt)])
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first.id;
  }

  // ── Applying server rows (sync) ──

  Future<void> upsertGroupFromServer(GroupsCompanion g) =>
      into(groups).insertOnConflictUpdate(g); // myMemberId left absent

  Future<void> upsertMemberFromServer(GroupMembersCompanion m) =>
      into(groupMembers).insertOnConflictUpdate(m);

  Future<void> upsertSettlementFromServer(SettlementsCompanion s) =>
      into(settlements).insertOnConflictUpdate(s);

  Future<void> setMyMemberId(String groupId, String? memberId) =>
      (update(groups)..where((g) => g.id.equals(groupId)))
          .write(GroupsCompanion(myMemberId: Value(memberId)));

  Future<GroupExpenseRow?> groupExpenseById(String id) =>
      (select(groupExpenses)..where((e) => e.id.equals(id))).getSingleOrNull();

  Future<List<ExpenseShareRow>> sharesForExpense(String expenseId) =>
      (select(expenseShares)..where((s) => s.expenseId.equals(expenseId)))
          .get();

  Future<List<GroupRow>> allGroups() =>
      (select(groups)..where((g) => g.deletedAt.isNull())).get();

  Future<GroupRow?> groupById(String id) =>
      (select(groups)..where((g) => g.id.equals(id))).getSingleOrNull();

  Future<DateTime?> lastPulledAt(String groupId) async {
    final r = await (select(syncState)..where((s) => s.groupId.equals(groupId)))
        .getSingleOrNull();
    return r?.lastPulledAt;
  }

  Future<void> setLastPulledAt(String groupId, DateTime at) =>
      into(syncState).insertOnConflictUpdate(
          SyncStateCompanion.insert(groupId: groupId, lastPulledAt: Value(at)));

  // ── Projects ────────────────────────────────────────────────────────────────

  Stream<List<ProjectRow>> watchProjects() =>
      (select(projects)
            ..orderBy([(p) => OrderingTerm.desc(p.createdAt)]))
          .watch();

  /// A single project as a live stream — lets the detail page stay in sync with
  /// edits and completion changes instead of holding a stale row snapshot.
  Stream<ProjectRow?> watchProject(String id) =>
      (select(projects)..where((p) => p.id.equals(id))).watchSingleOrNull();

  Future<void> upsertProject(ProjectsCompanion data) =>
      into(projects).insertOnConflictUpdate(data);

  /// Explicitly mark a project complete (or re-open it). Payments are left
  /// completely alone — completion is a workflow flag, not a money operation.
  Future<void> setProjectCompleted(String id, {required bool completed}) =>
      (update(projects)..where((p) => p.id.equals(id))).write(
        ProjectsCompanion(
          completedAt: Value(completed ? DateTime.now() : null),
        ),
      );

  /// Undo for a delivered / re-opened toggle: puts back the original
  /// [completedAt] (null = ongoing) instead of stamping now.
  Future<void> restoreProjectCompletedAt(String id, DateTime? completedAt) =>
      (update(projects)..where((p) => p.id.equals(id))).write(
        ProjectsCompanion(completedAt: Value(completedAt)),
      );

  /// Deletes a project with its payments and their income records, and bins
  /// all three sides as one entry. Returns the bin id.
  Future<String?> deleteProject(String id, {bool bin = true}) {
    return transaction(() async {
      final project = await (select(projects)..where((p) => p.id.equals(id)))
          .getSingleOrNull();
      final pays = await (select(projectPayments)
            ..where((p) => p.projectId.equals(id)))
          .get();
      final paymentIds = [for (final p in pays) p.id];
      final incomes = paymentIds.isEmpty
          ? const <RecordRow>[]
          : await (select(records)
                ..where((r) => r.projectPaymentId.isIn(paymentIds)))
              .get();
      if (paymentIds.isNotEmpty) {
        await (delete(records)
              ..where((r) => r.projectPaymentId.isIn(paymentIds)))
            .go();
      }
      await (delete(projectPayments)..where((p) => p.projectId.equals(id)))
          .go();
      await (delete(projects)..where((p) => p.id.equals(id))).go();
      if (!bin || project == null) return null;
      return _toBin(
        kind: 'project',
        title: project.name,
        amountMinor: project.totalAmountMinor,
        payload: {
          'project': project.toJson(),
          'payments': [for (final p in pays) p.toJson()],
          'incomes': [for (final r in incomes) r.toJson()],
        },
      );
    });
  }

  // ── Project Payments ─────────────────────────────────────────────────────────

  Stream<List<ProjectPaymentRow>> watchProjectPayments(String projectId) =>
      (select(projectPayments)
            ..where((p) => p.projectId.equals(projectId))
            ..orderBy([(p) => OrderingTerm.asc(p.paidAt)]))
          .watch();

  /// Sum of payments received per project (projectId → total minor units).
  /// Powers the Projects summary board without opening one stream per card.
  Stream<Map<String, int>> watchReceivedByProject() {
    final sum = projectPayments.amountMinor.sum();
    final query = selectOnly(projectPayments)
      ..addColumns([projectPayments.projectId, sum])
      ..groupBy([projectPayments.projectId]);
    return query.watch().map((rows) {
      final map = <String, int>{};
      for (final r in rows) {
        final id = r.read(projectPayments.projectId);
        if (id != null) map[id] = r.read(sum) ?? 0;
      }
      return map;
    });
  }

  /// Records a project payment AND its matching income record (the money the
  /// project earned), atomically. The income record flows into the balance,
  /// charts, totals and recent activity automatically.
  Future<void> addProjectPayment({
    required String projectId,
    required String projectName,
    String? projectCategoryId,
    required int amountMinor,
    String? note,
    required DateTime paidAt,
  }) async {
    final paymentId = _uuid.v4();
    await transaction(() async {
      await into(projectPayments).insert(
        ProjectPaymentsCompanion.insert(
          id: Value(paymentId),
          projectId: projectId,
          amountMinor: amountMinor,
          note: Value(note),
          paidAt: paidAt,
        ),
      );
      await into(records).insert(
        _projectIncomeCompanion(
          projectName: projectName,
          projectCategoryId: projectCategoryId,
          amountMinor: amountMinor,
          note: note,
          paidAt: paidAt,
          paymentId: paymentId,
        ),
      );
    });
  }

  /// Deletes a payment and its income mirror, returning both rows so
  /// [restoreProjectPayment] can put them back exactly. Null when already gone.
  Future<({ProjectPaymentRow payment, RecordRow? income})?>
  deleteProjectPaymentForUndo(String id) => transaction(() async {
    final payment = await (select(
      projectPayments,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (payment == null) return null;
    final income = await (select(
      records,
    )..where((r) => r.projectPaymentId.equals(id))).getSingleOrNull();
    await deleteProjectPayment(id, bin: false);
    return (payment: payment, income: income);
  });

  /// Undo for [deleteProjectPaymentForUndo]: re-inserts the payment and its
  /// income record with their original ids, so edits made to the income
  /// (category, description) survive. If the project was deleted in the
  /// meantime nothing comes back: deleting a project removes its payments and
  /// their income, and an undo must not resurrect income for it.
  Future<void> restoreProjectPayment(
    ({ProjectPaymentRow payment, RecordRow? income}) d,
  ) => transaction(() async {
    final project = await (select(
      projects,
    )..where((p) => p.id.equals(d.payment.projectId))).getSingleOrNull();
    if (project == null) return;
    await into(projectPayments).insertOnConflictUpdate(d.payment);
    final income = d.income;
    if (income != null) {
      await into(records).insertOnConflictUpdate(income);
    } else {
      await into(records).insert(
        _projectIncomeCompanion(
          projectName: project.name,
          projectCategoryId: project.categoryId,
          amountMinor: d.payment.amountMinor,
          note: d.payment.note,
          paidAt: d.payment.paidAt,
          paymentId: d.payment.id,
        ),
      );
    }
  });

  /// Deletes a payment and its income mirror. Binned unless [bin] is false
  /// (undoing a fresh add). Returns the bin id.
  Future<String?> deleteProjectPayment(String id, {bool bin = true}) {
    return transaction(() async {
      final pay = await (select(projectPayments)
            ..where((p) => p.id.equals(id)))
          .getSingleOrNull();
      final income = await (select(records)
            ..where((r) => r.projectPaymentId.equals(id)))
          .getSingleOrNull();
      final project = pay == null
          ? null
          : await (select(projects)..where((p) => p.id.equals(pay.projectId)))
              .getSingleOrNull();
      await (delete(records)..where((r) => r.projectPaymentId.equals(id))).go();
      await (delete(projectPayments)..where((p) => p.id.equals(id))).go();
      if (!bin || pay == null) return null;
      return _toBin(
        kind: 'projectPayment',
        title: project == null ? 'Payment' : 'Payment · ${project.name}',
        amountMinor: pay.amountMinor,
        payload: {
          'payment': pay.toJson(),
          if (income != null) 'income': income.toJson(),
        },
      );
    });
  }

  /// The income record that mirrors [pay] on [project] (bin restore fallback).
  static RecordsCompanion projectIncomeFor(
          ProjectRow project, ProjectPaymentRow pay) =>
      _projectIncomeCompanion(
        projectName: project.name,
        projectCategoryId: project.categoryId,
        amountMinor: pay.amountMinor,
        note: pay.note,
        paidAt: pay.paidAt,
        paymentId: pay.id,
      );

  /// Builds the income [RecordsCompanion] that mirrors a project payment.
  static RecordsCompanion _projectIncomeCompanion({
    required String projectName,
    required String? projectCategoryId,
    required int amountMinor,
    required String? note,
    required DateTime paidAt,
    required String paymentId,
  }) {
    final trimmedNote = note?.trim();
    final desc = (trimmedNote != null && trimmedNote.isNotEmpty)
        ? 'Project: $projectName — $trimmedNote'
        : 'Project: $projectName';
    return RecordsCompanion.insert(
      amountMinor: amountMinor,
      type: RecordType.income,
      description: Value(desc),
      occurredAt: paidAt,
      categoryId: Value(projectCategoryId),
      projectPaymentId: Value(paymentId),
    );
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'xpense.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
