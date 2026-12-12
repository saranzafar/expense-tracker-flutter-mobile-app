import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../../../data/providers.dart';
import '../../../data/features.dart';
import '../../../data/settings_repo.dart';
import '../../cat/data/cat_prefs.dart';
import '../../notifications/data/reminder_prefs.dart';
import 'backup_format.dart';
import 'backup_prefs.dart';
import 'backup_service.dart';
import 'drive_client.dart';
import 'google_auth.dart';

enum BackupOutcome { success, notSignedIn, networkError, alreadyRunning, quotaExceeded, remoteNewer, unknownError }

/// [readerTooOld]: the file asks for a newer backup format than this build
/// reads. [invalidFile]: not a backup, or damaged. Neither touched any data.
enum RestoreOutcome { success, notSignedIn, notFound, readerTooOld, invalidFile, networkError, unknownError }

class BackupResult {
  final BackupOutcome outcome;
  final String? message;
  const BackupResult(this.outcome, [this.message]);
}

class RestoreResult {
  final RestoreOutcome outcome;
  final String? message;
  final ImportReport? report;
  const RestoreResult(this.outcome, [this.message, this.report]);
}

class BackupRepo {
  BackupRepo(this._ref);
  final Ref _ref;
  Future<BackupResult>? _inFlight;

  DriveClient _client() =>
      DriveClient(_ref.read(googleAuthProvider.notifier).driveHeaders);

  BackupService get _service => BackupService(_ref.read(databaseProvider));

  Future<Directory> _docs() => getApplicationDocumentsDirectory();

  /// The best backup in Drive (JSON, else previous, else legacy SQLite).
  Future<RemoteBackupInfo?> findLatest() async => (await findAll())?.best;

  /// Every backup slot in Drive, or null when Drive is not connected or cannot
  /// be reached.
  Future<RemoteBackups?> findAll() async {
    if (_ref.read(googleAuthProvider) == null) return null;
    try {
      return await _client().listBackups();
    } catch (_) {
      return null;
    }
  }

  Future<BackupResult> backupNow() {
    return _inFlight ??= _doBackup().whenComplete(() => _inFlight = null);
  }

