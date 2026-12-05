import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';

import '../../../core/debounce.dart';
import '../../../data/database.dart';
import 'group_remote.dart';

class _OpenChannel {
  _OpenChannel(this.debounce, this._cancel);
  final Debouncer debounce;
  final void Function() _cancel;
  int refs = 0;

  void close() {
    debounce.cancel();
    _cancel();
  }
}

enum SyncFailure { permanent, transient }

/// SQLSTATEs that mean "the server understood and said no": retrying the same
/// payload can never succeed. 22023 validation, 42501 not a member / owner,
/// 23505 conflict / already claimed, PT409 balance not settled, plus FK / bad
/// input classes a malformed payload would raise.
const _permanentCodes = {
  '22023',
  '42501',
  '23505',
  '23503',
  '23514',
  '22P02',
  'PT409',
};

/// Network errors, 5xx, rate limiting (PT429), auth blips (28000, expired JWT)
/// and anything unrecognised are transient: keep the op, back off, retry.
SyncFailure classifySyncError(Object e) {
  if (e is PostgrestException) {
    final c = e.code;
    if (c != null && _permanentCodes.contains(c)) return SyncFailure.permanent;
    // Bare HTTP status (non-JSON error body): 4xx except auth/timeout/rate
    // limit is a rejection of this payload.
    final status = int.tryParse(c ?? '');
    if (status != null &&
        status >= 400 &&
        status < 500 &&
        !{401, 408, 429}.contains(status)) {
      return SyncFailure.permanent;
    }
  }
  return SyncFailure.transient;
}

String _describe(Object e) {
  if (e is PostgrestException) return '${e.code ?? '?'}: ${e.message}';
  return e.toString();
}

const _rpcFor = {
  'createGroup': 'create_group',
  'addPlaceholder': 'add_placeholder',
  'claimPlaceholder': 'claim_placeholder',
  'leaveGroup': 'leave_group',
  'upsertExpense': 'upsert_expense',
  'deleteExpense': 'delete_expense',
  'upsertSettlement': 'record_settlement',
  'deleteSettlement': 'delete_settlement',
  'setSimplify': 'set_simplify_debts',
};

/// Moves group data between the local drift cache and the server.
///
/// * [drain] sends the outbox in order. Every RPC is idempotent by client id, so
///   a replay (including one from a restored backup) is safe.
/// * [pull] fetches rows changed since a per-group cursor and applies them
///   (server wins), skipping any row with a local edit still queued.
/// * Does nothing when [remote] is null (Supabase not configured) or nobody is
///   signed in. Cached groups stay readable.
class GroupSyncService {
  GroupSyncService({
    required AppDatabase db,
    required GroupRemote? remote,
    required String? Function() currentUserId,
    String? Function()? appCurrency,
    DateTime Function()? now,
  }) : _db = db,
       _remote = remote,
       _userId = currentUserId,
       _appCurrency = appCurrency,
       _now = now ?? DateTime.now {
    // Every op queued from here on is stamped with the signed-in user.
    db.opUserId = currentUserId;
  }

  /// The app's display currency code, or null to skip the mirror currency
  /// check. A pulled expense in a different currency gets no mirror.
  final String? Function()? _appCurrency;

  final AppDatabase _db;
  final GroupRemote? _remote;
  final String? Function() _userId;
  final DateTime Function() _now;

  /// Pull from `cursor - overlap`: `updated_at` is `clock_timestamp()`, so a
  /// transaction that commits late can land behind a cursor already advanced.
  static const pullOverlap = Duration(seconds: 5);

  bool get enabled => _remote != null && _userId() != null;

  DateTime? _blockedUntil;
  Future<void> _tail = Future.value();

  /// Resolves once every job queued so far (drains, pulls) has finished.
  /// Awaited before the signed-in account changes, so no op of the outgoing
  /// account is in flight when the client's session is swapped.
  Future<void> quiesce() => _serial(() async {});

  Future<T> _serial<T>(Future<T> Function() job) {
    final done = _tail.then((_) => job());
    _tail = done.then<void>((_) {}, onError: (_) {});
    return done;
  }

  // ── Orchestration ──

