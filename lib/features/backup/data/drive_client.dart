import 'dart:convert';
import 'dart:typed_data';

import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

/// The portable JSON backup: the file new builds restore from.
const kBackupJsonName = 'xpense-backup.json';

/// The copy that was "latest" before the last rotation. A single bad upload can
/// never destroy the only good backup again.
const kBackupPrevName = 'xpense-backup.prev.json';

/// The legacy SQLite mirror. v1.0.x and v2.0.0 only know this name, so it is
/// still written, tagged [kLegacySchemaTag]; see `docs/decisions.md`.
const kBackupFileName = 'xpense-backup.sqlite';

/// The `schemaVersion` written on the legacy mirror's metadata. The frozen
/// check in v1.0.x refuses anything above 7 and v2.0.0 anything above 8, so 7
/// is the number both accept. It is honest only while every schema change since
/// v7 is **additive** (new tables, new nullable columns): the older app then
/// opens the file, ignores what it does not know and reads what it does. A
/// migration that drops or renames a column breaks that promise, and must stop
/// the mirror (see `test/backup_legacy_mirror_test.dart`).
const kLegacySchemaTag = 7;

/// Which of the three Drive files a [RemoteBackupInfo] is.
enum BackupSlot { latest, previous, legacy }

class _AuthedClient extends http.BaseClient {
  _AuthedClient(this._inner, this._headers);
  final http.Client _inner;
  final Map<String, String> _headers;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers.addAll(_headers);
    return _inner.send(request);
  }
}

/// Small summary stored in the Drive file's `description`. The JSON file keeps
/// its settings inside the file; only the legacy mirror also carries them here,
/// because that is where v1.0.x and v2.0.0 look.
class BackupMetadata {
  final int schemaVersion;
  final DateTime createdAt;
  final int recordCount;
  final String appVersion;

  /// The JSON format version, or null for a legacy SQLite file.
  final int? formatVersion;
  final Map<String, dynamic>? settings;

  const BackupMetadata({
    required this.schemaVersion,
    required this.createdAt,
    required this.recordCount,
    required this.appVersion,
    this.formatVersion,
    this.settings,
  });

  String toJsonString() => jsonEncode({
        'schemaVersion': schemaVersion,
        'createdAt': createdAt.toIso8601String(),
        'recordCount': recordCount,
        'appVersion': appVersion,
        if (formatVersion != null) 'formatVersion': formatVersion,
        if (settings != null) 'settings': settings,
      });

  static BackupMetadata? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return BackupMetadata(
        schemaVersion: m['schemaVersion'] as int? ?? 1,
        createdAt: DateTime.tryParse(m['createdAt'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        recordCount: m['recordCount'] as int? ?? 0,
        appVersion: m['appVersion'] as String? ?? 'unknown',
        formatVersion: m['formatVersion'] as int?,
        settings: m['settings'] as Map<String, dynamic>?,
      );
    } catch (_) {
      return null;
    }
  }
}

class RemoteBackupInfo {
  final String fileId;
  final BackupSlot slot;
  final int sizeBytes;
  final DateTime modifiedAt;
  final BackupMetadata? metadata;
  const RemoteBackupInfo({
    required this.fileId,
    required this.slot,
    required this.sizeBytes,
    required this.modifiedAt,
    required this.metadata,
  });

  /// When this backup was made, from its metadata when it has any.
  DateTime get madeAt => metadata?.createdAt ?? modifiedAt;
}

/// Everything the app keeps in the Drive app folder.
class RemoteBackups {
  const RemoteBackups({this.latest, this.previous, this.legacy});
  final RemoteBackupInfo? latest;
  final RemoteBackupInfo? previous;
  final RemoteBackupInfo? legacy;

  /// What a plain "restore" should read: the JSON, else the previous JSON, else
  /// the legacy SQLite file (a backup from v1.0.x or v2.0.0).
  RemoteBackupInfo? get best => latest ?? previous ?? legacy;
}

/// Whether the next upload should push the current "latest" into the
/// "previous" slot, or simply overwrite it.
///
/// Rotating on every upload would make "previous" a copy from two minutes ago
/// (uploads follow every edit), which protects nothing. So rotate when the
/// latest is a day old, and **always** when it was written by a different app
/// or schema version: that is the case that cost a user his only v7 backup.
bool shouldRotate(
  RemoteBackupInfo? latest, {
  required DateTime now,
  required String appVersion,
  required int schemaVersion,
  Duration minAge = const Duration(hours: 24),
}) {
  if (latest == null) return false;
  final meta = latest.metadata;
  if (meta == null) return true;
  if (meta.appVersion != appVersion || meta.schemaVersion != schemaVersion) {
    return true;
  }
  return now.difference(latest.madeAt) >= minAge;
}

