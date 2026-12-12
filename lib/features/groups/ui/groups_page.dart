import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/hero.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/swipe_action_row.dart';
import '../../../data/database.dart';
import '../../../data/filter_providers.dart';
import '../../../data/filters.dart';
import '../../../data/settings_repo.dart';
import '../../account/data/account_providers.dart';
import '../../account/ui/sign_in_sheet.dart';
import '../../money/ui/money_common.dart' show maskedMoney;
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped_section.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/loading.dart';
import '../../shared/money.dart';
import '../../shared/monogram_avatar.dart';
import '../data/group_providers.dart';
import 'create_group_sheet.dart';
import 'group_detail_page.dart';
import 'group_ledger.dart';
import 'group_widgets.dart';
import 'groups_filters.dart';
import 'join_group_sheet.dart';
import 'settle_up_sheet.dart';

/// Create → invite ticket (inside the drawer) → the new group's screen.
Future<void> openCreateGroup(BuildContext context) async {
  final id = await showCreateGroupSheet(context);
  if (id != null && context.mounted) {
    AppRoute.push<void>(context, GroupDetailPage(groupId: id));
  }
}

Future<void> openJoinGroup(BuildContext context) async {
  final id = await showJoinGroupSheet(context);
  if (id != null && context.mounted) {
    AppRoute.push<void>(context, GroupDetailPage(groupId: id));
  }
}

/// The Groups tab.
class GroupsPage extends ConsumerStatefulWidget {
  const GroupsPage({super.key});

  @override
  ConsumerState<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends ConsumerState<GroupsPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final signedIn = ref.watch(isSignedInProvider);

    return LargeTitleScaffold(
      title: 'Groups',
      showBack: false,
      onRefresh: signedIn
          ? () => ref.read(groupSyncServiceProvider).syncAll(force: true)
          : null,
      actions: [
        if (signedIn) ...[
          CircleIconButton(
            icon: AppIcons.qrCode,
            tooltip: 'Join with a code',
            onPressed: () {
              AppHaptics.light();
              openJoinGroup(context);
            },
          ),
          CircleIconButton(
            icon: AppIcons.add,
            tooltip: 'Create a group',
            onPressed: () {
              AppHaptics.light();
              openCreateGroup(context);
            },
          ),
        ],
      ],
      // Signed out, cached groups stay readable (Home's Groups tile links
      // here); only an empty cache gets the sign-in wall.
      slivers: [_SignedInBody(signedIn: signedIn)],
    );
  }
}

/// A sliver: hero, then "Needs attention" and "Settled" sections.
class _SignedInBody extends ConsumerWidget {
  const _SignedInBody({required this.signedIn});

  final bool signedIn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(groupsProvider);
    final positions = ref.watch(groupPositionsProvider).valueOrNull ?? const {};
    final appCode = ref.watch(currencyProvider.select((c) => c.code));
    final filter = ref.watch(groupsFilterProvider);

