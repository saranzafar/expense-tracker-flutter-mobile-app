/// Feature toggles (Settings → Features) and what is effectively on.
///
/// Hiding a feature hides its surfaces (tab, rows, tiles, search sections) and
/// nothing else. Data is never deleted and the balance keeps counting it, so
/// the headline number stays explainable.
///
/// Three pieces, like every persisted setting: [FeaturesRepo] (disk),
/// [FeaturesNotifier] (state, throwaway `build()`, overridden in `main.dart`
/// with the values already read) and [featureAvailabilityProvider] (what the
/// rest of the app reads: stored choice combined with its dependencies).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/account/data/account_providers.dart'
    show supabaseEnabledProvider;

/// The user-switchable features. Reminders and the cat have their own owners
/// and are added by their own change; keep their rows out of here.
enum AppFeature { groups, split, loans, projects, insights }
// SLOT: AppFeature.reminders (owned by the notifications work) and
// AppFeature.cat (owned by the cat work) go here, with their own prefs keys.

extension AppFeatureInfo on AppFeature {
  String get prefsKey => 'feature_$name';
  String get label => switch (this) {
        AppFeature.groups => 'Groups',
        AppFeature.split => 'Split',
        AppFeature.loans => 'Loans',
        AppFeature.projects => 'Projects',
        AppFeature.insights => 'Insights',
      };
}

/// What the user chose, per feature. Defaults to everything on, so a missing
/// key (a fresh install, an older backup) means on.
@immutable
class FeatureFlags {
  const FeatureFlags({
    this.groups = true,
    this.split = true,
    this.loans = true,
    this.projects = true,
    this.insights = true,
  });

  final bool groups;
  final bool split;
  final bool loans;
  final bool projects;
  final bool insights;

  static const all = FeatureFlags();

  bool operator [](AppFeature f) => switch (f) {
        AppFeature.groups => groups,
        AppFeature.split => split,
        AppFeature.loans => loans,
        AppFeature.projects => projects,
        AppFeature.insights => insights,
      };

  FeatureFlags with_(AppFeature f, bool v) => FeatureFlags(
        groups: f == AppFeature.groups ? v : groups,
        split: f == AppFeature.split ? v : split,
        loans: f == AppFeature.loans ? v : loans,
        projects: f == AppFeature.projects ? v : projects,
        insights: f == AppFeature.insights ? v : insights,
      );

  /// For the backup settings JSON.
  Map<String, bool> toJson() => {for (final f in AppFeature.values) f.name: this[f]};

  /// Tolerant: a missing or non-bool entry stays on.
  factory FeatureFlags.fromJson(Object? json) {
    if (json is! Map) return all;
    bool read(AppFeature f) => json[f.name] is bool ? json[f.name] as bool : true;
    return FeatureFlags(
      groups: read(AppFeature.groups),
      split: read(AppFeature.split),
      loans: read(AppFeature.loans),
      projects: read(AppFeature.projects),
      insights: read(AppFeature.insights),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FeatureFlags &&
      other.groups == groups &&
      other.split == split &&
      other.loans == loans &&
      other.projects == projects &&
      other.insights == insights;

  @override
  int get hashCode => Object.hash(groups, split, loans, projects, insights);
}

class FeaturesRepo {
  Future<FeatureFlags> read() async {
    final p = await SharedPreferences.getInstance();
    bool get(AppFeature f) => p.getBool(f.prefsKey) ?? true;
    return FeatureFlags(
      groups: get(AppFeature.groups),
      split: get(AppFeature.split),
      loans: get(AppFeature.loans),
      projects: get(AppFeature.projects),
      insights: get(AppFeature.insights),
    );
  }

  Future<void> write(AppFeature f, bool on) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(f.prefsKey, on);
  }
}

class FeaturesNotifier extends Notifier<FeatureFlags> {
  @override
  FeatureFlags build() => FeatureFlags.all; // overridden in main()

  Future<void> set(AppFeature f, bool on) async {
    if (state[f] == on) return;
    state = state.with_(f, on);
    await FeaturesRepo().write(f, on);
  }

  /// Applies every flag at once (a restored backup).
  Future<void> setAll(FeatureFlags flags) async {
    for (final f in AppFeature.values) {
      await set(f, flags[f]);
    }
  }
}

final featuresProvider =
    NotifierProvider<FeaturesNotifier, FeatureFlags>(FeaturesNotifier.new);

/// One feature's effective state.
@immutable
class FeatureStatus {
  const FeatureStatus({required this.on, this.blockedReason});

  /// Whether the feature is effectively on (its surfaces show).
  final bool on;

  /// Why the switch cannot be used right now ("Turn on Groups first"). Null
  /// when the switch is free.
  final String? blockedReason;
  bool get blocked => blockedReason != null;

  @override
  bool operator ==(Object other) =>
      other is FeatureStatus &&
      other.on == on &&
      other.blockedReason == blockedReason;

  @override
  int get hashCode => Object.hash(on, blockedReason);
}

/// Effective state of every feature: [AppFeature.groups] needs Supabase in
/// the build; [AppFeature.split] needs Groups on. Turning Groups off switches
/// Split off in effect but keeps its stored choice, so it comes back with it.
@immutable
class FeatureAvailability {
  const FeatureAvailability(this._status);
  final Map<AppFeature, FeatureStatus> _status;

  FeatureStatus operator [](AppFeature f) => _status[f]!;
  bool on(AppFeature f) => _status[f]!.on;

  bool get groups => on(AppFeature.groups);
  bool get split => on(AppFeature.split);
  bool get loans => on(AppFeature.loans);
  bool get projects => on(AppFeature.projects);
  bool get insights => on(AppFeature.insights);

  /// Money shows when either half does.
  bool get money => loans || projects;

  @override
  bool operator ==(Object other) =>
      other is FeatureAvailability && mapEquals(other._status, _status);

  @override
  int get hashCode => Object.hashAll(
      [for (final f in AppFeature.values) _status[f].hashCode]);
}

const kSplitNeedsGroups = 'Turn on Groups first';

/// Pure, for tests: stored [flags] and whether the build has accounts.
FeatureAvailability computeAvailability(
  FeatureFlags flags, {
  required bool supabase,
}) {
  final groupsOn = flags.groups && supabase;
  return FeatureAvailability({
    AppFeature.groups: FeatureStatus(on: groupsOn),
    AppFeature.split: FeatureStatus(
      on: flags.split && groupsOn,
      blockedReason: groupsOn ? null : kSplitNeedsGroups,
    ),
    AppFeature.loans: FeatureStatus(on: flags.loans),
    AppFeature.projects: FeatureStatus(on: flags.projects),
    AppFeature.insights: FeatureStatus(on: flags.insights),
  });
}

final featureAvailabilityProvider = Provider<FeatureAvailability>((ref) {
  return computeAvailability(
    ref.watch(featuresProvider),
    supabase: ref.watch(supabaseEnabledProvider),
  );
});