class DriveClient {
  /// [headers] is called per request so a refreshed token is always used.
  /// [httpClient] exists for tests, which stand a fake Drive behind it.
  DriveClient(this._headers, {http.Client Function()? httpClient})
      : _httpClient = httpClient ?? http.Client.new;
  final Future<Map<String, String>> Function() _headers;
  final http.Client Function() _httpClient;

  Future<drive.DriveApi> _api() async {
    final headers = await _headers();
    final client = _AuthedClient(_httpClient(), headers);
    return drive.DriveApi(client);
  }

  static BackupSlot? _slotOf(String? name) => switch (name) {
        kBackupJsonName => BackupSlot.latest,
        kBackupPrevName => BackupSlot.previous,
        kBackupFileName => BackupSlot.legacy,
        _ => null,
      };

  Future<RemoteBackups> listBackups() async {
    final api = await _api();
    return _list(api);
  }

  Future<RemoteBackups> _list(drive.DriveApi api) async {
    final list = await api.files.list(
      spaces: 'appDataFolder',
      q: 'trashed = false',
      $fields: 'files(id, name, size, modifiedTime, description)',
      pageSize: 50,
    );
    final best = <BackupSlot, RemoteBackupInfo>{};
    for (final f in list.files ?? const <drive.File>[]) {
      final slot = _slotOf(f.name);
      if (slot == null || f.id == null) continue;
      final info = RemoteBackupInfo(
        fileId: f.id!,
        slot: slot,
        sizeBytes: int.tryParse(f.size ?? '0') ?? 0,
        modifiedAt: f.modifiedTime ?? DateTime.now(),
        metadata: BackupMetadata.tryParse(f.description),
      );
      final cur = best[slot];
      // Latest-modified wins if a slot somehow has duplicates.
      if (cur == null || info.modifiedAt.isAfter(cur.modifiedAt)) {
        best[slot] = info;
      }
    }
    return RemoteBackups(
      latest: best[BackupSlot.latest],
      previous: best[BackupSlot.previous],
      legacy: best[BackupSlot.legacy],
    );
  }

  /// The best backup to restore from, or null if there is none.
  Future<RemoteBackupInfo?> findBackup() async => (await listBackups()).best;

  /// Uploads the JSON backup and refreshes the legacy SQLite mirror.
  ///
  /// With [rotate], the existing latest is renamed to the previous slot first
  /// (dropping the older previous), so the file it replaces survives. The
  /// order keeps something restorable at every step: if the upload of the new
  /// latest fails, the old one is already safe as "previous".
  Future<void> upload({
    required Uint8List json,
    required BackupMetadata jsonMeta,
    required bool rotate,
    required Uint8List legacySqlite,
    required BackupMetadata legacyMeta,
  }) async {
    final api = await _api();
    final existing = await _list(api);

    final jsonMedia = drive.Media(Stream.value(json), json.length,
        contentType: 'application/json');
    final latest = existing.latest;
    final legacyOld = existing.legacy;
    if (latest == null && existing.previous == null && legacyOld != null) {
      // First upload by a build that writes the JSON format: the old SQLite
      // file is about to be overwritten with new data, so keep what it holds as
      // the previous copy. (Restore reads a file's bytes, not its name.)
      await api.files.copy(
        drive.File()
          ..name = kBackupPrevName
          ..parents = ['appDataFolder'],
        legacyOld.fileId,
      );
    }
    if (latest != null && rotate) {
      final oldPrev = existing.previous;
      if (oldPrev != null) await api.files.delete(oldPrev.fileId);
      await api.files.update(drive.File()..name = kBackupPrevName, latest.fileId);
      await _create(api, kBackupJsonName, jsonMeta, jsonMedia);
    } else if (latest != null) {
      await api.files.update(
        drive.File()..description = jsonMeta.toJsonString(),
        latest.fileId,
        uploadMedia: jsonMedia,
      );
    } else {
      await _create(api, kBackupJsonName, jsonMeta, jsonMedia);
    }

    final legacyMedia = drive.Media(
        Stream.value(legacySqlite), legacySqlite.length,
        contentType: 'application/octet-stream');
    final legacy = existing.legacy;
    if (legacy == null) {
      await _create(api, kBackupFileName, legacyMeta, legacyMedia);
    } else {
      await api.files.update(
        drive.File()..description = legacyMeta.toJsonString(),
        legacy.fileId,
        uploadMedia: legacyMedia,
      );
    }
  }

  Future<void> _create(drive.DriveApi api, String name, BackupMetadata meta,
      drive.Media media) async {
    final file = drive.File()
      ..name = name
      ..parents = ['appDataFolder']
      ..description = meta.toJsonString();
    await api.files.create(file, uploadMedia: media);
  }

  Future<Uint8List> download(String fileId) async {
    final api = await _api();
    final media = await api.files.get(fileId,
        downloadOptions: drive.DownloadOptions.fullMedia) as drive.Media;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in media.stream) {
      builder.add(chunk);
    }
    return builder.toBytes();
  }
}
