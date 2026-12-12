import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/balances.dart';
import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/glass.dart';
import '../../../core/haptics.dart';
import '../../../core/hero.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/sliding_segment.dart';
import '../../../core/widgets/tap_target.dart';
import '../../../data/database.dart';
import '../../../data/settings_repo.dart';
import '../../account/data/account_providers.dart';
import '../../records/ui/record_form_page.dart';
import '../../money/ui/money_common.dart' show maskedMoney;
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped_section.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/loading.dart';
import '../../shared/money.dart';
import '../../shared/monogram_avatar.dart';
import '../../shared/section_header.dart';
import '../../shared/segment_line.dart';
import '../data/group_feed_filter.dart';
import '../data/group_providers.dart';
import 'balances_tab.dart';
import 'expense_drawer.dart';
import 'group_feed_filters.dart';
import 'group_ledger.dart';
import 'group_widgets.dart';
import 'invite_page.dart';
import 'members_tab.dart';
import 'settle_up_sheet.dart';

enum GroupTab { activity, balances, members }

/// How far the page scrolls before the group's name fades into the bar:
/// about where the hero's own name line has passed under it.
const double _kCompactTitleAt = 72;

/// Diameter of the hero's monogram and the member strip's avatars.
const double _kHeroAvatar = 44;

/// Opens the add drawer in group mode, preset to [groupId].
void openAddGroupExpense(BuildContext context, String groupId) {
  AppHaptics.light();
  openRecordForm(context, type: RecordType.expense, presetGroupId: groupId);
}

/// Whether "Add expense" can land in [group]. The form only splits with
/// groups in the app currency, and only when the signed-in account is a
/// member (after an account switch the previous account's groups stay
/// cached but read-only); anything else would silently save into another
/// group, as a personal expense, or queue an op the server rejects.
bool _canAddExpense(WidgetRef ref, GroupRow? group) {
  if (group == null) return false;
  final appCode = ref.watch(currencyProvider.select((c) => c.code));
  final signedIn =
      ref.watch(supabaseEnabledProvider) && ref.watch(isSignedInProvider);
  return signedIn &&
      ref.watch(canWriteGroupProvider(group.id)) &&
      group.currency == appCode;
}

/// Joins a formatted amount into one unbreakable run ("Rs 4,700" never wraps
/// between the symbol and the digits).
String _nb(String s) => s.replaceAll(' ', '\u00A0');

/// The hint shown where a read-only group's actions would be.
String _readOnlyHint(bool signedIn) => signedIn
    ? 'Read only. This group belongs to another account on this phone; '
          'switch back to it to make changes.'
    : 'Sign in to settle up or add expenses.';

class GroupDetailPage extends ConsumerStatefulWidget {
  const GroupDetailPage({super.key, required this.groupId});

  final String groupId;

  @override
  ConsumerState<GroupDetailPage> createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends ConsumerState<GroupDetailPage> {
  GroupTab _tab = GroupTab.activity;
  int _limit = GroupExpensesQuery.pageSize;

  /// The activity feed's filters. Its member is set by tapping an avatar in
  /// the hero or from the Filters drawer; the rest only from the drawer.
  GroupFeedFilter _feed = GroupFeedFilter.none;
  String? get _filter => _feed.memberId;

  /// Drives only the compact title's opacity; the page never rebuilds on
  /// scroll.
  final _compact = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _compact.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0) _compact.value = n.metrics.pixels > _kCompactTitleAt;
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.groupId;
    final p = context.palette;
    // Keeps the realtime channel open while this page is on screen.
    ref.watch(groupRealtimeProvider(id));
    final groupAsync = ref.watch(groupByIdProvider(id));
    final group = groupAsync.valueOrNull;
    final canAdd = _canAddExpense(ref, group);
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;