  /// Drain, then pull every group. Safe to call from any trigger, any number of
  /// times. [force] ignores the retry backoff (use on reconnect / resume).
  Future<void> syncAll({bool force = false}) async {
    if (!enabled) return;
    await drain(force: force);
    try {
      await pullAll();
    } catch (_) {
      // Offline or server hiccup: the cache is still good, try next trigger.
    }
  }

  // ── Outbox ──

  /// Sends queued ops oldest first. Returns how many were accepted.
  ///
  /// Permanent rejection: park the op with `lastError`, keep the local row,
  /// carry on with the next op. Transient failure: stop, keep everything, back
  /// off. Order matters (an expense needs its group), hence stop-on-transient.
  Future<int> drain({bool force = false}) =>
      _serial(() => _drain(force: force));

  Future<int> _drain({required bool force}) async {
    final remote = _remote;
    if (remote == null || !enabled) return 0;
    final blocked = _blockedUntil;
    if (!force && blocked != null && _now().isBefore(blocked)) return 0;

    var sent = 0;
    final user = _userId();
    if (user == null) return 0;
    for (final op in await _db.sendableOpsFor(user)) {
      // The RPC goes out under whatever session the shared client holds now.
      // If the account changed (switch, sign-out) since this drain started,
      // stop: the op stays queued, untouched, for its own account.
      if (_userId() != op.userId) return sent;
      final fn = _rpcFor[op.kind];
      if (fn == null) {
        await _db.markOpFailed(op.id, 'unknown op kind ${op.kind}');
        continue;
      }
      try {
        final res = await remote.rpc(
          fn,
          Map<String, dynamic>.from(jsonDecode(op.payloadJson) as Map),
        );
        await _db.transaction(() async {
          await _afterSuccess(op, res);
          await _db.deleteOp(op.id);
        });
        sent++;
      } catch (e) {
        // A rejection that arrived after the account changed (e.g. 42501 for
        // a sign-out mid-call) says nothing about the op: leave it queued.
        if (_userId() != op.userId) return sent;
        if (classifySyncError(e) == SyncFailure.permanent) {
          await _db.markOpFailed(op.id, _describe(e));
          await _reconcile(op);
          continue;
        }
        await _db.bumpOpAttempts(op.id);
        final attempts = op.attempts + 1;
        final secs = (2 << (attempts > 8 ? 8 : attempts)).clamp(2, 300);
        _blockedUntil = _now().add(Duration(seconds: secs));
        return sent;
      }
    }
    _blockedUntil = null;
    return sent;
  }

  Future<void> _afterSuccess(PendingOpRow op, dynamic res) async {
    switch (op.kind) {
      case 'createGroup':
        if (res is Map) {
          await _applyGroupPayload(Map<String, dynamic>.from(res));
        }
      case 'addPlaceholder':
      case 'claimPlaceholder':
        if (res is Map) {
          final m = Map<String, dynamic>.from(res);
          await _db.upsertMemberFromServer(_member(m));
          if (op.kind == 'claimPlaceholder') {
            await _db.setMyMemberId(m['group_id'] as String, m['id'] as String);
          }
        }
      case 'upsertExpense':
        if (res is Map) {
          // Adopt the server stamp so an overlap re-pull is a no-op.
          await (_db.update(
            _db.groupExpenses,
          )..where((e) => e.id.equals(res['id'] as String))).write(
            GroupExpensesCompanion(updatedAt: Value(_ts(res['updated_at']))),
          );
        }
      case 'upsertSettlement':
        if (res is Map) {
          await _db.upsertSettlementFromServer(
            _settlement(Map<String, dynamic>.from(res)),
          );
        }
      default:
        break;
    }
  }

  /// A rejected leave / claim leaves the cache claiming something false, so
  /// re-read the group from the server. Other rejections keep the local row.
  Future<void> _reconcile(PendingOpRow op) async {
    final gid = op.groupId;
    if (gid == null) return;
    if (op.kind != 'leaveGroup' &&
        op.kind != 'claimPlaceholder' &&
        op.kind != 'setSimplify') {
      return;
    }
    try {
      // Already inside the serial queue (called from drain): no _serial here.
      await _pull(gid, full: true);
    } catch (_) {}
  }

