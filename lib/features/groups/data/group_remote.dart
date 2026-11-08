import 'package:supabase_flutter/supabase_flutter.dart';

/// Everything a pull returns for one group. Raw server JSON (snake_case): the
/// sync service owns the mapping into drift, so a fake only has to speak the
/// server's own shapes.
class GroupPull {
  const GroupPull({
    this.group,
    this.members = const [],
    this.expenses = const [],
    this.shares = const [],
    this.settlements = const [],
  });

  final Map<String, dynamic>? group;
  final List<Map<String, dynamic>> members;
  final List<Map<String, dynamic>> expenses;

  /// Shares of every expense in [expenses] (complete sets, not deltas).
  final List<Map<String, dynamic>> shares;
  final List<Map<String, dynamic>> settlements;
}

/// The network edge of group sync. Narrow on purpose so tests can fake it.
abstract class GroupRemote {
  /// Calls a public RPC with PostgREST named params. Throws on any failure;
  /// [PostgrestException] carries the SQLSTATE in `code`.
  Future<dynamic> rpc(String fn, Map<String, dynamic> params);

  /// Ids of the groups the signed-in user can read (RLS-filtered).
  Future<List<String>> listGroupIds();

  /// Rows with `updated_at > since` (all rows when [since] is null), plus the
  /// complete share sets for the expenses returned.
  Future<GroupPull> pull(String groupId, DateTime? since);

  /// Calls [onChange] on any change in the group. Returns a cancel function.
  /// The payload is deliberately not exposed: callers re-pull, which is
  /// idempotent and cannot be fooled by an out-of-order event.
  void Function() subscribe(String groupId, void Function() onChange);
}

class SupabaseGroupRemote implements GroupRemote {
  SupabaseGroupRemote(this._client);
  final SupabaseClient _client;

  static const _pageSize = 1000;

  @override
  Future<dynamic> rpc(String fn, Map<String, dynamic> params) =>
      _client.rpc(fn, params: params);

  @override
  Future<List<String>> listGroupIds() async {
    final rows = await _client.from('groups').select('id');
    return [for (final r in rows) r['id'] as String];
  }

  /// PostgREST caps a response (1000 rows by default), so a first full pull of
  /// a big group has to page. Ordered by (updated_at, id) so pages are stable.
  Future<List<Map<String, dynamic>>> _all(
    PostgrestTransformBuilder<PostgrestList> Function(int from, int to) page,
  ) async {
    final out = <Map<String, dynamic>>[];
    for (var from = 0; ; from += _pageSize) {
      final rows = await page(from, from + _pageSize - 1);
      out.addAll(rows);
      if (rows.length < _pageSize) return out;
    }
  }

  @override
  Future<GroupPull> pull(String groupId, DateTime? since) async {
    final s = since?.toUtc().toIso8601String();

    Future<List<Map<String, dynamic>>> delta(String table) => _all((a, b) {
      var q = _client.from(table).select().eq('group_id', groupId);
      if (s != null) q = q.gt('updated_at', s);
      return q.order('updated_at').order('id').range(a, b);
    });

    final group = await _client
        .from('groups')
        .select()
        .eq('id', groupId)
        .maybeSingle();
    final members = await delta('group_members');
    final expenses = await delta('group_expenses');
    final settlements = await delta('settlements');

    final shares = <Map<String, dynamic>>[];
    final ids = [for (final e in expenses) e['id'] as String];
    for (var i = 0; i < ids.length; i += 100) {
      final chunk = ids.sublist(i, i + 100 > ids.length ? ids.length : i + 100);
      shares.addAll(
        await _all(
          (a, b) => _client
              .from('expense_shares')
              .select()
              .inFilter('expense_id', chunk)
              .order('expense_id')
              .order('member_id')
              .range(a, b),
        ),
      );
    }
    return GroupPull(
      group: group,
      members: members,
      expenses: expenses,
      shares: shares,
      settlements: settlements,
    );
  }

  @override
  void Function() subscribe(String groupId, void Function() onChange) {
    final channel = _client.channel('group-$groupId');
    void watch(String table, String column) {
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: table,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: column,
          value: groupId,
        ),
        callback: (_) => onChange(),
      );
    }

    watch('groups', 'id');
    watch('group_members', 'group_id');
    watch('group_expenses', 'group_id');
    watch('expense_shares', 'group_id');
    watch('settlements', 'group_id');
    channel.subscribe();
    return () => _client.removeChannel(channel);
  }
}
