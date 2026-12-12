/// Loads the cat's manifest and atlases from the asset bundle.
library;

import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cat_manifest.dart';

/// Where the cat's pixels come from. The layer decodes an atlas the first time
/// a clip is needed and keeps a few; tests swap in a fake.
abstract class CatAssets {
  Future<CatManifest> manifest();

  /// Decode [clip]'s atlas for the light or dark theme. The caller owns (and
  /// disposes) the returned image.
  Future<ui.Image> atlas({required bool dark, required String clip});
}

class BundleCatAssets implements CatAssets {
  BundleCatAssets([AssetBundle? bundle]) : _bundle = bundle ?? rootBundle;
  final AssetBundle _bundle;

  @override
  Future<CatManifest> manifest() async =>
      CatManifest.parse(await _bundle.loadString('assets/cat/manifest.json'));

  @override
  Future<ui.Image> atlas({required bool dark, required String clip}) async {
    final theme = dark ? 'dark' : 'light';
    final data = await _bundle.load('assets/cat/$theme/$clip.webp');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }
}

final catAssetsProvider = Provider<CatAssets>((_) => BundleCatAssets());