  // ── Online-only ──

  /// Joins by code. Returns the group id, or null for an unknown code. Throws
  /// on network / rate-limit errors (PT429) so the UI can say so.
  Future<String?> joinGroup(String code) async {
    final remote = _remote;
    if (remote == null || !enabled) {
      throw StateError('Sign in to join a group');
    }
    final res = await remote.rpc('join_group', {
      'p_code': code,
      'p_member_id': const Uuid().v4(),
    });
    if (res == null) return null;
    return _serial(() async {
      final gid = await _applyGroupPayload(
        Map<String, dynamic>.from(res as Map),
      );
      try {
        await _pull(gid);
      } catch (_) {}
      return gid;
    });
  }

  /// Online-only: rotates the join code and stores the new one.
  Future<String> regenerateJoinCode(String groupId) async {
    final remote = _remote;
    if (remote == null || !enabled) {
      throw StateError('Sign in to change the join code');
    }
    final code =
        await remote.rpc('regenerate_join_code', {'p_group_id': groupId})
            as String;
    await (_db.update(_db.groups)..where((g) => g.id.equals(groupId))).write(
      GroupsCompanion(joinCode: Value(code)),
    );
    return code;
  }

  // ── Pull ──

  /// Pulls every group the server lists for this user.
  Future<void> pullAll() async {
    final remote = _remote;
    if (remote == null || !enabled) return;
    for (final id in await remote.listGroupIds()) {
      try {
        await pull(id);
      } catch (_) {
        // One bad group must not starve the rest.
      }
    }
  }

  Future<void> pull(String groupId, {bool full = false}) =>
      _serial(() => _pull(groupId, full: full));

  Future<void> _pull(String groupId, {bool full = false}) async {
    final remote = _remote;
    if (remote == null || !enabled) return;
    final last = full ? null : await _db.lastPulledAt(groupId);
    final data = await remote.pull(groupId, last?.subtract(pullOverlap));
    final pending = await _db.pendingEntityIds();
    final me = _userId();
    DateTime? newest = last;
    void seen(DateTime t) {
      if (newest == null || t.isAfter(newest!)) newest = t;
    }

    await _db.transaction(() async {
      final g = data.group;
      if (g != null && !pending.contains(groupId)) {
        seen(_ts(g['updated_at']));
        await _db.upsertGroupFromServer(_group(g));
      }
      for (final m in data.members) {
        seen(_ts(m['updated_at']));
        final id = m['id'] as String;
        if (pending.contains(id)) continue;
        await _db.upsertMemberFromServer(_member(m));
        if (me != null && m['user_id'] == me) {
          await _db.setMyMemberId(groupId, id);
        }
      }

      final sharesByExpense = <String, Map<String, int>>{};
      final weightsByExpense = <String, Map<String, double>>{};
      for (final s in data.shares) {
        final eid = s['expense_id'] as String;
        final mid = s['member_id'] as String;
        (sharesByExpense[eid] ??= {})[mid] = (s['owed_minor'] as num).toInt();
        final w = s['weight'];
        if (w != null) {
          (weightsByExpense[eid] ??= {})[mid] = (w as num).toDouble();
        }
      }
      for (final e in data.expenses) {
        seen(_ts(e['updated_at']));
        final id = e['id'] as String;
        if (pending.contains(id)) continue;
        final shares = sharesByExpense[id] ?? const <String, int>{};
        final deleted = e['deleted_at'] != null;
        if (!deleted && shares.isEmpty) continue; // server never allows this
        await _db.applyGroupExpense(
          _expense(e),
          shares,
          weights: weightsByExpense[id],
          appCurrencyCode: _appCurrency?.call(),
        );
      }
      for (final s in data.settlements) {
        seen(_ts(s['updated_at']));
        if (pending.contains(s['id'] as String)) continue;
        await _db.upsertSettlementFromServer(_settlement(s));
      }
      final n = newest;
      if (n != null) await _db.setLastPulledAt(groupId, n);
    });
  }

  // ── Realtime ──

  final _open = <String, _OpenChannel>{};