    final bar = AppBar(
      automaticallyImplyLeading: false,
      leadingWidth: _kBackWidth,
      leading: const _BackToGroups(),
      centerTitle: true,
      title: ExcludeSemantics(
        child: ValueListenableBuilder<bool>(
          valueListenable: _compact,
          builder: (context, show, child) => AnimatedOpacity(
            opacity: show ? 1 : 0,
            duration: AppMotion.fast,
            child: child,
          ),
          child: Text(
            group?.name ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.rowTitle.copyWith(color: p.label),
          ),
        ),
      ),
      actions: [
        if (group != null) ...[
          CircleIconButton(
            icon: AppIcons.personAdd,
            tooltip: 'Invite people',
            onPressed: () => showInviteDrawer(context, groupId: id),
          ),
          if (canAdd)
            CircleIconButton(
              icon: AppIcons.add,
              tooltip: 'Add expense',
              onPressed: () => openAddGroupExpense(context, id),
            ),
        ],
        const SizedBox(width: AppSpacing.sm),
      ],
    );

    final Widget body;
    if (groupAsync.isLoading && group == null) {
      body = Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.xl,
          top + AppSpacing.lg,
          AppSpacing.xl,
          0,
        ),
        child: const DelayedVisible(child: SkeletonRows(rows: 5)),
      );
    } else if (groupAsync.hasError && group == null) {
      body = Padding(
        padding: EdgeInsets.only(top: top),
        child: EmptyState(
          icon: AppIcons.errorOutline,
          title: 'Couldn’t open this group',
          message: 'Something went wrong reading it on this phone.',
          actionLabel: 'Retry',
          onAction: () => ref.invalidate(groupByIdProvider(id)),
        ),
      );
    } else if (group == null) {
      body = Padding(
        padding: EdgeInsets.only(top: top),
        child: const EmptyState(
          icon: AppIcons.groups,
          title: 'Group not found',
          message: 'It may have been deleted, or you left it.',
        ),
      );
    } else {
      body = HeroScope(
        name: kGroupsHeroScope,
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  top + AppSpacing.sm,
                  AppSpacing.lg,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: _Hero(
                    group: group,
                    filter: _filter,
                    onFilter: (m) => setState(() {
                      _feed = _feed.copyWith(
                        memberId: _feed.memberId == m ? null : m,
                      );
                      _tab = GroupTab.activity;
                    }),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                sliver: SliverToBoxAdapter(
                  child: SlidingSegment<GroupTab>(
                    options: const [
                      SegmentOption(GroupTab.activity, 'Activity'),
                      SegmentOption(GroupTab.balances, 'Balances'),
                      SegmentOption(GroupTab.members, 'Members'),
                    ],
                    selected: _tab,
                    onChanged: (t) => setState(() => _tab = t),
                  ),
                ),
              ),
              if (_tab == GroupTab.activity)
                SliverToBoxAdapter(
                  child: GroupFeedFilterBar(
                    groupId: id,
                    filter: _feed,
                    onChanged: (f) => setState(() => _feed = f),
                  ),
                ),
              SliverToBoxAdapter(
                child: DirectionalSwitcher(
                  index: _tab.index,
                  child: KeyedSubtree(
                    key: ValueKey(_tab),
                    child: switch (_tab) {
                      GroupTab.activity => ActivityView(
                        groupId: id,
                        currency: currencyByCode(group.currency),
                        filter: _filter,
                        feed: _feed.copyWith(memberId: null),
                        limit: _limit,
                        onClearFilter: () => setState(
                          () => _feed = _feed.copyWith(memberId: null),
                        ),
                        onClearFeed: () =>
                            setState(() => _feed = GroupFeedFilter.none),
                        onMore: () => setState(
                          () => _limit += GroupExpensesQuery.pageSize,
                        ),
                      ),
                      GroupTab.balances => BalancesView(groupId: id),
                      GroupTab.members => MembersView(groupId: id),
                    },
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height:
                      AppSpacing.xxxl + MediaQuery.paddingOf(context).bottom,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: p.canvas,
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(disabled: glassDisabled(context), appBar: bar),
      body: RefreshIndicator(
        edgeOffset: top,
        color: p.label,
        backgroundColor: p.raised,
        onRefresh: () =>
            ref.read(groupSyncServiceProvider).syncAll(force: true),
        child: body,
      ),
    );
  }

  static const double _kBackWidth = 112;
}

/// "‹ Groups".
class _BackToGroups extends StatelessWidget {
  const _BackToGroups();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return TapTarget(
      label: 'Back to Groups',
      alignment: AlignmentDirectional.centerStart,
      onTap: () => Navigator.maybePop(context),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: AppSpacing.md),
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(AppIcons.back, size: AppIconSize.md, color: p.label),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text(
                  'Groups',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.rowTitle.copyWith(
                    color: p.label,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Monogram, name, "4 members · PKR · you own it", sync chip; my net as the
/// one hero number; spent / paid / share; the member strip; Settle up and
/// Remind.
class _Hero extends ConsumerWidget {
  const _Hero({
    required this.group,
    required this.filter,
    required this.onFilter,
  });

  final GroupRow group;
  final String? filter;
  final ValueChanged<String> onFilter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final cur = currencyByCode(group.currency);
    final hidden = ref.watch(balanceHiddenProvider);
    final me = ref.watch(myMemberIdProvider(group.id)).valueOrNull;
    final balances = ref.watch(groupBalancesProvider(group.id)).valueOrNull;
    final ledger =
        ref.watch(groupLedgerProvider(group.id)).valueOrNull ??
        GroupLedger.empty;
    final all =
        ref.watch(groupMembersProvider(group.id)).valueOrNull ??
        const <GroupMemberRow>[];
    final members = {for (final m in all) m.id: m};
    final canWrite = ref.watch(canWriteGroupProvider(group.id));
    final signedIn =
        ref.watch(supabaseEnabledProvider) && ref.watch(isSignedInProvider);
    final active = [
      for (final m in all)
        if (m.leftAt == null) m,
    ]..sort((a, b) => a.id == me ? -1 : (b.id == me ? 1 : 0));
    final net = balances?.net[me] ?? 0;
    final owner = members[me]?.role == 'owner';
    final owers = [
      for (final Transfer t in balances?.transfers ?? const [])
        if (me != null && t.to == me) t,
    ];

    final label = net > 0
        ? 'You’re owed'
        : net < 0
        ? 'You owe'
        : 'You’re all square';

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: groupCard(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MaybeHero(
                tag: HeroTags.group(HeroScope.maybeOf(context), group.id),
                child: MonogramAvatar(
                  name: group.name,
                  size: _kHeroAvatar,
                  semanticLabel: '',
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        group.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.title.copyWith(color: p.label),
                      ),
                    ),
                    Text(
                      [
                        '${active.length} ${active.length == 1 ? 'member' : 'members'}',
                        group.currency,
                        if (owner) 'you own it',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.rowDetail.copyWith(
                        color: p.labelSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              const GroupSyncChip(),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            label,
            style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: AppRollingMoney(
              minor: net.abs(),
              currency: cur,
              color: net > 0
                  ? p.positive
                  : net < 0
                  ? p.negative
                  : p.label,
              semanticsPrefix: label,
            ),
          ),
          // The rolling number sits tight on its line box, so the subline
          // needs a real gap or it reads as part of the figure.
          const SizedBox(height: AppSpacing.sm),
          SegmentLine(
            key: const ValueKey('group-hero-subline'),
            segments: [
              TextSpan(
                text:
                    'Spent\u00A0${_nb(maskedMoney(ledger.spent, cur, hidden))}',
              ),
              TextSpan(
                text:
                    'you\u00A0paid\u00A0${_nb(maskedMoney(ledger.paidBy(me), cur, hidden))}',
              ),
              TextSpan(
                text:
                    'your\u00A0share\u00A0${_nb(maskedMoney(ledger.shareOf(me), cur, hidden))}',
              ),
            ],
            style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
          ),
          if (active.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.lg),
            _MemberStrip(
              count: active.length,
              itemBuilder: (i, width) {
                final m = active[i];
                return _MemberChip(
                  width: width,
                  name: nameOf(m.id, members, me: me),
                  monogram: m.displayName,
                  net: balances?.net[m.id] ?? 0,
                  currency: cur,
                  selected: filter == m.id,
                  onTap: () {
                    AppHaptics.selection();
                    onFilter(m.id);
                  },
                );
              },
            ),
          ],
          if (!canWrite) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              _readOnlyHint(signedIn),
              style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              if (canWrite) ...[
                Expanded(
                  child: InkButton(
                    label: 'Settle up',
                    onPressed: () {
                      AppHaptics.light();
                      showSettleUpDrawer(context, groupId: group.id);
                    },
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
              ],
              Expanded(
                child: owers.isEmpty
                    ? FillButton(
                        label: 'Invite',
                        onPressed: () =>
                            showInviteDrawer(context, groupId: group.id),
                      )
                    : FillButton(
                        label: 'Remind ${owers.length}',
                        onPressed: () => remindPeople(
                          context,
                          ref,
                          groupName: group.name,
                          lines: [
                            for (final t in owers)
                              '${nameOf(t.from, members, me: me)}: '
                                  '${formatMoney(t.amountMinor, cur)}',
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Width of one member cell before text scaling.
const double _kMemberCell = _kHeroAvatar + AppSpacing.xxl;

/// The hero's member cells. Up to four share the row's width (cells grow with
/// the text scale instead of a fixed 88dp that clips a scaled-up amount);
/// more than fit scroll, each cell widened with the text scale.
class _MemberStrip extends StatelessWidget {
  const _MemberStrip({required this.count, required this.itemBuilder});

  final int count;
  final Widget Function(int index, double width) itemBuilder;

  static const _fitted = 4;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final scaled = MediaQuery.textScalerOf(context).scale(_kMemberCell);
        final share = count == 0 ? scaled : c.maxWidth / count;
        if (count <= _fitted && share >= _kMemberCell) {
          // The natural (scaled) width when it fits, else an even share.
          final w = share < scaled ? share : scaled;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (var i = 0; i < count; i++) itemBuilder(i, w)],
          );
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (var i = 0; i < count; i++) itemBuilder(i, scaled)],
          ),
        );
      },
    );
  }
}

/// Avatar, first name and net under it. Tap narrows the feed to them.
class _MemberChip extends ConsumerWidget {
  const _MemberChip({
    required this.width,
    required this.name,
    required this.monogram,
    required this.net,
    required this.currency,
    required this.selected,
    required this.onTap,
  });

  final double width;
  final String name;
  final String monogram;
  final int net;
  final CurrencyOption currency;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final hidden = ref.watch(balanceHiddenProvider);
    final first = name.trim().split(RegExp(r'\s+')).first;
    final amount = net == 0
        ? 'settled'
        : '${net > 0 ? '+' : '−'}${maskedMoney(net, currency, hidden)}';
    return Semantics(
      button: true,
      selected: selected,
      label:
          '$name, ${net == 0
              ? 'settled'
              : net > 0
              ? 'is owed ${maskedMoney(net, currency, hidden)}'
              : 'owes ${maskedMoney(net, currency, hidden)}'}. '
          '${selected ? 'Showing only their activity' : 'Show only their activity'}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Padding(
            // Keeps a gutter between neighbouring amounts.
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xxs,
              AppSpacing.xs,
              AppSpacing.xxs,
              0,
            ),
            child: Column(
              children: [
                MonogramAvatar(
                  name: monogram,
                  size: _kHeroAvatar,
                  selected: selected,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    color: p.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                // A money figure is never cut: it shrinks to fit the cell.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    amount,
                    maxLines: 1,
                    softWrap: false,
                    style: AppTextStyles.caption.copyWith(
                      color: p.labelSecondary,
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

/// An item in the feed: an expense or a settlement, on one timeline.
sealed class _FeedItem {
  DateTime get at;
}

class _ExpenseItem extends _FeedItem {
  _ExpenseItem(this.e);
  final GroupExpenseRow e;
  @override
  DateTime get at => e.occurredAt;
}

class _SettlementItem extends _FeedItem {
  _SettlementItem(this.s);
  final SettlementRow s;
  @override
  DateTime get at => s.occurredAt;
}

/// The Activity tab: expenses and settlements grouped by day, each day its
/// own inset section. Paginated like Records: "Show more" raises the limit.
class ActivityView extends ConsumerWidget {
  const ActivityView({
    super.key,
    required this.groupId,
    required this.currency,
    required this.limit,
    required this.onMore,
    this.filter,
    this.onClearFilter,
    this.feed = GroupFeedFilter.none,
    this.onClearFeed,
  });

  final String groupId;
  final CurrencyOption currency;
  final int limit;
  final VoidCallback onMore;
  final String? filter;
  final VoidCallback? onClearFilter;

  /// The drawer's filters (kind, date, amount); the member part is [filter].
  final GroupFeedFilter feed;
  final VoidCallback? onClearFeed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final ledgerAsync = ref.watch(groupLedgerProvider(groupId));
    final group = ref.watch(groupByIdProvider(groupId)).valueOrNull;
    final canAdd = _canAddExpense(ref, group);
    final appCode = ref.watch(currencyProvider.select((c) => c.code));
    final me = ref.watch(myMemberIdProvider(groupId)).valueOrNull;
    final members = {
      for (final m
          in ref.watch(groupMembersProvider(groupId)).valueOrNull ??
              const <GroupMemberRow>[])
        m.id: m,
    };
    final rawLedger = ledgerAsync.valueOrNull;
    if (rawLedger == null) {
      if (ledgerAsync.hasError) {
        return EmptyState(
          icon: AppIcons.errorOutline,
          boxed: true,
          compact: true,
          title: 'Couldn’t load the activity',
          actionLabel: 'Retry',
          onAction: () => ref.invalidate(groupLedgerProvider(groupId)),
        );
      }
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        child: DelayedVisible(child: SkeletonRows(rows: 4)),
      );
    }

    final ledger = feed.activeCount == 0
        ? rawLedger
        : applyGroupFeedFilter(rawLedger, feed, DateTime.now());
    final f = filter;
    final items = <_FeedItem>[
      for (final e in ledger.expenses)
        if (f == null || ledger.involves(e, f)) _ExpenseItem(e),
      for (final s in ledger.settlements)
        if (f == null || s.fromMemberId == f || s.toMemberId == f)
          _SettlementItem(s),
    ]..sort((a, b) => b.at.compareTo(a.at));

    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: f != null
            ? EmptyState(
                icon: AppIcons.noFilterMatch,
                boxed: true,
                compact: true,
                title: 'Nothing with ${nameOf(f, members, me: me)} yet',
                actionLabel: 'Show everyone',
                onAction: onClearFilter,
              )
            : feed.activeCount > 0 && onClearFeed != null
            ? EmptyState(
                icon: AppIcons.noFilterMatch,
                boxed: true,
                compact: true,
                title: 'Nothing matches these filters',
                actionLabel: 'Clear filters',
                onAction: onClearFeed,
              )
            : canAdd
            ? EmptyState(
                icon: AppIcons.receipt,
                boxed: true,
                compact: true,
                title: 'Add the first expense',
                message:
                    'Who paid and who shares it. Balances work themselves out.',
                actionLabel: 'Add expense',
                onAction: () => openAddGroupExpense(context, groupId),
              )
            : EmptyState(
                icon: AppIcons.receipt,
                boxed: true,
                compact: true,
                title: 'No expenses yet',
                message: group != null && group.currency != appCode
                    ? 'This group is in ${group.currency} and the app is in '
                          '$appCode, so expenses can’t be added from here.'
                    : _readOnlyHint(
                        ref.watch(supabaseEnabledProvider) &&
                            ref.watch(isSignedInProvider),
                      ),
              ),
      );
    }

    final shown = items.take(limit).toList();
    final days = <DateTime, List<_FeedItem>>{};
    for (final i in shown) {
      (days[DateUtils.dateOnly(i.at)] ??= []).add(i);
    }
    final now = DateTime.now();
    String dayLabel(DateTime d) {
      final today = DateUtils.dateOnly(now);
      if (d == today) return 'Today';
      if (d == today.subtract(const Duration(days: 1))) return 'Yesterday';
      return formatDayHeader(d);
    }

    var index = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (f != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.xs,
              AppSpacing.md,
              0,
            ),
            child: SectionHeader(
              'Showing ${nameOf(f, members, me: me)}',
              trailing: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: p.label,
                  minimumSize: const Size(0, AppSpacing.tapTarget),
                ),
                onPressed: onClearFilter,
                child: const Text('Show everyone'),
              ),
            ),
          ),
        for (final day in days.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: GroupedSection(
              header: dayLabel(day.key),
              children: [
                for (final item in day.value)
                  FadeIn(
                    key: ValueKey(switch (item) {
                      _ExpenseItem(:final e) => e.id,
                      _SettlementItem(:final s) => s.id,
                    }),
                    delay: AppMotion.staggerDelay(index++),
                    child: switch (item) {
                      _ExpenseItem(:final e) => _ExpenseRow(
                        groupId: groupId,
                        expense: e,
                        ledger: ledger,
                        members: members,
                        me: me,
                        currency: currency,
                      ),
                      _SettlementItem(:final s) => _SettlementRow(
                        settlement: s,
                        members: members,
                        me: me,
                        currency: currency,
                      ),
                    },
                  ),
              ],
            ),
          ),
        ],
        if (items.length > shown.length)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Center(
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: p.label,
                  minimumSize: const Size(0, AppSpacing.tapTarget),
                ),
                onPressed: onMore,
                child: const Text('Show more'),
              ),
            ),
          ),
      ],
    );
  }
}

