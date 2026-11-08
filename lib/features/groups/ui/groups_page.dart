import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/glass.dart';
import '../../../core/haptics.dart';
import '../../../core/hero.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../account/data/account_providers.dart';
import '../../account/ui/sign_in_sheet.dart';
import '../../shared/empty_state.dart';
import '../../shared/loading.dart';
import '../data/group_providers.dart';
import 'create_group_sheet.dart';
import 'group_detail_page.dart';
import 'group_widgets.dart';
import 'invite_page.dart';
import 'join_group_sheet.dart';

Future<void> openCreateGroup(BuildContext context) async {
  final id = await showCreateGroupSheet(context);
  if (id != null && context.mounted) {
    // Detail underneath, invite on top: back from the code lands on the group.
    final nav = Navigator.of(context);
    nav.push(AppRoute.page<void>(GroupDetailPage(groupId: id)));
    nav.push(AppRoute.page<void>(InvitePage(groupId: id)));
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
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        disabled: glassDisabled(context),
        appBar: AppBar(
          title: const Text('Groups'),
          actions: [if (signedIn) const _SyncIndicator()],
        ),
      ),
      body: signedIn
          ? _SignedInBody(topInset: top)
          : Padding(
              padding: EdgeInsets.only(top: top),
              child: EmptyState(
                icon: AppIcons.groups,
                title: 'Split expenses with friends',
                message:
                    'Sign in to make a group, share a code and keep everyone’s balances in step.',
                actionLabel: 'Sign in',
                onAction: () => showSignInSheet(context),
              ),
            ),
    );
  }
}

class _SignedInBody extends ConsumerWidget {
  const _SignedInBody({required this.topInset});
  final double topInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(groupsProvider);

    return RefreshIndicator(
      color: context.palette.accent,
      edgeOffset: topInset,
      onRefresh: () => ref.read(groupSyncServiceProvider).syncAll(force: true),
      child: groups.when(
        loading: () => ListView(
          padding: EdgeInsets.fromLTRB(
              AppSpacing.xl, topInset + AppSpacing.sm, AppSpacing.xl, 0),
          children: const [DelayedVisible(child: SkeletonRows(rows: 4))],
        ),
        error: (e, _) => ListView(
          padding: EdgeInsets.fromLTRB(
              AppSpacing.xl, topInset + AppSpacing.sm, AppSpacing.xl, 0),
          children: [Text('$e')],
        ),
        data: (list) {
          if (list.isEmpty) {
            return Padding(
              padding: EdgeInsets.only(top: topInset),
              child: EmptyState(
                icon: AppIcons.groups,
                title: 'No groups yet',
                message:
                    'Create one and invite people with a code, or join a friend’s group.',
                actionLabel: 'Create a group',
                onAction: () => openCreateGroup(context),
                secondaryLabel: 'Join with a code',
                onSecondary: () => openJoinGroup(context),
              ).scrollable(context),
            );
          }
          return HeroScope(
            name: kGroupsHeroScope,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(AppSpacing.xl,
                  topInset + AppSpacing.sm, AppSpacing.xl, AppSpacing.navClearance),
              children: [
                const _FailedOpsBanner(),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: context.palette.accent,
                          foregroundColor: context.palette.onAccent,
                          minimumSize: const Size(0, AppSpacing.tapTarget),
                        ),
                        onPressed: () {
                          AppHaptics.light();
                          openCreateGroup(context);
                        },
                        icon: const Icon(AppIcons.groupAdd),
                        label: const Text('Create'),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, AppSpacing.tapTarget),
                        ),
                        onPressed: () {
                          AppHaptics.light();
                          openJoinGroup(context);
                        },
                        icon: const Icon(AppIcons.qrCode),
                        label: const Text('Join'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                for (var i = 0; i < list.length; i++)
                  FadeIn(
                    key: ValueKey(list[i].id),
                    delay: AppMotion.staggerDelay(i),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: GroupTile(group: list[i]),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A dot + word while the outbox has anything waiting.
class _SyncIndicator extends ConsumerWidget {
  const _SyncIndicator();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending =
        ref.watch(pendingOpsCountProvider.select((c) => c.valueOrNull ?? 0));
    if (pending == 0) return const SizedBox.shrink();
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(right: AppSpacing.lg),
      child: Semantics(
        label: 'Syncing $pending change${pending == 1 ? '' : 's'}',
        excludeSemantics: true,
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration:
                  BoxDecoration(color: p.accent, shape: BoxShape.circle),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text('Syncing',
                style: AppTextStyles.caption.copyWith(color: p.labelSecondary)),
          ],
        ),
      ),
    );
  }
}

/// Shown when the server permanently rejected something we queued.
class _FailedOpsBanner extends ConsumerWidget {
  const _FailedOpsBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = ref.watch(failedOpsProvider).valueOrNull ?? const [];
    if (failed.isEmpty) return const SizedBox.shrink();
    final p = context.palette;
    final blocked = failed.any((o) => (o.lastError ?? '').contains('PT409'));
    final text = blocked
        ? 'Couldn’t leave: settle your balance first.'
        : '${failed.length} change${failed.length == 1 ? '' : 's'} couldn’t sync.';

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Container(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.xs, AppSpacing.xs, AppSpacing.xs),
        decoration: BoxDecoration(
          color: p.bgCard,
          borderRadius: BorderRadius.circular(AppRadii.inner),
          border: Border.all(color: p.dangerContent),
        ),
        child: Row(
          children: [
            Icon(AppIcons.syncProblem,
                size: AppIconSize.md, color: p.dangerContent),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(text,
                  style: AppTextStyles.small.copyWith(color: p.label)),
            ),
            TextButton(
              style: TextButton.styleFrom(
                  minimumSize: const Size(0, AppSpacing.tapTarget)),
              onPressed: () async {
                AppHaptics.light();
                await ref.read(databaseProvider).retryFailedOps();
                await ref.read(groupSyncServiceProvider).syncAll(force: true);
              },
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class GroupTile extends ConsumerWidget {
  const GroupTile({super.key, required this.group});

  final GroupRow group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final names = [
      for (final m in ref.watch(groupMembersProvider(group.id)).valueOrNull ??
          const <GroupMemberRow>[])
        if (m.leftAt == null) m.displayName,
    ];
    final net = ref.watch(groupPositionsProvider
        .select((v) => v.valueOrNull?[group.id]));
    final synced = group.joinCode != null;
    final heroTag = HeroTags.group(HeroScope.maybeOf(context), group.id);

    return PressScale(
      scale: AppMotion.pressRow,
      onTap: () {
        AppHaptics.light();
        AppRoute.push<void>(context, GroupDetailPage(groupId: group.id));
      },
      child: Semantics(
        button: true,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: p.bgCard,
            borderRadius: BorderRadius.circular(AppRadii.card),
            border: Border.all(color: p.separator),
          ),
          child: Row(
            children: [
              MaybeHero(tag: heroTag, child: GroupAvatar(name: group.name)),
              const SizedBox(width: AppSpacing.cozy),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(group.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.body.copyWith(
                            color: p.label, fontWeight: FontWeight.w600)),
                    const SizedBox(height: AppSpacing.xs),
                    PositionLine(
                      net: synced || net != null ? (net ?? 0) : null,
                      currency: currencyByCode(group.currency),
                    ),
                    if (names.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      AvatarStack(names: names),
                    ],
                  ],
                ),
              ),
              Icon(AppIcons.chevron, color: p.placeholder),
            ],
          ),
        ),
      ),
    );
  }
}
