/// The render manifest (assets/cat/manifest.json, written by tool/cat/render_cat.js).
///
/// Each clip is one atlas per theme: a grid of equally sized cells, read left
/// to right then top to bottom. A clip is an optional intro, which plays once
/// (and backwards to leave), followed by a loop. All clips face right; the
/// player mirrors for left.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

enum CatLoopMode { loop, pingpong, none }

/// Where a clip starts and ends: standing or sitting. Chaining clips through
/// these two poses is what keeps the cat from popping between them.
enum CatHub { stand, sit }

class CatClip {
  CatClip({
    required this.name,
    required this.frames,
    required this.introFrames,
    required this.loopFrames,
    required this.introFps,
    required this.loopFps,
    required this.loopMode,
    required this.hubIn,
    required this.hubOut,
    required this.cols,
    required this.boxes,
  }) : footprint = _union(boxes);

  factory CatClip.fromJson(String name, Map<String, dynamic> j) => CatClip(
        name: name,
        frames: j['frames'] as int,
        introFrames: j['introFrames'] as int,
        loopFrames: j['loopFrames'] as int,
        introFps: (j['introFps'] as num).toDouble(),
        loopFps: (j['loopFps'] as num).toDouble(),
        loopMode: CatLoopMode.values.byName(j['loopMode'] as String),
        hubIn: CatHub.values.byName(j['hubIn'] as String),
        hubOut: CatHub.values.byName(j['hubOut'] as String),
        cols: j['cols'] as int,
        boxes: [
          for (final b in j['boxes'] as List)
            Rect.fromLTWH((b[0] as num).toDouble(), (b[1] as num).toDouble(),
                (b[2] as num).toDouble(), (b[3] as num).toDouble()),
        ],
      );

  final String name;
  final int frames;
  final int introFrames;
  final int loopFrames;
  final double introFps;
  final double loopFps;
  final CatLoopMode loopMode;
  final CatHub hubIn;
  final CatHub hubOut;
  final int cols;

  /// Tight bounds of the opaque cat in each frame, in atlas pixels.
  final List<Rect> boxes;

  /// Union of [boxes]: what the clip can ever cover.
  final Rect footprint;

  /// The cell of [frame] inside the atlas, for a square cell of [cell] px.
  Rect cellRect(int frame, double cell) =>
      Rect.fromLTWH((frame % cols) * cell, (frame ~/ cols) * cell, cell, cell);

  static Rect _union(List<Rect> boxes) {
    var l = double.infinity, t = double.infinity, r = -double.infinity, b = -double.infinity;
    for (final x in boxes) {
      l = math.min(l, x.left);
      t = math.min(t, x.top);
      r = math.max(r, x.right);
      b = math.max(b, x.bottom);
    }
    return Rect.fromLTRB(l, t, r, b);
  }
}

class CatManifest {
  CatManifest({
    required this.cell,
    required this.anchor,
    required this.pxPerUnit,
    required this.clips,
  });

  factory CatManifest.parse(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    final a = j['anchor'] as Map<String, dynamic>;
    return CatManifest(
      cell: (j['cell'] as num).toDouble(),
      anchor: Offset((a['x'] as num).toDouble(), (a['y'] as num).toDouble()),
      pxPerUnit: (j['pxPerUnit'] as num).toDouble(),
      clips: {
        for (final e in (j['clips'] as Map<String, dynamic>).entries)
          e.key: CatClip.fromJson(e.key, e.value as Map<String, dynamic>),
      },
    );
  }

  /// Edge length of one atlas cell in pixels.
  final double cell;

  /// Where the cat's ground point (feet, under the torso) sits in a cell.
  final Offset anchor;

  /// Cell pixels per model unit, to match walking speed to the stride.
  final double pxPerUnit;
  final Map<String, CatClip> clips;

  CatClip clip(String name) => clips[name]!;
}