class _ExpenseRow extends ConsumerWidget {
  const _ExpenseRow({
    required this.groupId,
    required this.expense,
    required this.ledger,
    required this.members,
    required this.me,
    required this.currency,
  });

  final String groupId;
  final GroupExpenseRow expense;
  final GroupLedger ledger;
  final Map<String, GroupMemberRow> members;
  final String? me;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final hidden = ref.watch(balanceHiddenProvider);
    final e = expense;
    final shares = ledger.shares[e.id] ?? const <String, int>{};
    final payer = nameOf(e.paidByMemberId, members, me: me);
    final effect = ledger.effectOn(e, me);
    final title = (e.description?.trim().isNotEmpty ?? false)
        ? e.description!.trim()
        : 'Expense';
    final detail =
        '$payer paid ${maskedMoney(e.amountMinor, currency, hidden)} · '
        '${splitModeLabel(e.splitMode)} · ${shares.length} '
        '${shares.length == 1 ? 'person' : 'people'}';

    final Widget trailing;
    final String spoken;
    if (effect != 0) {
      trailing = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          AppMoneyText(
            minor: effect.abs(),
            currency: currency,
            tone: effect > 0 ? MoneyTone.positive : MoneyTone.negative,
          ),
          Text(
            effect > 0 ? 'you lent' : 'you borrowed',
            style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
          ),
        ],
      );
      spoken = effect > 0
          ? 'you lent ${maskedMoney(effect, currency, hidden)}'
          : 'you borrowed ${maskedMoney(effect, currency, hidden)}';
    } else {
      final inIt = shares.containsKey(me);
      trailing = Text(
        inIt ? 'your share' : 'not in this',
        style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
      );
      spoken = inIt ? 'you paid your share' : 'you’re not in this one';
    }

    return AppListRow(
      leading: CategoryGlyph(name: e.categoryName),
      title: title,
      detail: detail,
      trailing: trailing,
      semanticLabel: '$title. $detail. $spoken',
      onTap: () {
        AppHaptics.light();
        showGroupExpenseDrawer(context, groupId: groupId, expenseId: e.id);
      },
    );
  }
}

class _SettlementRow extends StatelessWidget {
  const _SettlementRow({
    required this.settlement,
    required this.members,
    required this.me,
    required this.currency,
  });

  final SettlementRow settlement;
  final Map<String, GroupMemberRow> members;
  final String? me;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context) {
    final s = settlement;
    final from = nameOf(s.fromMemberId, members, me: me);
    final to = nameOf(s.toMemberId, members, me: me);
    final title = '$from paid ${to == 'You' ? 'you' : to}';
    return AppListRow(
      leading: const CategoryGlyph(icon: AppIcons.swap),
      title: title,
      detail: 'Settlement · ${formatShortDate(s.occurredAt)}',
      trailing: AppMoneyText(
        minor: s.amountMinor,
        currency: currency,
        showSign: false,
      ),
    );
  }
}
