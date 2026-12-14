import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// The default name of an exported backup: `xpense-backup-2026-12-12.json`.
String exportFileName(DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  return 'xpense-backup-${now.year}-${two(now.month)}-${two(now.day)}.json';
}

/// Saves [bytes] where the user chooses, through the system "save as" screen
/// (Android's Storage Access Framework), which needs no storage permission.
/// Returns the saved location, or null if the user cancelled.
Future<String?> saveExportToDevice(Uint8List bytes, String fileName) async {
  try {
    return await FilePicker.saveFile(
      dialogTitle: 'Save backup',
      fileName: fileName,
      bytes: bytes,
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
  } on PlatformException catch (e) {
    debugPrint('[backup_local] save failed: ${e.code} ${e.message}');
    rethrow;
  }
}

/// Opens the system share sheet with the backup attached, so it can go to Drive,
/// email or a chat. Returns false if the sheet was dismissed.
Future<bool> shareExport(Uint8List bytes, String fileName) async {
  final dir = await getTemporaryDirectory();
  final file = File(p.join(dir.path, fileName));
  await file.writeAsBytes(bytes, flush: true);
  try {
    final r = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/json')],
        subject: 'Xpense backup',
      ),
    );
    return r.status != ShareResultStatus.dismissed;
  } finally {
    // The share sheet has read the file by the time the call returns.
    try {
      await file.delete();
    } catch (_) {}
  }
}

/// Lets the user pick a backup file: a `.json` export, or a `.sqlite` file from
/// any version of the app. Returns its bytes, or null if cancelled. No filter
/// is applied because Android reports no usable type for `.sqlite`.
Future<Uint8List?> pickBackupFile() async {
  final r = await FilePicker.pickFiles(
    dialogTitle: 'Choose a backup',
    type: FileType.any,
    withData: true,
  );
  if (r == null || r.files.isEmpty) return null;
  final f = r.files.single;
  final bytes = f.bytes;
  if (bytes != null) return bytes;
  final path = f.path;
  if (path == null) return null;
  return File(path).readAsBytes();
}
