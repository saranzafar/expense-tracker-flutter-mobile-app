import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/glass.dart';
import '../core/haptics.dart';
import '../core/icons.dart';
import '../core/motion.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../data/features.dart';
import '../data/providers.dart';
import '../data/recycle_bin.dart';
import '../data/settings_repo.dart';
import '../features/account/data/account_providers.dart';
import '../features/backup/data/backup_repo.dart';
import '../features/backup/data/google_auth.dart';
import '../features/cat/ui/cat_layer.dart';
import '../features/cat/ui/cat_perch.dart' show CatScrollGate;
import '../features/groups/data/group_providers.dart';
import '../features/groups/ui/groups_page.dart';
import '../features/home/ui/home_page.dart';
import '../features/money/data/money_section.dart';
import '../features/notifications/data/notification_providers.dart';
import '../features/notifications/data/notification_route.dart';
import '../features/money/ui/money_page.dart';
import '../features/groups/ui/settle_up_sheet.dart';
import '../features/records/ui/add_record_sheet.dart';
import '../features/records/ui/records_list_page.dart';
import '../features/diagnostics/data/diagnostics_providers.dart';
import '../features/search/data/search_providers.dart';
import '../features/shared/island/island.dart';

/// Where the shell can take you.
///
/// The dock shows [home], [records] (labelled Activity), [groups] and [money].
/// [loans] and [projects] are not tabs any more: they are the two halves of
/// Money, kept as destinations so deep links (` goToTab(ShellTab.loans) `)
/// land on the right half. Settings left the dock for the avatar on Home.
enum ShellTab { home, records, groups, money, loans, projects }

