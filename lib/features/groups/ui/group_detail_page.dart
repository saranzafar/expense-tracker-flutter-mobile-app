import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/glass.dart';
import '../../../core/haptics.dart';
import '../../../core/hero.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../records/ui/record_form_page.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/empty_state.dart';
import '../../shared/pill_chip.dart';
import '../data/group_providers.dart';
import 'balances_tab.dart';
import 'group_widgets.dart';
import 'invite_page.dart';
import 'members_tab.dart';

enum GroupTab { expenses, balances, members }

class GroupDetailPage extends ConsumerStatefulWidget {
  const GroupDetailPage({super.key, required this.groupId});

  final String groupId;

  @override
  ConsumerState<GroupDetailPage> createState() => _GroupDetailPageState();
}

class _GroupDetailPageState extends ConsumerState<GroupDetailPage> {
  GroupTab _tab = GroupTab.expenses;
  int _limit = GroupExpensesQuery.pageSize;

  @override
  Widget build(BuildContext context) {
    final id = widget.groupId;
    // Keeps the realtime channel open while this page is on screen.
    ref.watch(groupRealtimeProvider(id));
    final group = ref.watch(groupByIdProvider(id)).valueOrNull;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        disabled: glassDisabled(context),
        appBar: AppBar(
          title: Text(group?.name ?? 'Group',
              maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              tooltip: 'Invite people',
              onPressed: () =>
                  AppRoute.push<void>(context, InvitePage(groupId: id)),
              icon: const Icon(AppIcons.personAdd),
            ),
          ],
        ),
      ),
      floatingActionButton: _tab == GroupTab.members || group == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () {
                AppHaptics.light();
                AppRoute.push<void>(
                  context,
                  RecordFormPage(
                      type: RecordType.expense, presetGroupId: id),
                  modal: true,
                );
              },
              // The theme's CircleBorder is for icon-only FABs; on an extended
              // one it clips the label to "Add expe".
              shape: const StadiumBorder(),
              icon: const Icon(AppIcons.add),
              label: const Text('Add expense'),
            ),
      body: group == null
          ? Padding(
              padding: EdgeInsets.only(top: top),
              child: const EmptyState(
                  icon: AppIcons.groups, title: 'Group not found'),
            )
          : HeroScope(
              name: kGroupsHeroScope,
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(AppSpacing.xl,
                        top + AppSpacing.sm, AppSpacing.xl, 0),
                    sliver: SliverToBoxAdapter(
                      child: _Header(group: group),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpacing.xl, AppSpacing.lg, AppSpacing.xl, AppSpacing.md),
                    sliver: SliverToBoxAdapter(
                      child: _Segments(
                        tab: _tab,
                        onChanged: (t) => setState(() => _tab = t),
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0,
                        AppSpacing.xl, AppSpacing.navClearance),
                    sliver: switch (_tab) {
                      GroupTab.expenses => ExpensesTab(
                          groupId: id,
                          currency: currencyByCode(group.currency),
                          limit: _limit,
                          onMore: () => setState(
                              () => _limit += GroupExpensesQuery.pageSize),
                        ),
                      GroupTab.balances => BalancesTab(groupId: id),
                      GroupTab.members => MembersTab(groupId: id),
                    },
                  ),
                ],
              ),
            ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.group});
  final GroupRow group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final me = ref.watch(myMemberIdProvider(group.id)).valueOrNull;
    final net = ref.watch(groupBalancesProvider(group.id)
        .select((b) => b.valueOrNull?.net[me] ?? (b.hasValue ? 0 : null)));
    final count = ref.watch(groupMembersProvider(group.id).select(
        (m) => m.valueOrNull?.where((x) => x.leftAt == null).length ?? 0));
    final tag = HeroTags.group(HeroScope.maybeOf(context), group.id);

    return Row(
      children: [
        MaybeHero(tag: tag, child: GroupAvatar(name: group.name)),
        const SizedBox(width: AppSpacing.cozy),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(group.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.headline.copyWith(color: p.label)),
              const SizedBox(height: AppSpacing.xs),
              Text(
                '$count ${count == 1 ? 'member' : 'members'} · ${group.currency}',
                style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
              ),
              const SizedBox(height: AppSpacing.xs),
              XSwitcher(
                duration: AppMotion.fast,
                child: PositionLine(
                  key: ValueKey(net),
                  net: net,
                  currency: currencyByCode(group.currency),
                  style: AppTextStyles.small,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Segments extends StatelessWidget {
  const _Segments({required this.tab, required this.onChanged});
  final GroupTab tab;
  final ValueChanged<GroupTab> onChanged;

  static const _labels = {
    GroupTab.expenses: 'Expenses',
    GroupTab.balances: 'Balances',
    GroupTab.members: 'Members',
  };

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: AppSpacing.sm,
        children: [
          for (final t in GroupTab.values)
            PillChip(
              label: _labels[t]!,
              selected: t == tab,
              onTap: () {
                if (t == tab) return;
                AppHaptics.selection();
                onChanged(t);
              },
            ),
        ],
      );
}

/// Sliver. Paginated like Records: a "Show more" row raises the limit by one
/// page while the newest page came back full.
class ExpensesTab extends ConsumerWidget {
  const ExpensesTab({
    super.key,
    required this.groupId,
    required this.currency,
    required this.limit,
    required this.onMore,
  });

  final String groupId;
  final CurrencyOption currency;
  final int limit;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expenses =
        ref.watch(groupExpensesProvider(GroupExpensesQuery(groupId, limit: limit)));
    final members = {
      for (final m in ref.watch(groupMembersProvider(groupId)).valueOrNull ??
          const <GroupMemberRow>[])
        m.id: m,
    };
    final me = ref.watch(myMemberIdProvider(groupId)).valueOrNull;

    return expenses.when(
      loading: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
      error: (e, _) => SliverToBoxAdapter(child: Text('$e')),
      data: (items) {
        if (items.isEmpty) {
          return SliverToBoxAdapter(
            child: EmptyState(
              icon: AppIcons.receipt,
              boxed: true,
              compact: true,
              title: 'Add the first expense',
              message: 'Who paid and who shares it. Balances work themselves out.',
              actionLabel: 'Add expense',
              onAction: () => AppRoute.push<void>(
                context,
                RecordFormPage(
                    type: RecordType.expense, presetGroupId: groupId),
                modal: true,
              ),
            ),
          );
        }
        final more = items.length >= limit;
        return SliverList.builder(
          itemCount: items.length + (more ? 1 : 0),
          itemBuilder: (context, i) {
            if (i == items.length) {
              return TextButton(
                style: TextButton.styleFrom(
                    minimumSize: const Size(0, AppSpacing.tapTarget)),
                onPressed: onMore,
                child: const Text('Show more'),
              );
            }
            return FadeIn(
              key: ValueKey(items[i].id),
              delay: AppMotion.staggerDelay(i),
              child: GroupExpenseTile(
                expense: items[i],
                members: members,
                me: me,
                currency: currency,
              ),
            );
          },
        );
      },
    );
  }
}

class GroupExpenseTile extends ConsumerWidget {
  const GroupExpenseTile({
    super.key,
    required this.expense,
    required this.members,
    required this.me,
    required this.currency,
  });

  final GroupExpenseRow expense;
  final Map<String, GroupMemberRow> members;
  final String? me;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final myShare = ref.watch(groupSharesForExpenseProvider(expense.id).select(
        (s) => s.valueOrNull
            ?.where((x) => x.memberId == me)
            .map((x) => x.owedMinor)
            .firstOrNull));
    final payer = nameOf(expense.paidByMemberId, members, me: me);
    final paid = payer == 'You' ? 'You paid' : '$payer paid';
    final title = (expense.description?.trim().isNotEmpty ?? false)
        ? expense.description!.trim()
        : 'Expense';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.snug),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppRadii.chip),
              border: Border.all(color: p.separator),
            ),
            child: Icon(AppIcons.receipt, size: AppIconSize.md, color: p.label),
          ),
          const SizedBox(width: AppSpacing.cozy),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body
                        .copyWith(color: p.label, fontWeight: FontWeight.w600)),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  '$paid ${formatMoney(expense.amountMinor, currency)} · ${formatShortDate(expense.occurredAt)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                myShare == null ? 'Not in this' : formatMoney(myShare, currency),
                style: AppTextStyles.body
                    .copyWith(color: p.label, fontWeight: FontWeight.w700),
              ),
              if (myShare != null)
                Text('your share',
                    style: AppTextStyles.micro.copyWith(color: p.labelSecondary)),
            ],
          ),
          PopupMenuButton<String>(
            tooltip: 'Expense options',
            icon: Icon(AppIcons.more, color: p.labelSecondary),
            onSelected: (v) async {
              if (v != 'delete') return;
              final ok = await confirmDestructive(
                context,
                title: 'Delete this expense?',
                message: 'It is removed for everyone in the group.',
              );
              if (ok) {
                await ref.read(databaseProvider).deleteGroupExpense(expense.id);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ],
      ),
    );
  }
}