  /// Subscribes to a group while it is on screen. Returns the unsubscribe
  /// function; subscriptions are ref-counted. A change triggers a debounced
  /// [pull] (the payload is ignored on purpose).
  void Function() openGroup(String groupId) {
    final remote = _remote;
    if (remote == null || !enabled) return () {};
    var ch = _open[groupId];
    if (ch == null) {
      final debounce = Debouncer();
      ch = _OpenChannel(
        debounce,
        remote.subscribe(groupId, () {
          debounce(() => pull(groupId).catchError((_) {}));
        }),
      );
      _open[groupId] = ch;
    }
    ch.refs++;
    final mine = ch;
    var closed = false;
    return () {
      if (closed) return;
      closed = true;
      if (--mine.refs > 0) return;
      mine.close();
      if (identical(_open[groupId], mine)) _open.remove(groupId);
    };
  }

  void dispose() {
    for (final c in _open.values) {
      c.close();
    }
    _open.clear();
  }

  // ── Server JSON → drift ──

  Future<String> _applyGroupPayload(Map<String, dynamic> payload) async {
    final g = Map<String, dynamic>.from(payload['group'] as Map);
    final gid = g['id'] as String;
    final me = _userId();
    await _db.transaction(() async {
      await _db.upsertGroupFromServer(_group(g));
      for (final m in (payload['members'] as List? ?? const [])) {
        final row = Map<String, dynamic>.from(m as Map);
        await _db.upsertMemberFromServer(_member(row));
        if (me != null && row['user_id'] == me) {
          await _db.setMyMemberId(gid, row['id'] as String);
        }
      }
    });
    return gid;
  }
}

DateTime _ts(Object? v) => DateTime.parse(v as String);
DateTime? _tsOrNull(Object? v) =>
    v == null ? null : DateTime.parse(v as String);

GroupsCompanion _group(Map<String, dynamic> j) => GroupsCompanion(
  id: Value(j['id'] as String),
  name: Value(j['name'] as String),
  currency: Value(j['currency'] as String),
  joinCode: Value(j['join_code'] as String?),
  simplifyDebts: Value(j['simplify_debts'] as bool? ?? false),
  createdBy: Value(j['created_by'] as String?),
  updatedAt: Value(_ts(j['updated_at'])),
  deletedAt: Value(_tsOrNull(j['deleted_at'])),
);

GroupMembersCompanion _member(Map<String, dynamic> j) => GroupMembersCompanion(
  id: Value(j['id'] as String),
  groupId: Value(j['group_id'] as String),
  userId: Value(j['user_id'] as String?),
  displayName: Value(j['display_name'] as String),
  role: Value(j['role'] as String? ?? 'member'),
  updatedAt: Value(_ts(j['updated_at'])),
  leftAt: Value(_tsOrNull(j['left_at'])),
);

GroupExpensesCompanion _expense(Map<String, dynamic> j) =>
    GroupExpensesCompanion(
      id: Value(j['id'] as String),
      groupId: Value(j['group_id'] as String),
      paidByMemberId: Value(j['paid_by_member_id'] as String),
      amountMinor: Value((j['amount_minor'] as num).toInt()),
      description: Value(j['description'] as String?),
      categoryName: Value(j['category_name'] as String?),
      occurredAt: Value(_ts(j['occurred_at'])),
      splitMode: Value(j['split_mode'] as String),
      createdByMemberId: Value(j['created_by_member_id'] as String),
      updatedByMemberId: Value(j['updated_by_member_id'] as String),
      updatedAt: Value(_ts(j['updated_at'])),
      deletedAt: Value(_tsOrNull(j['deleted_at'])),
    );

SettlementsCompanion _settlement(Map<String, dynamic> j) =>
    SettlementsCompanion(
      id: Value(j['id'] as String),
      groupId: Value(j['group_id'] as String),
      fromMemberId: Value(j['from_member_id'] as String),
      toMemberId: Value(j['to_member_id'] as String),
      amountMinor: Value((j['amount_minor'] as num).toInt()),
      occurredAt: Value(_ts(j['occurred_at'])),
      updatedAt: Value(_ts(j['updated_at'])),
      deletedAt: Value(_tsOrNull(j['deleted_at'])),
    );
