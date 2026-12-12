import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeDriveFile {
  FakeDriveFile(this.id, this.name, this.bytes, this.description, this.modified);
  final String id;
  String name;
  Uint8List bytes;
  String? description;
  DateTime modified;
}

/// A just-enough Drive v3 for the app-data folder: list, multipart create and
/// update, metadata-only update (rename), delete, copy and media download. Runs
/// the real googleapis client against it, so the request shapes are the real
/// ones.
class FakeDrive {
  final files = <String, FakeDriveFile>{};
  int _n = 0;
  DateTime _clock = DateTime.utc(2026, 12, 1);
  final log = <String>[];

  DateTime _tick() => _clock = _clock.add(const Duration(minutes: 1));

  FakeDriveFile? named(String name) {
    for (final f in files.values) {
      if (f.name == name) return f;
    }
    return null;
  }

  List<String> get names => files.values.map((f) => f.name).toList()..sort();

  FakeDriveFile add(String name, List<int> bytes, {String? description}) {
    final f = FakeDriveFile(
      'id${++_n}',
      name,
      Uint8List.fromList(bytes),
      description,
      _tick(),
    );
    files[f.id] = f;
    return f;
  }

  http.Client client() => MockClient((req) async {
        final path = req.url.path;
        final id = RegExp(r'/files/([^/]+)').firstMatch(path)?.group(1);
        log.add('${req.method} $path');

        if (req.method == 'GET' && id == null) {
          return _json({
            'files': [for (final f in files.values) _resource(f)],
          });
        }
        if (req.method == 'GET' && req.url.queryParameters['alt'] == 'media') {
          return http.Response.bytes(
            files[id]!.bytes,
            200,
            headers: {'content-type': 'application/octet-stream'},
          );
        }
        if (req.method == 'DELETE') {
          files.remove(id);
          return http.Response('', 204);
        }
        if (req.method == 'POST' && path.endsWith('/copy')) {
          final src = files[id]!;
          final meta = jsonDecode(req.body) as Map<String, dynamic>;
          final f = add(
            meta['name'] as String? ?? src.name,
            src.bytes,
            description: meta['description'] as String? ?? src.description,
          );
          return _json(_resource(f));
        }
        final isUpload = path.contains('/upload/');
        Map<String, dynamic> meta;
        Uint8List? media;
        if (isUpload) {
          final parts = _multipart(req);
          meta = jsonDecode(utf8.decode(parts.$1)) as Map<String, dynamic>;
          media = parts.$2;
        } else {
          meta = req.body.isEmpty
              ? {}
              : jsonDecode(req.body) as Map<String, dynamic>;
        }
        if (req.method == 'POST') {
          final f = add(
            meta['name'] as String,
            media ?? Uint8List(0),
            description: meta['description'] as String?,
          );
          return _json(_resource(f));
        }
        // PATCH: update metadata and/or content.
        final f = files[id]!;
        if (meta['name'] != null) f.name = meta['name'] as String;
        if (meta.containsKey('description')) {
          f.description = meta['description'] as String?;
        }
        if (media != null) f.bytes = media;
        f.modified = _tick();
        return _json(_resource(f));
      });

  Map<String, Object?> _resource(FakeDriveFile f) => {
        'id': f.id,
        'name': f.name,
        'size': '${f.bytes.length}',
        'modifiedTime': f.modified.toIso8601String(),
        'description': f.description,
      };

  http.Response _json(Object body) => http.Response(
        jsonEncode(body),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  /// multipart/related: a JSON metadata part, then the media part.
  (Uint8List, Uint8List?) _multipart(http.Request req) {
    final ct = req.headers['content-type'] ?? '';
    final boundary = RegExp(r'boundary=([^;]+)')
        .firstMatch(ct)!
        .group(1)!
        .replaceAll('"', '');
    final body = latin1.decode(req.bodyBytes);
    final pieces = body
        .split('--$boundary')
        .where((p) => p.trim().isNotEmpty && p.trim() != '--')
        .toList();
    Uint8List content(String piece) {
      final start = piece.indexOf('\r\n\r\n') + 4;
      var end = piece.length;
      if (piece.endsWith('\r\n')) end -= 2;
      final headers = piece.substring(0, start).toLowerCase();
      final text = piece.substring(start, end);
      if (headers.contains('base64')) return base64Decode(text.trim());
      return Uint8List.fromList(latin1.encode(text));
    }

    final meta = content(pieces.first);
    final media = pieces.length > 1 ? content(pieces[1]) : null;
    return (meta, media);
  }
}
