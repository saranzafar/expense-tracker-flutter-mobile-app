import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/glass.dart';
import '../core/haptics.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../data/providers.dart';
import '../features/account/data/account_providers.dart';
import '../features/backup/data/backup_repo.dart';
import '../features/groups/data/group_providers.dart';
import '../features/backup/data/google_auth.dart';
import '../features/groups/ui/groups_page.dart';
import '../features/home/ui/home_page.dart';
import '../features/loans/ui/loans_page.dart';
import '../features/projects/ui/projects_page.dart';
import '../features/records/ui/records_list_page.dart';
import '../features/search/data/search_providers.dart';
import '../features/settings/ui/settings_page.dart';
import '../core/icons.dart';

/// The destinations the shell can show. Which of them are visible, and in what
/// order, is [shellTabsProvider]: Groups needs Supabase, and without it the
/// original five tabs (Settings included) are kept exactly.
enum ShellTab { home, records, groups, loans, projects, settings }

final shellTabsProvider = Provider<List<ShellTab>>((ref) {
  final groups = ref.watch(supabaseEnabledProvider);
  return groups
      ? const [
          ShellTab.home,
          ShellTab.records,
          ShellTab.groups,
          ShellTab.loans,
          ShellTab.projects,
        ]
      : const [
          ShellTab.home,
          ShellTab.records,
          ShellTab.loans,
          ShellTab.projects,
          ShellTab.settings,
        ];
});

/// State for the bottom-nav: current tab + history stack of previously
/// visited tabs (most recent at the end; does NOT include `current`).
class ShellNavState {
  final int current;
  final List<int> history;
  const ShellNavState({this.current = 0, this.history = const []});
}

class ShellNavController extends Notifier<ShellNavState> {
  @override
  ShellNavState build() => const ShellNavState();

  void goTo(int index) {
    if (index == state.current) return;
    final newHistory = [...state.history]..remove(index);
    newHistory.add(state.current);
    state = ShellNavState(current: index, history: newHistory);
  }

  /// Switches to [tab]. A no-op when it is not in the bar (Settings once it
  /// has moved behind the avatar, Groups when Supabase is off).
  void goToTab(ShellTab tab) {
    final i = ref.read(shellTabsProvider).indexOf(tab);
    if (i >= 0) goTo(i);
  }

  /// Returns true if a previous tab was restored (back consumed).
  bool popTab() {
    if (state.history.isEmpty) return false;
    final newHistory = [...state.history];
    final prev = newHistory.removeLast();
    state = ShellNavState(current: prev, history: newHistory);
    return true;
  }
}

/// Height of the floating nav bar. Bottom padding on scroll views
/// ([AppSpacing.navClearance]) is sized against this.
const double _kNavBarHeight = 64;