/// The dock's tabs, in order. Groups needs Supabase; without it the dock is
/// Home · Activity · (+) · Money.
///
/// Settings → Features removes tabs: Groups when it is off (or has no
/// Supabase), Money when both Loans and Projects are off.
final shellTabsProvider = Provider<List<ShellTab>>((ref) {
  final f = ref.watch(featureAvailabilityProvider);
  return [
    ShellTab.home,
    ShellTab.records,
    if (f.groups) ShellTab.groups,
    if (f.money) ShellTab.money,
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
  ShellNavState build() {
    // The tab list changes at runtime (a feature toggle). Indices are into
    // that list, so keep the user on the same tab, or Home when theirs is gone,
    // and drop history entries that no longer exist.
    ref.listen<List<ShellTab>>(shellTabsProvider, (prev, next) {
      if (prev == null || listEquals(prev, next)) return;
      int? remap(int i) {
        if (i < 0 || i >= prev.length) return null;
        final at = next.indexOf(prev[i]);
        return at < 0 ? null : at;
      }

      final history = <int>[];
      for (final h in state.history) {
        final m = remap(h);
        if (m != null && !history.contains(m)) history.add(m);
      }
      final current = remap(state.current) ?? 0;
      history.remove(current);
      state = ShellNavState(current: current, history: history);
    });
    return const ShellNavState();
  }

  void goTo(int index) {
    if (index == state.current) return;
    final newHistory = [...state.history]..remove(index);
    newHistory.add(state.current);
    state = ShellNavState(current: index, history: newHistory);
  }

  /// Switches to [tab]. Loans and Projects open Money on that half. A no-op
  /// when the tab is not in the dock (Groups when Supabase is off).
  void goToTab(ShellTab tab) {
    switch (tab) {
      case ShellTab.loans:
        // Loans hidden: "open Money" lands on the half that is left.
        final f = ref.read(featureAvailabilityProvider);
        if (!f.loans && !f.projects) return;
        ref
            .read(moneySectionProvider.notifier)
            .select(f.loans ? MoneySection.loans : MoneySection.projects);
        tab = ShellTab.money;
      case ShellTab.projects:
        final f = ref.read(featureAvailabilityProvider);
        if (!f.loans && !f.projects) return;
        ref
            .read(moneySectionProvider.notifier)
            .select(f.projects ? MoneySection.projects : MoneySection.loans);
        tab = ShellTab.money;
      default:
        break;
    }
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

final shellNavProvider = NotifierProvider<ShellNavController, ShellNavState>(
  ShellNavController.new,
);

/// The current tab was tapped again. [serial] makes two taps on the same tab
/// two distinct events.
@immutable
class ShellReselect {
  const ShellReselect(this.tab, this.serial);
  final ShellTab tab;
  final int serial;
}

class ShellReselectController extends Notifier<ShellReselect?> {
  int _serial = 0;
  @override
  ShellReselect? build() => null;
  void fire(ShellTab tab) => state = ShellReselect(tab, ++_serial);
}

/// Scroll-to-top hook. Every tab page sits under its own
/// [PrimaryScrollController], so a vertical scroll view with no controller of
/// its own goes to the top on re-tap with no work. A page that owns its
/// controller (Activity's paginated list) listens here instead:
///
/// ```dart
/// ref.listen(shellReselectProvider, (_, e) {
///   if (e?.tab == ShellTab.records) _scroll.animateTo(0, …);
/// });
/// ```
final shellReselectProvider =
    NotifierProvider<ShellReselectController, ShellReselect?>(
  ShellReselectController.new,
);

/// Groups with a non-zero balance for me: the ink badge on the Groups tab.
/// Every currency counts; a balance is a balance whatever it is in.
final shellGroupsBadgeCountProvider = Provider<int>((ref) {
  if (!ref.watch(featuresProvider.select((f) => f.groups))) return 0;
  final groups = ref.watch(groupsProvider).valueOrNull ?? const [];
  final pos = ref.watch(groupPositionsProvider).valueOrNull ?? const {};
  return groups.where((g) => (pos[g.id] ?? 0) != 0).length;
});

/// Which optional rows the "+" tray shows (brief §5): Split needs a signed-in
/// account and a group in the app currency (the mirror is single-currency);
/// Settle needs a signed-in account and any group.
final addTrayOptionsProvider = Provider<({bool split, bool settle})>((ref) {
  final features = ref.watch(featureAvailabilityProvider);
  final signedIn = features.groups && ref.watch(isSignedInProvider);
  if (!signedIn) return (split: false, settle: false);
  // Only groups this account is a member of: after an account switch the
  // previous account's cached groups stay on the phone, read-only.
  final writable = ref.watch(writableGroupIdsProvider).valueOrNull ?? const {};
  final groups = [
    for (final g
        in ref.watch(groupsProvider).valueOrNull ?? const <GroupRow>[])
      if (writable.contains(g.id)) g,
  ];
  final code = ref.watch(currencyProvider.select((c) => c.code)).toUpperCase();
  return (
    split: features.split && groups.any((g) => g.currency.toUpperCase() == code),
    settle: groups.isNotEmpty,
  );
});

/// What the "+" tray offers.
enum AddAction { expense, income, split, settle }

/// How a reported sync run ended, as the island shows it.
enum SyncOutcome { synced, problem, offline, stopped }

/// The island's verdict on a sync run. [left] is this account's ops still
/// queued; [failedBefore] / [failedAfter] its parked (refused) ops at the
/// start and end of the run. A refusal parks an op, which takes it out of
/// [left], so "nothing left" alone would call a fully refused run "Synced".
@visibleForTesting
SyncOutcome syncOutcome({
  required int left,
  required int failedBefore,
  required int failedAfter,
  required bool online,
}) {
  if (failedAfter > failedBefore) return SyncOutcome.problem;
  if (left == 0) return SyncOutcome.synced;
  return online ? SyncOutcome.stopped : SyncOutcome.offline;
}

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  bool _exitArmed = false;
  Timer? _exitTimer;
  bool _wasOnline = false;

  /// Null until the first connectivity check lands: treated as online, so the
  /// launch sync still shows its status.
  bool? _online;
  int _syncsInFlight = 0;

  /// This account's parked ops when the current reported sync began, so the
  /// end of the run can tell a fresh refusal from an old one.
  int _failedBefore = 0;
  bool _trayOpen = false;
  Timer? _editBackupTimer;

  /// Tabs built so far. A tab is built the first time it is shown and then
  /// kept, like the old PageView's keep-alive pages.
  final Set<ShellTab> _visited = {};
  final Map<ShellTab, ScrollController> _scrollers = {};

  IslandController get _island => ref.read(islandProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Connectivity().checkConnectivity().then((results) {
      if (!mounted) return;
      final online = results.any((r) => r != ConnectivityResult.none);
      _wasOnline = online;
      _online = online;
      if (!online) _showOfflineIfQueued();
    });
    // Covers the "already silently signed in by the time the shell mounts" case.
    // The googleAuthProvider listener in build() covers the slower case where
    // silent sign-in finishes a moment later (which was the launch-race bug).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(backupRepoProvider).autoBackupIfDue();
      _sync(force: true);
      _purgeBin();
      ref.read(diagnosticsServiceProvider)?.sync();
    });
  }

  /// Drops recycle-bin entries past retention (launch and resume).
  void _purgeBin() {
    purgeBinNow(ref).catchError((Object e) => debugPrint('[bin] purge: $e'));
  }

  @override
  void dispose() {
    _editBackupTimer?.cancel();
    _exitTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    for (final c in _scrollers.values) {
      c.dispose();
    }
    super.dispose();
  }

  // ── Sync, reported on the island ──────────────────────────────────────────

  /// Ops this account can send right now. Other accounts' ops and parked ops
  /// are never sent, so they are not "syncing".
  Future<int> _queued() async {
    final user = ref.read(currentUserIdProvider);
    if (user == null) return 0;
    return (await ref.read(databaseProvider).sendableOpsFor(user)).length;
  }

  /// This account's parked ops: the server refused them for good
  /// (`lastError` set), so they never count as queued again.
  Future<int> _failed() async {
    final user = ref.read(currentUserIdProvider);
    if (user == null) return 0;
    final failed = await ref.read(databaseProvider).watchFailedOps().first;
    return failed.where((o) => o.userId == user).length;
  }

  /// [GroupSyncService.syncAll] (or just a drain when [pull] is false) with
  /// the island showing "Syncing n" while queued ops go out, then "Synced",
  /// or "Problem" if the server refused any of them. A pull with nothing
  /// queued is silent: the island reports the outbox, not background
  /// refreshes.
  Future<void> _sync({bool force = false, bool pull = true}) async {
    final svc = ref.read(groupSyncServiceProvider);
    if (!svc.enabled) return;
    final queued = await _queued();
    if (!mounted) return;
    final report = queued > 0 && _online != false;
    if (report) {
      _syncsInFlight++;
      _island.setSyncing(queued);
      // Measured before this run sends anything; a run that joins one
      // already in flight keeps that run's baseline.
      if (_syncsInFlight == 1) _failedBefore = await _failed();
    }
    try {
      if (pull) {
        await svc.syncAll(force: force);
      } else {
        await svc.drain(force: force);
      }
    } finally {
      if (report) {
        _syncsInFlight--;
        if (mounted && _syncsInFlight == 0) await _settleStatus();
      }
    }
  }

  Future<void> _settleStatus() async {
    final left = await _queued();
    final failed = await _failed();
    if (!mounted) return;
    switch (syncOutcome(
      left: left,
      failedBefore: _failedBefore,
      failedAfter: failed,
      online: _online != false,
    )) {
      case SyncOutcome.problem:
        _island.setProblem(failed);
      case SyncOutcome.synced:
        _island.setSynced();
      case SyncOutcome.offline:
        _island.setOffline(left);
      case SyncOutcome.stopped:
        // Stopped on a transient failure; it retries on the next trigger.
        _island.clearStatus();
    }
  }

  Future<void> _showOfflineIfQueued() async {
    final n = await _queued();
    if (!mounted || _online != false) return;
    if (n > 0) {
      _island.setOffline(n);
    } else {
      _island.setOnline();
    }
  }

  // ── Backup ────────────────────────────────────────────────────────────────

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
      _sync(force: true);
      // The window is rolling, so every open pushes it forward a day.
      ref.read(reminderCoordinatorProvider).reschedule();
      _purgeBin();
      ref.read(diagnosticsServiceProvider)?.sync();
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
    _sync(force: true);
    ref.read(diagnosticsServiceProvider)?.flush();
    final result = await ref.read(backupRepoProvider).autoBackupIfDue();
    if (!mounted || result == null) return;
    if (result.outcome == BackupOutcome.success) {
      _island.showInfo(AppIcons.cloudDone, 'Backed up to Drive');
    }
  }

  // ── Tabs ──────────────────────────────────────────────────────────────────

  static Widget _pageFor(ShellTab tab) => switch (tab) {
        ShellTab.home => const CatScrollGate(child: HomePage()),
        ShellTab.records => const RecordsListPage(),
        ShellTab.groups => const GroupsPage(),
        ShellTab.money ||
        ShellTab.loans ||
        ShellTab.projects =>
          const MoneyPage(),
      };

  static const _itemFor = <ShellTab, DockItem>{
    ShellTab.home: DockItem('Home', AppIcons.homeOff, AppIcons.home),
    ShellTab.records:
        DockItem('Activity', AppIcons.activityOff, AppIcons.activity),
    ShellTab.groups: DockItem('Groups', AppIcons.groupsOff, AppIcons.groups),
    ShellTab.money: DockItem('Money', AppIcons.moneyTabOff, AppIcons.moneyTab),
  };

  ScrollController _scrollerFor(ShellTab tab) =>
      _scrollers.putIfAbsent(tab, ScrollController.new);

  void _onDockTap(List<ShellTab> tabs, int i) {
    final nav = ref.read(shellNavProvider);
    if (_trayOpen) setState(() => _trayOpen = false);
    if (i != nav.current) {
      ref.read(shellNavProvider.notifier).goTo(i);
      return;
    }
    // Re-tap: back to the top.
    final tab = tabs[i];
    final c = _scrollers[tab];
    if (c != null && c.hasClients) {
      c.animateTo(
        0,
        duration: AppMotion.resolve(context, AppMotion.slow),
        curve: AppMotion.enter,
      );
    }
    ref.read(shellReselectProvider.notifier).fire(tab);
  }

  // ── "+" tray ──────────────────────────────────────────────────────────────

  void _toggleTray() {
    AppHaptics.light();
    setState(() => _trayOpen = !_trayOpen);
  }

  Future<void> _onAdd(AddAction action) async {
    setState(() => _trayOpen = false);
    switch (action) {
      case AddAction.expense:
        await openAddRecordSheet(context, initialType: RecordType.expense);
      case AddAction.income:
        await openAddRecordSheet(context, initialType: RecordType.income);
      case AddAction.split:
        // Opens the keypad step with the split already on; the form picks
        // the last-used group in the app currency.
        await openAddRecordSheet(context, startWithSplit: true);
      case AddAction.settle:
        // Asks "Which group?" first when there is more than one.
        await showSettleUpDrawer(context);
    }
  }

  /// A notification action or widget button asked for something. Consumed
  /// once; read with `watch` in build because on a cold start the request
  /// lands before this shell is mounted.
  void _consumeRoute() {
    if (!mounted) return;
    final route = ref.read(pendingNotificationRouteProvider);
    if (route == null) return;
    ref.read(pendingNotificationRouteProvider.notifier).state = null;
    switch (route) {
      case NotificationRoute.addExpense:
        openAddRecordSheet(context, initialType: RecordType.expense);
      case NotificationRoute.addIncome:
        openAddRecordSheet(context, initialType: RecordType.income);
      case NotificationRoute.loans:
        // A stale notification must not open a feature that is switched off.
        if (!ref.read(featureAvailabilityProvider).loans) return;
        ref.read(shellNavProvider.notifier).goToTab(ShellTab.loans);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Keeps reminders and the balance widget current (see the provider).
    ref.watch(reminderAutoSyncProvider);
    if (ref.watch(pendingNotificationRouteProvider) != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _consumeRoute());
    }
    final tabs = ref.watch(shellTabsProvider);
    final index = ref.watch(shellNavProvider).current.clamp(0, tabs.length - 1);
    final current = tabs[index];
    _visited.add(current);
    final badge = ref.watch(shellGroupsBadgeCountProvider);
    final trayOptions = ref.watch(addTrayOptionsProvider);

    ref.listen<AsyncValue<List<ConnectivityResult>>>(
      connectivityProvider,
      (_, next) {
        final isOnline =
            next.valueOrNull?.any((r) => r != ConnectivityResult.none) ?? false;
        _online = isOnline;
        if (!_wasOnline && isOnline) {
          _island.setOnline();
          _onCameOnline();
        }
        if (_wasOnline && !isOnline) _showOfflineIfQueued();
        _wasOnline = isOnline;
      },
    );

    // Fix for the launch race: back up the moment silent sign-in lands (the
    // previous one-shot launch call ran while the account was still null).
    ref.listen<GoogleLink?>(googleAuthProvider, (prev, next) {
      if (prev == null && next != null) {
        ref.read(backupRepoProvider).autoBackupIfDue();
      }
    });

    // Group sync: signing in, the session restoring after launch, or
    // switching accounts (session A straight to B, never through null) syncs
    // right away; a freshly enqueued op drains immediately.
    ref.listen<String?>(currentUserIdProvider, (prev, next) {
      if (next != null && next != prev) _sync(force: true);
    });
    ref.listen<AsyncValue<int>>(pendingOpsCountProvider, (prev, next) {
      if ((next.valueOrNull ?? 0) > (prev?.valueOrNull ?? 0)) {
        _sync(pull: false);
      }
      // Offline, the pill counts what is waiting.
      if (_online == false) _showOfflineIfQueued();
    });

    // Leaving a tab leaves its page alive offstage. Anything it held open
    // goes with it: the keyboard (focus survives Offstage) and a scoped
    // search, whose back interceptor would otherwise eat the next back press
    // on another tab.
    ref.listen<int>(shellNavProvider.select((s) => s.current), (prev, next) {
      if (prev == next) return;
      FocusManager.instance.primaryFocus?.unfocus();
      ref.read(searchBackInterceptorProvider)?.call();
      ref.read(searchBackInterceptorProvider.notifier).state = null;
    });

    // Automatic backup after any edit (debounced) — this is what makes it feel
    // "auto": add/edit/delete a record, loan, project or payment and it saves.
    ref.listen<AsyncValue<void>>(dataChangeProvider, (_, next) {
      if (next is AsyncData) _scheduleEditBackup();
    });

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_trayOpen) {
          setState(() => _trayOpen = false);
          return;
        }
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
        _island.showNeutral(AppIcons.back, 'Press back again to exit');
        _exitTimer?.cancel();
        _exitTimer = Timer(IslandState.infoHold, () {
          if (mounted) _exitArmed = false;
        });
      },
      child: Scaffold(
        extendBody: true,
        // The floating nav bar would otherwise ride up above the keyboard when
        // a scoped search field is focused. Inner page Scaffolds still resize.
        resizeToAvoidBottomInset: false,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // No swiping between tabs: it fought row swipe actions and the
            // chart scrub. Tabs cross-fade instead (brief §7.24).
            for (final t in tabs)
              if (_visited.contains(t))
                _TabLayer(
                  key: ValueKey(t),
                  active: t == current,
                  covered: _trayOpen,
                  child: PrimaryScrollController(
                    controller: _scrollerFor(t),
                    child: _pageFor(t),
                  ),
                ),
            // The cat sits above the tabs and below the tray, sheets and island.
            CatLayer(
              active: current == ShellTab.home,
              bottomReserved: kDockHeight +
                  AppSpacing.md +
                  MediaQuery.paddingOf(context).bottom +
                  AppSpacing.sm,
            ),
            AddTray(
              open: _trayOpen,
              showSplit: trayOptions.split,
              showSettle: trayOptions.settle,
              onDismiss: () => setState(() => _trayOpen = false),
              onSelected: _onAdd,
            ),
          ],
        ),
        bottomNavigationBar: ShellDock(
          items: [for (final t in tabs) _itemFor[t]!],
          index: index,
          badges: {
            for (var i = 0; i < tabs.length; i++)
              if (tabs[i] == ShellTab.groups && badge > 0) i: badge,
          },
          trayOpen: _trayOpen,
          onTap: (i) => _onDockTap(tabs, i),
          onPlus: _toggleTray,
        ),
      ),
    );
  }
}

