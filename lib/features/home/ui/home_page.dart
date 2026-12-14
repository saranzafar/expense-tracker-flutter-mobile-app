import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../data/people.dart';
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import '../../account/data/account_providers.dart';
import '../../backup/data/google_auth.dart';
import '../../backup/ui/reconnect_drive_card.dart';
import '../../cat/ui/cat_perch.dart';
import '../../groups/data/group_providers.dart';
import '../../search/ui/global_search_page.dart';
import '../../search/ui/search_expand.dart';
import '../../notifications/ui/reminder_prompt_card.dart';
import '../../settings/ui/settings_page.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/monogram_avatar.dart';
import '../data/home_providers.dart';
import 'widgets/balance_hero.dart';
import 'widgets/home_tiles.dart';
import 'widgets/month_donut.dart';
import 'widgets/recent_activity.dart';
import 'widgets/up_next_section.dart';

/// "Good evening" by the local hour.
String greetingFor(DateTime now) {
  final h = now.hour;
  if (h >= 5 && h < 12) return 'Good morning';
  if (h >= 12 && h < 17) return 'Good afternoon';
  return 'Good evening';
}

/// Home: greeting, the available-balance hero, the 2×2 bento, Up next, this
/// month's donut and recent activity by day.
///
/// The page watches only the name and the clock; every section is its own
/// `ConsumerWidget` and subscribes only to what it renders, so a new record
/// rebuilds the sections that show it rather than the whole scroll view.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(displayNameProvider).trim();
    final greeting = greetingFor(ref.watch(clockProvider)());
    final title = name.isEmpty ? greeting : '$greeting, $name';

    Widget stagger(int i, Widget child) =>
        FadeIn(delay: AppMotion.staggerDelay(i), child: child);

    return LargeTitleScaffold(
      title: title,
      compactTitle: 'Home',
      showBack: false,
      subtitle: const _HeaderSubtitle(),
      actions: const [
        CatPerch.keepOut(child: _SearchButton()),
        CatPerch.keepOut(child: _AvatarButton()),
      ],
      onRefresh: () async {
        ref.invalidate(dashboardStatsProvider);
        ref.invalidate(recentRecordsProvider);
        ref.invalidate(peopleLedgerProvider);
        ref.invalidate(weekCashFlowProvider);
        await ref.read(dashboardStatsProvider.future);
      },
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          sliver: SliverList.list(
            children: [
              stagger(0, const BalanceHero()),
              const SizedBox(height: AppSpacing.md),
              stagger(1, const HomeTiles()),
              const ReconnectDriveCard(),
              const ReminderPromptCard(),
              stagger(2, const UpNextSection()),
              stagger(3, const MonthDonutSection()),
              stagger(4, const RecentActivitySection()),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Fri 5 Dec · ✓ All synced". The sync half appears only when Groups is on
/// and someone is signed in; it is ink-secondary, never green.
class _HeaderSubtitle extends ConsumerWidget {
  const _HeaderSubtitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final now = ref.watch(clockProvider)();
    final sync = _syncText(ref);
    final style = AppTextStyles.rowDetail.copyWith(color: p.labelSecondary);
    return Text(
      sync == null ? formatDayHeader(now) : '${formatDayHeader(now)} · $sync',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }

  static String? _syncText(WidgetRef ref) {
    if (!ref.watch(supabaseEnabledProvider) || !ref.watch(isSignedInProvider)) {
      return null;
    }
    final conn = ref.watch(connectivityProvider).valueOrNull;
    final offline = conn != null &&
        conn.every((c) => c == ConnectivityResult.none);
    final pending = ref.watch(pendingOpsCountProvider).valueOrNull ?? 0;
    final failed =
        ref.watch(failedOpsProvider.select((f) => f.valueOrNull?.length ?? 0));
    if (offline) return pending == 0 ? 'Offline' : 'Offline · $pending queued';
    if (failed > 0) return 'Sync problem';
    if (pending > 0) return 'Syncing $pending';
    return '✓ All synced';
  }
}

/// Search: grows the full-screen search out of this button's rect.
class _SearchButton extends StatefulWidget {
  const _SearchButton();

  @override
  State<_SearchButton> createState() => _SearchButtonState();
}

class _SearchButtonState extends State<_SearchButton> {
  final _key = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(
      key: _key,
      child: CircleIconButton(
        icon: AppIcons.search,
        tooltip: 'Search',
        onPressed: () {
          final origin = globalRectOf(_key);
          if (origin == null) return;
          Navigator.of(context).push(SearchExpandRoute<void>(
            origin: origin,
            builder: (_) => const GlobalSearchPage(),
          ));
        },
      ),
    );
  }
}

/// The avatar: Settings lives behind it (it holds Account and Backup too).
class _AvatarButton extends ConsumerWidget {
  const _AvatarButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(displayNameProvider).trim();
    // Same fallback as the Settings profile card: no display name → the
    // signed-in account's email initial, and only then '?'.
    String? email;
    if (name.isEmpty) {
      final user = ref.watch(supabaseEnabledProvider)
          ? ref.watch(authSessionProvider).valueOrNull?.user
          : null;
      email = user?.email ?? ref.watch(googleAuthProvider)?.email;
    }
    return CircleIconButton(
      tooltip: 'Settings and account',
      onPressed: () {
        AppHaptics.light();
        AppRoute.push<void>(context, const SettingsPage());
      },
      child: MonogramAvatar(
        name: name.isNotEmpty
            ? name
            : (email != null && email.isNotEmpty ? email : '?'),
        size: CircleIconButton.visualSize,
        semanticLabel: '',
      ),
    );
  }
}