  Future<BackupResult> _doBackup() async {
    if (_ref.read(googleAuthProvider) == null) {
      return const BackupResult(BackupOutcome.notSignedIn);
    }
    final db = _ref.read(databaseProvider);
    final dir = await _docs();
    try {
      final client = _client();
      final pkg = await PackageInfo.fromPlatform();
      final now = DateTime.now();
      final settings = _snapshotSettings();
      final recordCount = await db.countRecords();
      final json = await _service.exportJson(
        settings: settings,
        appVersion: pkg.version,
        now: now,
      );
      final sqlite = await _service.exportSqlite(dir);
      final existing = await client.listBackups();
      await client.upload(
        json: json,
        jsonMeta: BackupMetadata(
          schemaVersion: db.schemaVersion,
          createdAt: now,
          recordCount: recordCount,
          appVersion: pkg.version,
          formatVersion: kBackupFormatVersion,
        ),
        rotate: shouldRotate(
          existing.latest,
          now: now,
          appVersion: pkg.version,
          schemaVersion: db.schemaVersion,
        ),
        legacySqlite: sqlite,
        legacyMeta: BackupMetadata(
          schemaVersion: kLegacySchemaTag,
          createdAt: now,
          recordCount: recordCount,
          appVersion: pkg.version,
          settings: settings,
        ),
      );
      await _ref.read(backupPrefsProvider.notifier).markBackupNow();
      return const BackupResult(BackupOutcome.success);
    } on DriveAuthRequired {
      return const BackupResult(BackupOutcome.notSignedIn);
    } on SocketException catch (e) {
      return BackupResult(BackupOutcome.networkError, e.message);
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('storageQuotaExceeded')) {
        return BackupResult(BackupOutcome.quotaExceeded, msg);
      }
      return BackupResult(BackupOutcome.unknownError, msg);
    }
  }

  /// Restores from Drive. [previous] reads the rotated-out copy instead of the
  /// newest one. Nothing is refused for being from a newer app: only a file
  /// whose format the reader cannot parse (see [BackupTooNewException]).
  Future<RestoreResult> restoreFromDrive({bool previous = false}) async {
    if (_ref.read(googleAuthProvider) == null) {
      return const RestoreResult(RestoreOutcome.notSignedIn);
    }
    try {
      final all = await _client().listBackups();
      final info = previous ? all.previous : all.best;
      if (info == null) return const RestoreResult(RestoreOutcome.notFound);
      final bytes = await _client().download(info.fileId);
      return await _import(bytes, settingsFallback: info.metadata?.settings);
    } on DriveAuthRequired {
      return const RestoreResult(RestoreOutcome.notSignedIn);
    } on SocketException catch (e) {
      return RestoreResult(RestoreOutcome.networkError, e.message);
    } catch (e) {
      return RestoreResult(RestoreOutcome.unknownError, e.toString());
    }
  }

  /// The portable JSON backup of this device, for Export and Share.
  Future<Uint8List> exportBytes() async {
    final pkg = await PackageInfo.fromPlatform();
    return _service.exportJson(
      settings: _snapshotSettings(),
      appVersion: pkg.version,
      now: DateTime.now(),
    );
  }

  /// Restores from a file the user picked: JSON, or a `.sqlite` from any
  /// version of the app.
  Future<RestoreResult> importBytes(Uint8List bytes) async {
    try {
      return await _import(bytes);
    } catch (e) {
      return RestoreResult(RestoreOutcome.unknownError, e.toString());
    }
  }

  Future<RestoreResult> _import(
    Uint8List bytes, {
    Map<String, dynamic>? settingsFallback,
  }) async {
    final ImportReport report;
    try {
      report = await _service.importBytes(
        bytes,
        safetyDir: await _docs(),
        settingsFallback: settingsFallback,
      );
    } on BackupTooNewException catch (e) {
      return RestoreResult(RestoreOutcome.readerTooOld, e.message);
    } on BackupFormatException catch (e) {
      return RestoreResult(RestoreOutcome.invalidFile, e.message);
    }
    // Bring back the user's settings (currency, theme, ...) from the backup.
    await _applySettings(report.settings);
    // Rebuild every provider that reads from the database so the restored data
    // shows immediately, with no app restart.
    _ref.invalidate(databaseProvider);
    await _ref.read(backupPrefsProvider.notifier).setRemoteNewer(false);
    return RestoreResult(RestoreOutcome.success, null, report);
  }

  /// Current app settings, serialized for inclusion in a backup.
  Map<String, dynamic> _snapshotSettings() => {
        'currencyCode': _ref.read(currencyProvider).code,
        'themeMode': themeModeToString(_ref.read(themeModeProvider)),
        'displayName': _ref.read(displayNameProvider),
        'balanceHidden': _ref.read(balanceHiddenProvider),
        'reminders': _ref.read(reminderPrefsProvider).toJson(),
        'features': _ref.read(featuresProvider).toJson(),
        'catEnabled': _ref.read(catEnabledProvider),
      };

  /// Applies settings from a restored backup, updating both persistence and
  /// the live providers so the UI reflects them right away.
  Future<void> _applySettings(Map<String, dynamic>? s) async {
    if (s == null) return;
    final code = s['currencyCode'];
    if (code is String) await _ref.read(currencyProvider.notifier).set(code);
    final theme = s['themeMode'];
    if (theme is String) {
      await _ref
          .read(themeModeProvider.notifier)
          .set(themeModeFromString(theme));
    }
    final name = s['displayName'];
    if (name is String) await _ref.read(displayNameProvider.notifier).set(name);
    final hidden = s['balanceHidden'];
    if (hidden is bool) {
      await _ref.read(balanceHiddenProvider.notifier).set(hidden);
    }
    // Permission is per install, so a restored "on" stays unscheduled until
    // this device allows notifications (Settings shows why).
    final reminders = s['reminders'];
    if (reminders is Map<String, dynamic>) {
      await _ref.read(reminderPrefsProvider.notifier).restore(reminders);
    }
    // Older backups have no 'catEnabled' key: leave the cat as it is.
    final cat = s['catEnabled'];
    if (cat is bool) await _ref.read(catEnabledProvider.notifier).set(cat);
    // Older backups have no 'features' key: leave the toggles as they are.
    final features = s['features'];
    if (features is Map) {
      await _ref
          .read(featuresProvider.notifier)
          .setAll(FeatureFlags.fromJson(features));
    }
  }

  /// Backs up automatically when conditions are met. [minInterval] throttles
  /// how stale the last backup must be — 24h for launch/connectivity triggers,
  /// shorter for the app-backgrounded trigger so recent edits aren't lost.
  Future<BackupResult?> autoBackupIfDue({
    Duration minInterval = const Duration(hours: 24),
  }) async {
    final prefs = _ref.read(backupPrefsProvider);
    if (!prefs.enabled) return null;
    final account = _ref.read(googleAuthProvider);
    if (account == null) return null;
    final last = prefs.lastBackupAt;
    if (last != null && DateTime.now().difference(last) < minInterval) {
      return null;
    }
    if (prefs.wifiOnly) {
      final list = await Connectivity().checkConnectivity();
      if (!list.contains(ConnectivityResult.wifi)) return null;
    }

    // Conflict guard: never let an automatic backup clobber a cloud copy that
    // looks newer than what this device last uploaded (e.g. another device).
    // The user is prompted to restore instead.
    final remote = await findLatest();
    if (remote != null) {
      final remoteCreated = remote.metadata?.createdAt;
      final bool remoteIsNewer;
      if (last != null) {
        // Cloud modified after our last upload → another device got ahead.
        remoteIsNewer = remoteCreated != null && remoteCreated.isAfter(last);
      } else {
        // Never backed up from this device: only defer to the cloud when we
        // have nothing to lose locally (empty DB). Otherwise upload our data.
        remoteIsNewer = await _ref.read(databaseProvider).isEmpty();
      }
      if (remoteIsNewer) {
        await _ref.read(backupPrefsProvider.notifier).setRemoteNewer(true);
        return const BackupResult(BackupOutcome.remoteNewer);
      }
    }

    try {
      final result = await backupNow();
      // Record non-transient failures so the UI can warn the user. Network
      // errors are transient and intentionally ignored.
      if (result.outcome != BackupOutcome.success &&
          result.outcome != BackupOutcome.networkError) {
        await _ref
            .read(backupPrefsProvider.notifier)
            .setLastError(_backupErrorText(result.outcome));
      }
      return result;
    } catch (e) {
      await _ref
          .read(backupPrefsProvider.notifier)
          .setLastError('Backup failed: $e');
      return null;
    }
  }

  String _backupErrorText(BackupOutcome o) {
    switch (o) {
      case BackupOutcome.quotaExceeded:
        return 'Google Drive storage is full.';
      case BackupOutcome.notSignedIn:
        return 'Signed out — reconnect to keep backing up.';
      default:
        return 'Last automatic backup failed.';
    }
  }
}

final backupRepoProvider = Provider<BackupRepo>((ref) => BackupRepo(ref));