final shellNavProvider =
    NotifierProvider<ShellNavController, ShellNavState>(
  ShellNavController.new,
);

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  bool _exitArmed = false;
  bool _wasOnline = false;
  bool _isSyncingFromProvider = false;
  Timer? _editBackupTimer;
  final PageController _pageController = PageController(initialPage: 0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Connectivity().checkConnectivity().then((results) {
      if (mounted) {
        _wasOnline = results.any((r) => r != ConnectivityResult.none);
      }
    });
    // Covers the "already silently signed in by the time the shell mounts" case.
    // The googleAuthProvider listener in build() covers the slower case where
    // silent sign-in finishes a moment later (which was the launch-race bug).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(backupRepoProvider).autoBackupIfDue();
      ref.read(groupSyncServiceProvider).syncAll(force: true);
    });
  }

  @override
  void dispose() {
    _editBackupTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    super.dispose();
  }

  /// Debounced automatic backup after data edits — waits for a quiet period so
  /// a burst of edits coalesces into one upload. Uses the same backup the
  /// manual button runs; only fires if enabled + signed in + online + due.
  void _scheduleEditBackup() {
    _editBackupTimer?.cancel();
    _editBackupTimer = Timer(const Duration(minutes: 2), () {
      if (!mounted) return;
      ref
          .read(backupRepoProvider)
          .autoBackupIfDue(minInterval: const Duration(minutes: 2));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(groupSyncServiceProvider).syncAll(force: true);
    }
    // Back up recent changes when the app goes to the background, with a
    // shorter throttle than the launch trigger so edits made during a session
    // aren't lost if the OS kills the app before the next launch.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      ref
          .read(backupRepoProvider)
          .autoBackupIfDue(minInterval: const Duration(minutes: 30));
    }
  }

  Future<void> _onCameOnline() async {
    ref.read(groupSyncServiceProvider).syncAll(force: true);
    final result = await ref.read(backupRepoProvider).autoBackupIfDue();
    if (!mounted || result == null) return;
    if (result.outcome == BackupOutcome.success) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Backed up to Drive ✓'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  static const _pageFor = <ShellTab, Widget>{
    ShellTab.home: HomePage(),
    ShellTab.records: RecordsListPage(),
    ShellTab.groups: GroupsPage(),
    ShellTab.loans: LoansPage(),
    ShellTab.projects: ProjectsPage(),
    ShellTab.settings: SettingsPage(),
  };

  static const _itemFor = <ShellTab, _NavItem>{
    ShellTab.home: _NavItem('Home', AppIcons.homeOff, AppIcons.home),
    ShellTab.records:
        _NavItem('Records', AppIcons.recordsOff, AppIcons.records),
    ShellTab.groups: _NavItem('Groups', AppIcons.groupsOff, AppIcons.groups),
    ShellTab.loans: _NavItem('Loans', AppIcons.loansOff, AppIcons.loans),
    ShellTab.projects:
        _NavItem('Projects', AppIcons.projectsOff, AppIcons.projects),
    ShellTab.settings:
        _NavItem('Settings', AppIcons.settingsOff, AppIcons.settings),
  };

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(shellNavProvider).current;
    final tabs = ref.watch(shellTabsProvider);

    ref.listen<AsyncValue<List<ConnectivityResult>>>(
      connectivityProvider,
      (_, next) {
        final isOnline =
            next.valueOrNull?.any((r) => r != ConnectivityResult.none) ?? false;
        if (!_wasOnline && isOnline) _onCameOnline();
        _wasOnline = isOnline;
      },
    );

    // Fix for the launch race: back up the moment silent sign-in lands (the
    // previous one-shot launch call ran while the account was still null).
    ref.listen<GoogleSignInAccount?>(googleAuthProvider, (prev, next) {
      if (prev == null && next != null) {
        ref.read(backupRepoProvider).autoBackupIfDue();
      }
    });

    // Group sync: signing in (or the session restoring after launch) syncs
    // right away; a freshly enqueued op drains immediately.
    ref.listen<AsyncValue<Object?>>(authSessionProvider, (prev, next) {
      if (prev?.valueOrNull == null && next.valueOrNull != null) {
        ref.read(groupSyncServiceProvider).syncAll(force: true);
      }
    });
    ref.listen<AsyncValue<int>>(pendingOpsCountProvider, (prev, next) {
      if ((next.valueOrNull ?? 0) > (prev?.valueOrNull ?? 0)) {
        ref.read(groupSyncServiceProvider).drain();
      }
    });

    // Automatic backup after any edit (debounced) — this is what makes it feel
    // "auto": add/edit/delete a record, loan, project or payment and it saves.
    ref.listen<AsyncValue<void>>(dataChangeProvider, (_, next) {
      if (next is AsyncData) _scheduleEditBackup();
    });

    // On tap: page slides AND pill animates — but independently so the pill
    // travels directly from source to target without lighting up intermediate tabs.
    ref.listen<ShellNavState>(shellNavProvider, (prev, next) {
      if (prev?.current == next.current) return;
      if (!_pageController.hasClients) return;
      final currentPage = _pageController.page?.round() ?? next.current;
      if (currentPage == next.current) return;
      _isSyncingFromProvider = true;
      _pageController
          .animateToPage(
            next.current,
            duration: AppMotion.page,
            curve: AppMotion.emphasized,
          )
          .whenComplete(() {
        if (mounted) _isSyncingFromProvider = false;
      });
    });

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        // A page with its scoped search field open collapses that first. This
        // shell owns the only PopScope — a nested one would fire both handlers
        // and close search *and* change tab on a single back press.
        final collapseSearch = ref.read(searchBackInterceptorProvider);
        if (collapseSearch != null) {
          collapseSearch();
          return;
        }
        final nav = ref.read(shellNavProvider.notifier);
        if (nav.popTab()) return;
        if (_exitArmed) {
          await SystemNavigator.pop();
          return;
        }
        _exitArmed = true;
        final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
        messenger
            .showSnackBar(const SnackBar(
              content: Text('Press back again to exit'),
              duration: Duration(seconds: 2),
            ))
            .closed
            .then((_) {
          if (mounted) _exitArmed = false;
        });
      },
      child: Scaffold(
        extendBody: true,
        // The floating nav bar would otherwise ride up above the keyboard when
        // a scoped search field is focused. Inner page Scaffolds still resize.
        resizeToAvoidBottomInset: false,
        body: PageView(
          controller: _pageController,
          physics: const ClampingScrollPhysics(),
          onPageChanged: (i) {
            if (_isSyncingFromProvider) return;
            ref.read(shellNavProvider.notifier).goTo(i);
          },
          children: [for (final t in tabs) _pageFor[t]!],
        ),
        bottomNavigationBar: _FloatingNavBar(
          items: [for (final t in tabs) _itemFor[t]!],
          index: index,
          pageController: _pageController,
          onTap: (i) => ref.read(shellNavProvider.notifier).goTo(i),
        ),
      ),
    );
  }
}

class _NavItem {
  final String label;
  final IconData icon;
  final IconData iconSelected;
  const _NavItem(this.label, this.icon, this.iconSelected);
}

// ── Floating nav bar ─────────────────────────────────────────────────────────

