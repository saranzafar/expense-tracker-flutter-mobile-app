import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../account/data/account_providers.dart';
import 'diagnostics_prefs.dart';
import 'diagnostics_service.dart';
import 'log_store.dart';

final diagnosticsUploaderProvider = Provider<DiagnosticsUploader>(
  (_) => SupabaseDiagnosticsUploader(),
);

/// Null in tests (a disabled logger has no store): the service then does nothing.
final diagnosticsServiceProvider = Provider<DiagnosticsService?>((ref) {
  final logger = ref.watch(appLoggerProvider);
  final LogStore? store = logger.store;
  if (store == null) return null;
  final repo = ref.read(diagnosticsPrefsRepoProvider);
  final service = DiagnosticsService(
    store: store,
    uploader: ref.read(diagnosticsUploaderProvider),
    context: () async => DiagnosticsContext.load(await repo.installId()),
    enabled: () => ref.read(errorReportsProvider),
    available: () => ref.read(supabaseEnabledProvider),
    // Unknown counts as online: a failed attempt only backs off.
    isOnline: () =>
        ref
            .read(connectivityProvider)
            .valueOrNull
            ?.any((r) => r != ConnectivityResult.none) ??
        true,
    now: ref.read(clockProvider),
  );
  logger.onLogged = service.noteLogged;
  ref.onDispose(() {
    logger.onLogged = null;
    service.dispose();
  });
  return service;
});
