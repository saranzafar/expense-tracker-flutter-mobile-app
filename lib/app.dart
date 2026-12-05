import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/motion.dart';
import 'core/theme.dart';
import 'data/onboarding_repo.dart';
import 'data/database.dart';
import 'data/providers.dart';
import 'data/settings_repo.dart';
import 'features/shared/island/island.dart';
import 'features/onboarding/ui/onboarding_page.dart';
import 'shell/home_shell.dart';

/// The app's one navigator. The island lives above it (see [XpenseApp]), so
/// anything the island opens goes through this key.
final rootNavigatorKey = GlobalKey<NavigatorState>();

class XpenseApp extends ConsumerWidget {
  const XpenseApp({super.key});

  /// Tapping the sync status: if ops were refused (parked), take the person
  /// to Groups, where the failed ops are listed with their reasons.
  static Future<void> _onIslandStatusTap(WidgetRef ref) async {
    final List<PendingOpRow> failed =
        await ref.read(databaseProvider).watchFailedOps().first;
    if (failed.isEmpty) return;
    rootNavigatorKey.currentState?.popUntil((r) => r.isFirst);
    ref.read(shellNavProvider.notifier).goToTab(ShellTab.groups);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: 'Xpense Tracker',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      darkTheme: buildDarkAppTheme(),
      themeMode: mode,
      themeAnimationDuration: AppMotion.med,
      themeAnimationCurve: AppMotion.enter,
      navigatorKey: rootNavigatorKey,
      // Mounted once, above the navigator: the island floats over every
      // route and survives pushes and pops.
      builder: (context, child) => IslandHost(
        onStatusTap: (_) => _onIslandStatusTap(ref),
        child: child!,
      ),
      // AppBarTheme covers pages that have an AppBar; this covers the ones
      // that don't — splash, onboarding and the search overlay.
      home: Builder(
        builder: (context) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: context.palette.overlayStyle,
          child: const _RootGate(),
        ),
      ),
    );
  }
}

class _RootGate extends ConsumerStatefulWidget {
  const _RootGate();
  @override
  ConsumerState<_RootGate> createState() => _RootGateState();
}

class _RootGateState extends ConsumerState<_RootGate> {
  @override
  Widget build(BuildContext context) {
    final seen = ref.watch(onboardingSeenProvider);
    return seen.when(
      loading: () => const _Splash(),
      error: (_, _) => const HomeShell(),
      // Automatic backup is triggered from HomeShell (on mount, on silent
      // sign-in, and debounced after edits) — see home_shell.dart.
      data: (seen) => seen ? const HomeShell() : const OnboardingPage(),
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}
