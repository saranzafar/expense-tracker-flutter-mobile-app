/// Shared cat state that widgets across the app touch.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cat_world.dart';

/// Where amounts and perches register themselves. One per app.
final perchRegistryProvider = Provider<PerchRegistry>((_) => PerchRegistry.shared);

class CatScrollingNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool v) {
    if (state != v) state = v;
  }
}

/// True while Home is being scrolled (and briefly after). The cat hides for it:
/// the perches it knows move with the page, and a cat sliding over a list that
/// is flinging past would read as a glitch.
final catScrollingProvider = NotifierProvider<CatScrollingNotifier, bool>(
  CatScrollingNotifier.new,
);
