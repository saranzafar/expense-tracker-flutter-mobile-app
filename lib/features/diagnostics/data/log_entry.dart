/// One captured error or warning, as stored in the local JSONL file and sent
/// as one `app_logs` row. [id] only identifies it on this phone.
class LogEntry {
  const LogEntry({
    required this.id,
    required this.occurredAt,
    required this.level,
    required this.source,
    required this.message,
    this.stack,
    this.count = 1,
  });

  final String id;
  final DateTime occurredAt;
  final String level; // 'error' | 'warning'
  final String source;
  final String message;
  final String? stack;
  final int count;

  LogEntry withCount(int c) => LogEntry(
    id: id,
    occurredAt: occurredAt,
    level: level,
    source: source,
    message: message,
    stack: stack,
    count: c,
  );

  bool sameAs(String lvl, String src, String msg) =>
      level == lvl && source == src && message == msg;

  Map<String, Object?> toJson() => {
    'id': id,
    'at': occurredAt.toUtc().toIso8601String(),
    'level': level,
    'source': source,
    'message': message,
    'stack': stack,
    'count': count,
  };

  static LogEntry? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return LogEntry(
        id: j['id'] as String,
        occurredAt: DateTime.parse(j['at'] as String),
        level: j['level'] as String,
        source: j['source'] as String,
        message: j['message'] as String,
        stack: j['stack'] as String?,
        count: (j['count'] as num?)?.toInt() ?? 1,
      );
    } catch (_) {
      return null;
    }
  }
}
