import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_logger.dart';

const _kEnabled = 'diag_reports_enabled';
const _kInstallId = 'diag_install_id';

/// The "Send error reports" switch and the anonymous install id. Neither is in
/// the Drive backup: a restored phone is a new install.
class DiagnosticsPrefsRepo {
  Future<bool> readEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_kEnabled) ?? true;

  Future<void> writeEnabled(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_kEnabled, v);

  /// 16 random bytes as hex, created on first need. Not tied to any account.
  Future<String> installId() async {
    final p = await SharedPreferences.getInstance();
    final have = p.getString(_kInstallId);
    if (have != null && have.length >= 8) return have;
    final r = Random.secure();
    final id = List.generate(
      16,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await p.setString(_kInstallId, id);
    return id;
  }
}

final diagnosticsPrefsRepoProvider = Provider((_) => DiagnosticsPrefsRepo());

/// The logger main() installed. A disabled one in tests.
final appLoggerProvider = Provider<AppLogger>((_) => AppLogger.disabled());

class ErrorReportsNotifier extends Notifier<bool> {
  @override
  bool build() => false; // overridden in main()

  Future<void> set(bool on) async {
    state = on;
    final logger = ref.read(appLoggerProvider);
    logger.enabled = on;
    if (!on) await logger.store?.clear();
    await ref.read(diagnosticsPrefsRepoProvider).writeEnabled(on);
  }
}

final errorReportsProvider = NotifierProvider<ErrorReportsNotifier, bool>(
  ErrorReportsNotifier.new,
);
