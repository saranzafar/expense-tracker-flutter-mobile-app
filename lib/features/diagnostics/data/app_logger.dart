import 'package:flutter/foundation.dart';

import 'log_scrubber.dart';
import 'log_store.dart';

final _tagged = RegExp(r'^\[([^\]\n]{1,40})\]\s*([\s\S]*)$');
final _failureWords = RegExp(
  r'failed|error|exception|unexpected|could not|refused|rejected',
  caseSensitive: false,
);

/// Captures errors and warnings into a [LogStore]. [record] never throws and
/// ignores anything raised while it is already running, so it cannot recurse.
class AppLogger {
  AppLogger({required LogStore? store, this.enabled = true}) : _store = store;

  /// Records nothing. The default in tests and before main() installs the real one.
  AppLogger.disabled() : _store = null, enabled = false;

  final LogStore? _store;
  bool enabled;
  bool _inside = false;

  /// Called after an entry was queued (the uploader's debounce).
  VoidCallback? onLogged;

  LogStore? get store => _store;

  void record(
    String level,
    String source,
    String message, [
    StackTrace? stack,
  ]) {
    final store = _store;
    if (!enabled || store == null || _inside) return;
    _inside = true;
    try {
      final src = _cut(source, 64);
      final msg = _cut(scrubMessage(message), 2000);
      final st = stack == null
          ? null
          : _cut(scrubStack(stack.toString()), 8000);
      store.append(level, src, msg, st).then((_) {
        // Anything the callback logs is ignored, not queued again.
        _inside = true;
        try {
          onLogged?.call();
        } catch (_) {
        } finally {
          _inside = false;
        }
      }, onError: (_) {});
    } catch (_) {
      // A broken logger stays silent.
    } finally {
      _inside = false;
    }
  }

  /// A debugPrint line. Only `[tag] ...` lines that read like a failure count.
  void recordPrint(String? line) {
    if (line == null || !enabled || _inside) return;
    try {
      final m = _tagged.firstMatch(line);
      if (m == null || !_failureWords.hasMatch(m.group(2)!)) return;
      record('warning', m.group(1)!.trim(), m.group(2)!.trim());
    } catch (_) {}
  }

  static String _cut(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);
}

/// Wires [logger] into Flutter's error hooks and debugPrint. Call it before
/// anything else in main(), so a failure while the database opens is captured.
void installDiagnosticsHooks(AppLogger logger) {
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    logger.record(
      'error',
      'flutter',
      details.exceptionAsString(),
      details.stack,
    );
    if (previous != null) {
      previous(details);
    } else {
      FlutterError.presentError(details);
    }
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    logger.record('error', 'platform', error.toString(), stack);
    return true;
  };
  final original = debugPrint;
  debugPrint = (String? message, {int? wrapWidth}) {
    original(message, wrapWidth: wrapWidth);
    logger.recordPrint(message);
  };
}