/// One tab page in the shell's stack: fades in when it becomes current, fades
/// out and then goes offstage (no paint, no tickers, no semantics) when not.
class _TabLayer extends StatefulWidget {
  const _TabLayer({
    super.key,
    required this.active,
    required this.child,
    this.covered = false,
  });
  final bool active;

  /// The "+" tray is open over this tab: hidden from screen readers so the
  /// tray's actions are what TalkBack finds, without rebuilding the page.
  final bool covered;
  final Widget child;

  @override
  State<_TabLayer> createState() => _TabLayerState();
}

class _TabLayerState extends State<_TabLayer> {
  /// False once a deactivated tab has finished fading out.
  late bool _onstage = widget.active;

  @override
  void didUpdateWidget(covariant _TabLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active) _onstage = true;
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.active;
    return AnimatedOpacity(
      opacity: active ? 1 : 0,
      duration: AppMotion.resolve(
          context, active ? AppMotion.fast : AppMotion.instant),
      curve: active ? AppMotion.enter : AppMotion.exit,
      onEnd: () {
        if (!widget.active && _onstage) setState(() => _onstage = false);
      },
      child: Offstage(
        offstage: !active && !_onstage,
        child: TickerMode(
          enabled: active,
          child: IgnorePointer(
            ignoring: !active,
            child: ExcludeSemantics(
              excluding: !active || widget.covered,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Dock ─────────────────────────────────────────────────────────────────────

/// Height of the floating dock. Bottom padding on scroll views
/// ([AppSpacing.navClearance]) is sized against this.
const double kDockHeight = 64;

/// Diameter of the lime "+".
const double _kPlusSize = 52;

/// Badge diameter (a count of one or two digits).
const double _kBadgeSize = 16;

/// A dock tab: label plus its unselected (outline) and selected (filled) glyph.
@immutable
class DockItem {
  final String label;
  final IconData icon;
  final IconData iconSelected;
  const DockItem(this.label, this.icon, this.iconSelected);
}

/// The frosted floating dock: tabs either side of the brand "+".
///
/// Selected is ink with the filled glyph, which overshoots to 1.08 once;
/// unselected is labelSecondary with the outline glyph. [badges] maps a tab
/// index to a count drawn as an ink dot (never red: it is not an error).
class ShellDock extends StatelessWidget {
  const ShellDock({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
    required this.onPlus,
    this.badges = const {},
    this.trayOpen = false,
  });

  final List<DockItem> items;
  final int index;
  final Map<int, int> badges;
  final bool trayOpen;
  final ValueChanged<int> onTap;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) {
    final safePad = MediaQuery.paddingOf(context).bottom;
    final p = context.palette;
    const radius = BorderRadius.all(Radius.circular(AppRadii.pill));
    // The "+" sits in the middle; with an odd count the extra tab goes left.
    final split = (items.length + 1) ~/ 2;

    Widget tab(int i) => Expanded(
          child: _DockTab(
            item: items[i],
            selected: i == index,
            badge: badges[i] ?? 0,
            onTap: () {
              AppHaptics.selection();
              onTap(i);
            },
          ),
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(
          AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md + safePad),
      // Its own layer: the blur repaints when content scrolls behind it, not
      // when the page rebuilds.
      child: RepaintBoundary(
        child: DecoratedBox(
          // Shadow lives outside the clip: a BoxShadow painted inside a
          // ClipRRect is clipped away entirely.
          // The palette's one soft shadow (light only). The old 24px blur
          // with spread and a 6px drop read as a second pill under the dock.
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: p.softShadow,
          ),
          child: GlassSurface(
            borderRadius: radius,
            prominence: GlassProminence.bar,
            disabled: glassDisabled(context),
            child: SizedBox(
              height: kDockHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: Row(
                  children: [
                    for (var i = 0; i < split; i++) tab(i),
                    _PlusButton(open: trayOpen, onTap: onPlus),
                    for (var i = split; i < items.length; i++) tab(i),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockTab extends StatelessWidget {
  const _DockTab({
    required this.item,
    required this.selected,
    required this.badge,
    required this.onTap,
  });
  final DockItem item;
  final bool selected;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = selected ? p.label : p.labelSecondary;
    final label =
        badge > 0 ? '${item.label}, $badge with a balance' : item.label;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                _DockIcon(
                  icon: selected ? item.iconSelected : item.icon,
                  color: color,
                  selected: selected,
                ),
                if (badge > 0)
                  Positioned(
                    top: -AppSpacing.xs,
                    right: -AppSpacing.sm,
                    child: _Badge(count: badge),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              item.label,
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
              style: AppTextStyles.navLabel.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      constraints:
          const BoxConstraints(minWidth: _kBadgeSize, minHeight: _kBadgeSize),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: p.label,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        // A ring in the card colour lifts the dot off the glyph.
        border: Border.all(color: p.card, width: 1.5),
      ),
      child: Text(
        count > 9 ? '9+' : '$count',
        style: AppTextStyles.navLabel.copyWith(color: p.onLabel),
        textScaler: TextScaler.noScaling,
      ),
    );
  }
}

/// The tab glyph. Becoming selected swaps outline → filled and overshoots to
/// 1.08 before settling; reduced motion just swaps.
class _DockIcon extends StatefulWidget {
  const _DockIcon({
    required this.icon,
    required this.color,
    required this.selected,
  });
  final IconData icon;
  final Color color;
  final bool selected;

  static const double overshoot = 1.08;

  @override
  State<_DockIcon> createState() => _DockIconState();
}

class _DockIconState extends State<_DockIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl =
      AnimationController(vsync: this, duration: AppMotion.med);
  static final Animatable<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(begin: 1.0, end: _DockIcon.overshoot)
          .chain(CurveTween(curve: AppMotion.enter)),
      weight: 40,
    ),
    TweenSequenceItem(
      tween: Tween(begin: _DockIcon.overshoot, end: 1.0)
          .chain(CurveTween(curve: AppMotion.emphasized)),
      weight: 60,
    ),
  ]);

  @override
  void didUpdateWidget(covariant _DockIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected &&
        !oldWidget.selected &&
        !AppMotion.reduced(context)) {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _ctrl.drive(_scale),
      child: Icon(widget.icon, color: widget.color, size: AppIconSize.lg),
    );
  }
}

/// The brand-lime "+". Turns 45° into a "×" while the tray is open.
class _PlusButton extends StatelessWidget {
  const _PlusButton({required this.open, required this.onTap});
  final bool open;
  final VoidCallback onTap;

  static final SpringCurve _spring = SpringCurve.of(AppSprings.sheet);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final reduced = AppMotion.reduced(context);
    return Semantics(
      button: true,
      expanded: open,
      label: open ? 'Close add menu' : 'Add',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: SizedBox.square(
            dimension: _kPlusSize,
            child: DecoratedBox(
              decoration: BoxDecoration(color: p.brand, shape: BoxShape.circle),
              child: AnimatedRotation(
                turns: open ? 0.125 : 0,
                duration: reduced ? AppMotion.reducedFade : _spring.settle,
                curve: reduced ? Curves.linear : _spring,
                child: Icon(AppIcons.add,
                    color: p.onBrand, size: AppIconSize.lg),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── "+" tray ─────────────────────────────────────────────────────────────────

/// The tray the "+" raises: a scrim and up to four actions above the dock.
///
/// Items rise on the sheet spring with a 30ms stagger and leave together on
/// the faster exit curve. Expense and Income are always there; Split and
/// Settle only when [showSplit] / [showSettle] say so (see
/// [addTrayOptionsProvider]).
class AddTray extends StatefulWidget {
  const AddTray({
    super.key,
    required this.open,
    required this.onDismiss,
    required this.onSelected,
    this.showSplit = false,
    this.showSettle = false,
  });

  final bool open;
  final bool showSplit;
  final bool showSettle;
  final VoidCallback onDismiss;
  final ValueChanged<AddAction> onSelected;

  @override
  State<AddTray> createState() => _AddTrayState();
}

class _AddTrayState extends State<AddTray>
    with SingleTickerProviderStateMixin {
  static final SpringCurve _spring = SpringCurve.of(AppSprings.sheet);
  static const int _maxItems = 4;

  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: _spring.settle + AppMotion.stagger * (_maxItems - 1),
    reverseDuration: AppMotion.exitDuration,
    value: widget.open ? 1 : 0,
  );

  @override
  void didUpdateWidget(covariant AddTray oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.open == oldWidget.open) return;
    if (AppMotion.reduced(context)) {
      widget.open
          ? _ctrl.animateTo(1, duration: AppMotion.reducedFade)
          : _ctrl.animateBack(0, duration: AppMotion.reducedFade);
    } else {
      widget.open ? _ctrl.forward() : _ctrl.reverse();
    }
  }

  @override
  void dispose() {
    for (final a in _itemAnims) {
      a.dispose();
    }
    _ctrl.dispose();
    super.dispose();
  }

  /// Item [i]'s progress: starts [i] stagger steps in, runs one spring.
  /// Built once: each CurvedAnimation adds a status listener to [_ctrl] that
  /// only dispose() removes, and this tray lives as long as the shell.
  late final List<CurvedAnimation> _itemAnims = [
    for (var i = 0; i < _maxItems; i++) _buildItemAnim(i),
  ];

  CurvedAnimation _buildItemAnim(int i) {
    final total = _ctrl.duration!.inMicroseconds;
    final start = (AppMotion.stagger * i).inMicroseconds / total;
    final end = start + _spring.settle.inMicroseconds / total;
    return CurvedAnimation(
      parent: _ctrl,
      curve: Interval(start, end.clamp(0.0, 1.0), curve: _spring),
      reverseCurve: AppMotion.exit,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final actions = [
      (AddAction.expense, 'Expense', AppIcons.expense),
      (AddAction.income, 'Income', AppIcons.income),
      if (widget.showSplit) (AddAction.split, 'Split', AppIcons.split),
      if (widget.showSettle) (AddAction.settle, 'Settle', AppIcons.swap),
    ];
    final bottom = MediaQuery.paddingOf(context).bottom +
        AppSpacing.md +
        kDockHeight +
        AppSpacing.md;

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) => _ctrl.value == 0 && !widget.open
          ? const SizedBox.shrink()
          : child!,
      // Its own named route scope, like FamilyDrawer: TalkBack announces
      // "Add menu" and moves into it. The shell hides the tab page underneath
      // from semantics while the tray is open (_TabLayer.covered).
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: 'Add menu',
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Scrim: under the dock (the Scaffold paints the dock above its
            // body), so the "+" stays bright to close the tray.
            FadeTransition(
              opacity: _ctrl.drive(CurveTween(curve: AppMotion.enter)),
              child: Semantics(
                // Read after the actions: the first thing found in the menu
                // should be something to add, not the way out.
                sortKey: const OrdinalSortKey(1),
                label: 'Close add menu',
                button: true,
                child: GestureDetector(
                  onTap: widget.onDismiss,
                  behavior: HitTestBehavior.opaque,
                  child: ColoredBox(color: p.scrim),
                ),
              ),
            ),
            Positioned(
              left: AppSpacing.lg,
              right: AppSpacing.lg,
              bottom: bottom,
              child: Semantics(
                sortKey: const OrdinalSortKey(0),
                explicitChildNodes: true,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < actions.length; i++)
                      Expanded(
                        child: _TrayItem(
                          animation: _itemAnims[i],
                          label: actions[i].$2,
                          icon: actions[i].$3,
                          onTap: () => widget.onSelected(actions[i].$1),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Size of a tray action's glyph circle.
const double _kTrayGlyph = 44;

class _TrayItem extends StatelessWidget {
  const _TrayItem({
    required this.animation,
    required this.label,
    required this.icon,
    required this.onTap,
  });
  final Animation<double> animation;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  /// How far below its resting place an item starts.
  static const double rise = 24;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final t = animation.value;
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - t) * rise),
            child: child,
          ),
        );
      },
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            // A raised tile holds both glyph and label: text straight on the
            // scrim would sit on whatever the page is, and in light mode that
            // is a mid grey no label colour can read on.
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: p.raised,
                borderRadius: BorderRadius.circular(AppRadii.tile),
                border: Border.all(color: p.hairline, width: 0.5),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs, vertical: AppSpacing.md),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: _kTrayGlyph,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                            color: p.fill, shape: BoxShape.circle),
                        child:
                            Icon(icon, color: p.label, size: AppIconSize.lg),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.navLabel.copyWith(color: p.label),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
