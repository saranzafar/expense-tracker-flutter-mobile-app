import 'dart:async';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'log_entry.dart';
import 'log_store.dart';

/// Rows per insert.
const kLogBatch = 50;

/// The seam to the server. Throws on any failure.
abstract class DiagnosticsUploader {
  Future<void> insert(List<Map<String, Object?>> rows);
}

/// Insert-only: the table has no select policy, so nothing is read back.
class SupabaseDiagnosticsUploader implements DiagnosticsUploader {
  @override
  Future<void> insert(List<Map<String, Object?>> rows) async {
    await Supabase.instance.client.from('app_logs').insert(rows);
  }
}

/// App and phone facts stamped on every row.
class DiagnosticsContext {
  const DiagnosticsContext({
    required this.installId,
    required this.appVersion,
    required this.buildNumber,
    required this.os,
    required this.device,
  });
  final String installId;
  final String appVersion;
  final int buildNumber;
  final String os;
  final String device;

  static Future<DiagnosticsContext> load(String installId) async {
    final info = await PackageInfo.fromPlatform();
    var os = Platform.operatingSystem;
    var device = 'unknown';
    if (Platform.isAndroid) {
      final a = await DeviceInfoPlugin().androidInfo;
      os = 'android ${a.version.release}';
      device = '${a.manufacturer} ${a.model}';
    }
    String cut(String s, int n) => s.length <= n ? s : s.substring(0, n);
    return DiagnosticsContext(
      installId: installId,
      appVersion: cut(info.version, 32),
      buildNumber: int.tryParse(info.buildNumber) ?? 0,
      os: cut(os, 64),
      device: cut(device, 128),
    );
  }
}

/// Uploads the local log when there is a reason to. Never throws, never logs
/// its own failures, and backs off (30 s doubling, at most 1 h) after one.
class DiagnosticsService {
  DiagnosticsService({
    required this.store,
    required this.uploader,
    required this.context,
    required this.enabled,
    required this.available,
    required this.isOnline,
    required this.now,
    this.debounce = const Duration(seconds: 10),
  });

  final LogStore store;
  final DiagnosticsUploader uploader;
  final Future<DiagnosticsContext> Function() context;
  final bool Function() enabled;

  /// Supabase is configured and initialised.
  final bool Function() available;
  final bool Function() isOnline;
  final DateTime Function() now;
  final Duration debounce;

  Timer? _timer;
  bool _running = false;
  int _failures = 0;
  DateTime? _retryAt;
  DiagnosticsContext? _ctx;

  /// Launch, resume, back online. Ignores the backoff.
  Future<void> flush({bool force = true}) async {
    if (_running || !enabled() || !available()) return;
    if (!force && _retryAt != null && now().isBefore(_retryAt!)) return;
    _running = true;
    try {
      while (true) {
        final batch = await store.take(kLogBatch);
        if (batch.isEmpty) break;
        final ctx = _ctx ??= await context();
        await uploader.insert([for (final e in batch) _row(ctx, e)]);
        await store.removeSent(batch);
        _failures = 0;
        _retryAt = null;
      }
    } catch (_) {
      _failures++;
      final secs = 30 * (1 << (_failures - 1).clamp(0, 7));
      final wait = Duration(seconds: secs.clamp(30, 3600));
      _retryAt = now().add(wait);
    } finally {
      _running = false;
    }
  }

  /// Launch and resume: drop expired entries even when nothing can be sent,
  /// then upload what is left.
  Future<void> sync() async {
    await store.purgeExpired();
    await flush();
  }

  /// An entry was just logged: upload in a few seconds if online.
  void noteLogged() {
    if (!enabled() || !available()) return;
    _timer?.cancel();
    _timer = Timer(debounce, () {
      if (isOnline()) flush(force: false);
    });
  }

  void dispose() => _timer?.cancel();

  static Map<String, Object?> _row(DiagnosticsContext c, LogEntry e) => {
    'occurred_at': e.occurredAt.toUtc().toIso8601String(),
    'install_id': c.installId,
    'app_version': c.appVersion,
    'build_number': c.buildNumber,
    'os': c.os,
    'device': c.device,
    'level': e.level,
    'source': e.source,
    'message': e.message,
    'stack': e.stack,
    'count': e.count,
  };
}
