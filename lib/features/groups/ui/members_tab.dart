import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/money.dart';
import '../../shared/monogram_avatar.dart';
import '../data/group_providers.dart';
import 'group_widgets.dart';
import 'invite_page.dart';

/// Sliver form of [MembersView], for a `CustomScrollView`.
class MembersTab extends StatelessWidget {
  const MembersTab({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context) =>
      SliverToBoxAdapter(child: MembersView(groupId: groupId));
}

/// People in the group with their claim status and balance (tap → person
/// page), then invite, add a person, a new join code, and leave.
class MembersView extends ConsumerWidget {
  const MembersView({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final all =
        ref.watch(groupMembersProvider(groupId)).valueOrNull ??
        const <GroupMemberRow>[];
    final me = ref.watch(myMemberIdProvider(groupId)).valueOrNull;
    final members = [
      for (final m in all)
        if (m.leftAt == null) m,
    ]..sort((a, b) => a.id == me ? -1 : (b.id == me ? 1 : 0));
    // After an account switch the cached group is the previous account's:
    // readable, but nothing here may queue an op under the new one.
    final canWrite = ref.watch(canWriteGroupProvider(groupId));
    final isOwner =
        canWrite && all.where((m) => m.id == me).firstOrNull?.role == 'owner';
    final group = ref.watch(groupByIdProvider(groupId)).valueOrNull;
    final net =
        ref.watch(groupBalancesProvider(groupId)).valueOrNull?.net ??
        const <String, int>{};
    final cur = group == null ? null : currencyByCode(group.currency);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        GroupedSection(
          header:
              '${members.length} ${members.length == 1 ? 'member' : 'members'}',
          children: [
            for (final m in members)
              Builder(
                builder: (context) {
                  final isMe = m.id == me;
                  final tags = [
                    if (isMe) 'You',
                    if (m.role == 'owner') 'Owner',
                    if (m.userId == null)
                      'Not on the app yet · can claim with the code',
                  ];
                  final n = net[m.id] ?? 0;
                  final Widget? amount = cur == null
                      ? null
                      : n == 0
                      ? Text(
                          'settled',
                          style: AppTextStyles.rowDetail.copyWith(
                            color: p.labelSecondary,
                          ),
                        )
                      : AppMoneyText(
                          minor: n.abs(),
                          currency: cur,
                          tone: n > 0 ? MoneyTone.positive : MoneyTone.negative,
                        );
                  return AppListRow(
                    leading: MonogramAvatar(
                      name: m.displayName,
                      semanticLabel: '',
                    ),
                    title: m.displayName,
                    detail: tags.isEmpty ? null : tags.join(' · '),
                    showChevron: !isMe,
                    // My row has no chevron; reserve its slot so every
                    // amount ends on the same edge.
                    trailing: amount == null || !isMe
                        ? amount
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              amount,
                              const SizedBox(
                                width: AppSpacing.xs + AppIconSize.md,
                              ),
                            ],
                          ),
                    onTap: isMe
                        ? null
                        : () => openPerson(context, ref, m.displayName),
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xl),
        GroupedSection(
          children: [
            AppListRow(
              leading: const CategoryGlyph(icon: AppIcons.qrCode),
              title: 'Invite people',
              detail: 'Share the code or the QR',
              showChevron: true,
              onTap: () => showInviteDrawer(context, groupId: groupId),
            ),
            if (canWrite)
              AppListRow(
                leading: const CategoryGlyph(icon: AppIcons.personAdd),
                title: 'Add person',
                detail: 'Someone who isn’t on the app yet',
                onTap: () => _addPerson(context, ref),
              ),
            if (isOwner)
              AppListRow(
                leading: const CategoryGlyph(icon: AppIcons.refresh),
                title: 'New join code',
                detail: 'The old code stops working',
                onTap: () => _regenerate(context, ref),
              ),
            if (canWrite)
              AppListRow(
                leading: CategoryGlyph(
                  icon: AppIcons.leave,
                  color: p.negative,
                ),
                title: 'Leave group',
                onTap: () => _leave(context, ref, me),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _addPerson(BuildContext context, WidgetRef ref) async {
    final name = await promptForText(
      context,
      title: 'Add person',
      hint: 'Name',
      confirmLabel: 'Add',
      maxLength: 40,
    );
    if (name == null || name.trim().isEmpty) return;
    await ref.read(databaseProvider).addPlaceholder(groupId, name);
    AppHaptics.success();
    ref.read(islandProvider.notifier).showSaved('Added ${name.trim()}');
  }

  Future<void> _regenerate(BuildContext context, WidgetRef ref) async {
    final island = ref.read(islandProvider.notifier);
    final ok = await confirmDestructive(
      context,
      title: 'Make a new join code?',
      message: 'People who have the old code can no longer join.',
      confirmLabel: 'New code',
    );
    if (!ok) return;
    try {
      await ref.read(groupSyncServiceProvider).regenerateJoinCode(groupId);
      AppHaptics.success();
      island.showInfo(AppIcons.refresh, 'New code ready');
    } catch (_) {
      island.showWarning(
        AppIcons.cloudOff,
        'Couldn’t change the code. Check your connection.',
      );
    }
  }

  Future<void> _leave(BuildContext context, WidgetRef ref, String? me) async {
    final nav = Navigator.of(context);
    final island = ref.read(islandProvider.notifier);
    final net =
        ref.read(groupBalancesProvider(groupId)).valueOrNull?.net[me] ?? 0;
    if (net != 0) {
      // The server refuses too (PT409); say so before it comes to that.
      AppHaptics.warning();
      island.showInfo(
        AppIcons.info,
        'You can’t leave while you owe or are owed money. Settle up first.',
      );
      return;
    }
    final ok = await confirmDestructive(
      context,
      title: 'Leave this group?',
      message: 'Your past expenses stay in your records.',
      confirmLabel: 'Leave',
    );
    if (!ok) return;
    await ref.read(databaseProvider).leaveGroup(groupId);
    nav.pop();
  }
}