    return groups.when(
      skipLoadingOnReload: true,
      loading: () => const SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        sliver: SliverToBoxAdapter(
          child: DelayedVisible(child: SkeletonRows(rows: 4)),
        ),
      ),
      error: (_, _) => SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyState(
          icon: AppIcons.errorOutline,
          title: 'Couldn’t load your groups',
          message: 'Something went wrong reading them on this phone.',
          actionLabel: 'Retry',
          onAction: () => ref.invalidate(groupsProvider),
        ),
      ),
      data: (list) {
        if (list.isEmpty && !signedIn) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: AppIcons.groups,
              title: 'Split expenses with friends',
              message:
                  'Sign in to make a group, share a code and keep everyone’s balances in step.',
              actionLabel: 'Sign in',
              onAction: () => showSignInSheet(context),
            ),
          );
        }
        if (list.isEmpty) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyState(
              icon: AppIcons.groups,
              title: 'No groups yet',
              message:
                  'Create one and invite people with a code, or join a friend’s group.',
              actionLabel: 'Create a group',
              onAction: () => openCreateGroup(context),
              secondaryLabel: 'Join with a code',
              onSecondary: () => openJoinGroup(context),
            ),
          );
        }
        // The hero stays on every group (it is your overall position); the
        // rows below follow the filter.
        final shown = applyGroupsFilter(list, positions, filter);
        final attention = [
          for (final g in shown)
            if ((positions[g.id] ?? 0) != 0) g,
        ];
        final settled = [
          for (final g in shown)
            if ((positions[g.id] ?? 0) == 0) g,
        ];
        Widget row(GroupRow g, int i) => FadeIn(
          key: ValueKey(g.id),
          delay: AppMotion.staggerDelay(i),
          child: _GroupListRow(
            group: g,
            net: positions[g.id] ?? 0,
            inAppCurrency: g.currency.toUpperCase() == appCode.toUpperCase(),
          ),
        );

        return HeroScope(
          name: kGroupsHeroScope,
          child: SliverMainAxisGroup(
            slivers: [
              if (!signedIn)
                SliverToBoxAdapter(
                  child: GroupedSection(
                    margin: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    ),
                    children: [
                      AppListRow(
                        leading: const CategoryGlyph(icon: AppIcons.groups),
                        title: 'Sign in to sync',
                        detail:
                            'Showing what this phone last saw. Nothing syncs until you sign in.',
                        showChevron: true,
                        onTap: () => showSignInSheet(context),
                      ),
                    ],
                  ),
                ),
              const SliverToBoxAdapter(child: GroupsFilterBar()),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    0,
                    AppSpacing.lg,
                    AppSpacing.xl,
                  ),
                  child: _AcrossHero(
                    groups: list,
                    positions: positions,
                    appCode: appCode,
                  ),
                ),
              ),
              if (filter.isActive)
                SliverToBoxAdapter(
                  key: const ValueKey('groups-filter-summary'),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.xl,
                      0,
                      AppSpacing.xl,
                      AppSpacing.md,
                    ),
                    child: Text(
                      'Showing ${shown.length} of ${list.length} groups',
                      style: AppTextStyles.rowDetail.copyWith(
                        color: context.palette.labelSecondary,
                      ),
                    ),
                  ),
                ),
              if (shown.isEmpty)
                SliverToBoxAdapter(
                  child: EmptyState(
                    icon: AppIcons.noFilterMatch,
                    title: 'No groups match these filters',
                    actionLabel: 'Clear filters',
                    onAction: () =>
                        ref.read(groupsFilterProvider.notifier).state =
                            GroupsFilter.none,
                    compact: true,
                  ),
                ),
              // Eager sections: a person has a handful of groups, and the
              // card's clip is what keeps a swiped row inside its corners.
              if (attention.isNotEmpty)
                SliverToBoxAdapter(
                  child: GroupedSection(
                    header: 'Needs attention',
                    dividerIndent: _kRowIndent,
                    children: [
                      for (var i = 0; i < attention.length; i++)
                        row(attention[i], i),
                    ],
                  ),
                ),
              if (settled.isNotEmpty) ...[
                if (attention.isNotEmpty)
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSpacing.xl),
                  ),
                SliverToBoxAdapter(
                  child: GroupedSection(
                    header: 'Settled',
                    dividerIndent: _kRowIndent,
                    children: [
                      for (var i = 0; i < settled.length; i++)
                        row(settled[i], attention.length + i),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Row padding + the 44dp avatar + the gap: hairlines start under the text.
const double _kRowIndent = AppSpacing.md + _kAvatar + AppSpacing.md;
const double _kAvatar = 44;

/// "Across 3 groups": owed to you / you owe, the sync chip, and a footer
/// naming the other-currency groups left out (no FX conversion).
class _AcrossHero extends ConsumerWidget {
  const _AcrossHero({
    required this.groups,
    required this.positions,
    required this.appCode,
  });

  final List<GroupRow> groups;
  final Map<String, int> positions;
  final String appCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final hidden = ref.watch(balanceHiddenProvider);
    var owed = 0, owe = 0;
    final foreign = <String>{};
    for (final g in groups) {
      if (g.currency.toUpperCase() != appCode.toUpperCase()) {
        foreign.add(g.currency.toUpperCase());
        continue;
      }
      final n = positions[g.id] ?? 0;
      if (n > 0) owed += n;
      if (n < 0) owe -= n;
    }
    final cur = currencyByCode(appCode);
    final net = owed - owe;
    final footer = [
      if (net == 0)
        'All square'
      else
        'Net ${net > 0 ? '+' : '−'}${maskedMoney(net, cur, hidden)}',
      if (foreign.isNotEmpty) 'not counting ${foreign.join(', ')} groups',
    ].join(' · ');

    Widget figure(String label, int minor, Color color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
          ),
          const SizedBox(height: AppSpacing.xxs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: AppRollingMoney(
              minor: minor,
              currency: cur,
              // A pair, not the one hero number: smaller than heroMoney so
              // two figures side by side keep a clear gap.
              style: AppTextStyles.headlineLg,
              color: minor == 0 ? p.label : color,
              semanticsPrefix: label,
            ),
          ),
        ],
      ),
    );

    return Container(
      decoration: groupCard(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Across ${groups.length} ${groups.length == 1 ? 'group' : 'groups'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.sectionHeader.copyWith(
                          color: p.labelSecondary,
                        ),
                      ),
                    ),
                    const GroupSyncChip(),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    figure('Owed to you', owed, p.positive),
                    const SizedBox(width: AppSpacing.lg),
                    figure('You owe', owe, p.negative),
                  ],
                ),
              ],
            ),
          ),
          const GroupedDivider(indent: 0),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Text(
              footer,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Monogram, name, last activity, member balance bar, and my net.
/// Swipe right to settle up.
class _GroupListRow extends ConsumerWidget {
  const _GroupListRow({
    required this.group,
    required this.net,
    required this.inAppCurrency,
  });

  final GroupRow group;
  final int net;
  final bool inAppCurrency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final cur = currencyByCode(group.currency);
    final membersList =
        ref.watch(groupMembersProvider(group.id)).valueOrNull ??
        const <GroupMemberRow>[];
    final members = {for (final m in membersList) m.id: m};
    final me = group.myMemberId;
    final nets =
        ref.watch(
          groupBalancesProvider(group.id).select((b) => b.valueOrNull?.net),
        ) ??
        const <String, int>{};
    final latest = ref
        .watch(groupExpensesProvider(GroupExpensesQuery(group.id, limit: 1)))
        .valueOrNull
        ?.firstOrNull;
    final queued = ref.watch(
      queuedGroupIdsProvider.select(
        (s) => s.valueOrNull?.contains(group.id) ?? false,
      ),
    );

    final String detail;
    if (!inAppCurrency) {
      detail = '${group.currency} · kept out of your balance';
    } else if (latest != null) {
      final who = nameOf(latest.createdByMemberId, members, me: me);
      final what = (latest.description?.trim().isNotEmpty ?? false)
          ? latest.description!.trim()
          : 'an expense';
      detail = '$who added $what · ${timeAgo(latest.updatedAt)}';
    } else {
      detail =
          '${membersList.where((m) => m.leftAt == null).length} members · no expenses yet';
    }

    final trailing = net == 0
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.check, size: AppIconSize.md, color: p.label),
              Text(
                'settled',
                style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
              ),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              AppMoneyText(
                minor: net.abs(),
                currency: cur,
                tone: net > 0 ? MoneyTone.positive : MoneyTone.negative,
              ),
              Text(
                net > 0 ? 'owed to you' : 'you owe',
                style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
              ),
            ],
          );

    final hidden = ref.watch(balanceHiddenProvider);
    final spokenNet = net == 0
        ? 'settled'
        : net > 0
        ? 'you’re owed ${maskedMoney(net, cur, hidden)}'
        : 'you owe ${maskedMoney(net, cur, hidden)}';

    final content = Semantics(
      button: true,
      label: '${group.name}, $spokenNet. $detail',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          AppHaptics.light();
          AppRoute.push<void>(context, GroupDetailPage(groupId: group.id));
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.md,
          ),
          child: Row(
            children: [
              MaybeHero(
                tag: HeroTags.group(HeroScope.maybeOf(context), group.id),
                child: MonogramAvatar(
                  name: group.name,
                  size: _kAvatar,
                  semanticLabel: '',
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.rowTitle.copyWith(color: p.label),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Row(
                      children: [
                        if (queued) ...[
                          Icon(
                            AppIcons.sync,
                            size: AppIconSize.xs,
                            color: p.labelSecondary,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                        Expanded(
                          child: Text(
                            detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.rowDetail.copyWith(
                              color: p.labelSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    MemberBalanceBar(
                      nets: [
                        for (final m in membersList)
                          if (m.leftAt == null) nets[m.id] ?? 0,
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              trailing,
            ],
          ),
        ),
      ),
    );

    // No swipe-to-settle in another account's cached group (read-only).
    if (net == 0 || !ref.watch(canWriteGroupProvider(group.id))) {
      return content;
    }
    return SwipeActionRow(
      startAction: SwipeAction(
        icon: AppIcons.swap,
        label: 'Settle up',
        collapsesRow: false,
        onCommit: () => showSettleUpDrawer(context, groupId: group.id),
      ),
      child: ColoredBox(color: p.card, child: content),
    );
  }
}
