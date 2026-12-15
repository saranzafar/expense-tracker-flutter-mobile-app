import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'log_entry.dart';

/// How long an entry may stay on the phone, sent or not.
const kLogRetention = Duration(days: 7);

/// Most entries kept; the oldest go first.
const kLogMaxEntries = 300;

/// A JSONL file of entries not yet uploaded. Every operation is serialised on
/// one future chain and none of them throws: a logger that can crash the app
/// is worse than no logger.
class LogStore {
  LogStore({
    required Future<File> Function() file,
    required DateTime Function() now,
  }) : _file = file,
       _now = now;

  /// `<app support>/logs/app-log.jsonl`.
  factory LogStore.standard({DateTime Function()? now}) => LogStore(
    now: now ?? DateTime.now,
    file: () async {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}/logs/app-log.jsonl');
    },
  );

  final Future<File> Function() _file;
  final DateTime Function() _now;
  Future<void> _chain = Future<void>.value();
  int _seq = 0;

  Future<T> _run<T>(Future<T> Function() op, T fallback) {
    final done = _chain.then((_) async {
      try {
        return await op();
      } catch (_) {
        return fallback;
      }
    });
    _chain = done.then<void>((_) {});
    return done;
  }

  Future<List<LogEntry>> _read(File f) async {
    if (!await f.exists()) return [];
    final out = <LogEntry>[];
    for (final line in await f.readAsLines()) {
      if (line.trim().isEmpty) continue;
      try {
        final e = LogEntry.fromJson(jsonDecode(line));
        if (e != null) out.add(e);
      } catch (_) {}
    }
    return out;
  }

  List<LogEntry> _fresh(List<LogEntry> all) {
    final cutoff = _now().subtract(kLogRetention);
    return all.where((e) => !e.occurredAt.isBefore(cutoff)).toList();
  }

  Future<void> _write(File f, List<LogEntry> all) async {
    if (all.isEmpty) {
      if (await f.exists()) await f.delete();
      return;
    }
    await f.parent.create(recursive: true);
    await f.writeAsString(
      '${all.map((e) => jsonEncode(e.toJson())).join('\n')}\n',
      flush: true,
    );
  }

  /// Adds an entry, or bumps the count of an identical one (same level,
  /// source and message), which keeps its first time.
  Future<void> append(
    String level,
    String source,
    String message,
    String? stack,
  ) => _run(() async {
    final f = await _file();
    final all = _fresh(await _read(f));
    final i = all.indexWhere((e) => e.sameAs(level, source, message));
    if (i >= 0) {
      final c = all[i].count;
      if (c < 10000) all[i] = all[i].withCount(c + 1);
    } else {
      final now = _now();
      all.add(
        LogEntry(
          id: '${now.microsecondsSinceEpoch}-${_seq++}',
          occurredAt: now,
          level: level,
          source: source,
          message: message,
          stack: stack,
        ),
      );
    }
    while (all.length > kLogMaxEntries) {
      all.removeAt(0);
    }
    await _write(f, all);
  }, null);

  /// Drops expired entries and returns up to [limit] of the rest, oldest first.
  Future<List<LogEntry>> take(int limit) => _run(() async {
    final f = await _file();
    final all = await _read(f);
    final fresh = _fresh(all);
    if (fresh.length != all.length) await _write(f, fresh);
    return fresh.take(limit).toList();
  }, <LogEntry>[]);

  /// Drops expired entries (app start).
  Future<void> purgeExpired() => take(0);

  Future<List<LogEntry>> all() =>
      _run(() async => _fresh(await _read(await _file())), <LogEntry>[]);

  /// Deletes what was uploaded. An entry that was bumped while the upload was
  /// in flight keeps only the extra occurrences.
  Future<void> removeSent(List<LogEntry> sent) => _run(() async {
    final f = await _file();
    final counts = {for (final e in sent) e.id: e.count};
    final left = <LogEntry>[];
    for (final e in await _read(f)) {
      final c = counts[e.id];
      if (c == null) {
        left.add(e);
      } else if (e.count > c) {
        left.add(e.withCount(e.count - c));
      }
    }
    await _write(f, _fresh(left));
  }, null);

  /// Deletes the file (the switch was turned off).
  Future<void> clear() => _run(() async {
    final f = await _file();
    if (await f.exists()) await f.delete();
  }, null);
}
