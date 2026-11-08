import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kOnboardingSeen = 'onboarding_seen_v1';
const _kSettingsMovedSeen = 'settings_moved_coach_seen_v1';

class OnboardingRepo {
  Future<bool> isSeen() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_kOnboardingSeen) ?? false;
  }

  Future<void> markSeen() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kOnboardingSeen, true);
    // A fresh install never had Settings in the bar, so nothing "moved".
    await p.setBool(_kSettingsMovedSeen, true);
  }

  /// One-time "Settings moved to your avatar" hint for people updating from
  /// the 5-tab bar.
  Future<bool> isSettingsMovedSeen() async {
    final p = await SharedPreferences.getInstance();
    return p.getBool(_kSettingsMovedSeen) ?? false;
  }

  Future<void> markSettingsMovedSeen() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kSettingsMovedSeen, true);
  }

  Future<void> reset() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_kOnboardingSeen);
  }
}

final onboardingRepoProvider = Provider<OnboardingRepo>((_) => OnboardingRepo());

final onboardingSeenProvider = FutureProvider<bool>((ref) {
  return ref.watch(onboardingRepoProvider).isSeen();
});

final settingsMovedSeenProvider = FutureProvider<bool>((ref) {
  return ref.watch(onboardingRepoProvider).isSettingsMovedSeen();
});
