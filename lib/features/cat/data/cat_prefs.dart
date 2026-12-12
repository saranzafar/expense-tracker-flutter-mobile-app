/// The cat's own settings: on/off, the personality seed and when the app was
/// last seen. Kept apart from SettingsRepo so the cat can be removed in one go.
///
/// A persisted setting is wired in three places, as everywhere in the app: the
/// repo (here), the notifier (here), and the overrides in main.dart.
library;

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kEnabled = 'cat_enabled';
const _kSeed = 'cat_seed';
const _kLastSeen = 'cat_last_seen_ms';

class CatPrefsRepo {
  /// On by default: the cat is part of the first run, and a Settings switch
  /// turns it off.
  Future<bool> readEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_kEnabled) ?? true;

  Future<void> writeEnabled(bool v) async =>
      (await SharedPreferences.getInstance()).setBool(_kEnabled, v);

  /// The per-install personality seed, drawn once and kept.
  Future<int> readOrCreateSeed() async {
    final p = await SharedPreferences.getInstance();
    final existing = p.getInt(_kSeed);
    if (existing != null) return existing;
    final seed = math.Random().nextInt(0x7FFFFFFF);
    await p.setInt(_kSeed, seed);
    return seed;
  }

  Future<DateTime?> readLastSeen() async {
    final ms = (await SharedPreferences.getInstance()).getInt(_kLastSeen);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> writeLastSeen(DateTime at) async =>
      (await SharedPreferences.getInstance()).setInt(
        _kLastSeen,
        at.millisecondsSinceEpoch,
      );
}

final catPrefsRepoProvider = Provider<CatPrefsRepo>((_) => CatPrefsRepo());

class CatEnabledNotifier extends Notifier<bool> {
  @override
  bool build() => false; // overridden in main()

  Future<void> set(bool v) async {
    state = v;
    await ref.read(catPrefsRepoProvider).writeEnabled(v);
  }
}

/// Whether the cat is shown. Off means nothing is built: no ticker, no timer,
/// no images decoded.
final catEnabledProvider = NotifierProvider<CatEnabledNotifier, bool>(
  CatEnabledNotifier.new,
);

/// The personality seed (overridden in main() with the persisted one).
final catSeedProvider = Provider<int>((_) => 20240611);

/// Hours since the app was last open when this launch began (overridden in main()).
final catAbsenceHoursProvider = Provider<double>((_) => 0);