class _FloatingNavBar extends StatefulWidget {
  const _FloatingNavBar({
    required this.items,
    required this.index,
    required this.pageController,
    required this.onTap,
  });
  final List<_NavItem> items;
  final int index;
  final PageController pageController;
  final ValueChanged<int> onTap;

  @override
  State<_FloatingNavBar> createState() => _FloatingNavBarState();
}

class _FloatingNavBarState extends State<_FloatingNavBar>
    with SingleTickerProviderStateMixin {
  late AnimationController _pillCtrl;
  double _pillFrom = 0;
  double _pillTo = 0;
  // True while a tap-driven pill animation is running; false = follow finger.
  bool _tapAnimating = false;

  @override
  void initState() {
    super.initState();
    _pillFrom = widget.index.toDouble();
    _pillTo = widget.index.toDouble();
    _pillCtrl = AnimationController(
      vsync: this,
      duration: AppMotion.page,
    )..addListener(() {
        if (mounted) setState(() {});
      });
    widget.pageController.addListener(_onPageScroll);
  }

  @override
  void didUpdateWidget(_FloatingNavBar old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      // Tap navigation — slide pill directly from current position to target.
      _pillFrom = _effectivePage;
      _pillTo = widget.index.toDouble();
      _tapAnimating = true;
      _pillCtrl
        ..reset()
        ..forward().whenComplete(() {
          if (mounted) setState(() => _tapAnimating = false);
        });
    }
  }

  @override
  void dispose() {
    widget.pageController.removeListener(_onPageScroll);
    _pillCtrl.dispose();
    super.dispose();
  }

  void _onPageScroll() {
    // During swipe (not a tap-driven animation) rebuild so pill tracks finger.
    if (!_tapAnimating && mounted) setState(() {});
  }

  // Smooth position used by all pills.
  double get _effectivePage {
    if (_tapAnimating) {
      final t = AppMotion.emphasized.transform(_pillCtrl.value);
      return _pillFrom + (_pillTo - _pillFrom) * t;
    }
    return widget.pageController.hasClients
        ? (widget.pageController.page ?? widget.index.toDouble())
        : widget.index.toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final safePad = MediaQuery.of(context).padding.bottom;
    final p = context.palette;

    // The bar is LIGHTER than the page in dark mode, which is what makes the
    // blur read as frosted glass sitting above the content. The old
    // `Colors.black @85%` was darker than the page and read as a hole.
    final shadowColor = p.shadow;
    final noGlass = glassDisabled(context);

    final page = _effectivePage;
    double exp(int i) => (1.0 - (page - i).abs()).clamp(0.0, 1.0);

    const radius = BorderRadius.all(Radius.circular(100));

    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md + safePad),
      child: DecoratedBox(
        // Shadow lives outside the clip: a BoxShadow painted inside a
        // ClipRRect is clipped away entirely.
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: shadowColor,
              blurRadius: 24,
              spreadRadius: p.isDark ? 0 : 1,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: GlassSurface(
          borderRadius: radius,
          prominence: GlassProminence.bar,
          disabled: noGlass,
          child: SizedBox(
            height: _kNavBarHeight,
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.tight),
              child: Row(
              children: [
                  for (int i = 0; i < widget.items.length; i++)
                    _NavPill(
                      item: widget.items[i],
                      expansion: exp(i),
                      onTap: () {
                        AppHaptics.selection();
                        widget.onTap(i);
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Expands horizontally when selected to reveal the label.
class _NavPill extends StatelessWidget {
  const _NavPill({
    required this.item,
    required this.expansion,
    required this.onTap,
  });
  final _NavItem item;
  final double expansion; // 0 = inactive, 1 = fully selected
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final inactiveIconColor = p.labelSecondary;

    // Active icon + label are always the accent. The pill fills with a soft
    // accent wash in dark, and inverts to ink in light.
    final iconColor = Color.lerp(inactiveIconColor, p.accent, expansion)!;
    final labelColor = p.accent;
    final pillColor = Color.lerp(
      Colors.transparent,
      // Blended against the bar it actually sits on, not against a card.
      p.isDark ? p.accentSoftOn(p.bgRaised) : p.label,
      expansion,
    )!;
    final labelOpacity =
        AppMotion.exit.transform(((expansion - 0.35) / 0.65).clamp(0.0, 1.0));

    return Flexible(
      flex: (100 + (expansion * 110)).round(),
      fit: FlexFit.tight,
      child: Semantics(
        button: true,
        selected: expansion > 0.5,
        label: item.label,
        excludeSemantics: true,
        onTap: onTap,
        child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          decoration: BoxDecoration(
            color: pillColor,
            borderRadius: BorderRadius.circular(AppRadii.pill),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                expansion > 0.5 ? item.iconSelected : item.icon,
                color: iconColor,
                size: AppIconSize.md,
              ),
              ClipRect(
                child: Align(
                  widthFactor: expansion,
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: AppSpacing.sm),
                    child: Opacity(
                      opacity: labelOpacity,
                      child: Text(
                        item.label,
                        style: AppTextStyles.navLabel.copyWith(color: labelColor),
                        maxLines: 1,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
