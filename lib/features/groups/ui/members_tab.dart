import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../shared/app_dialogs.dart';
import '../data/group_providers.dart';
import 'group_widgets.dart';

/// Sliver. People in the group, add a person, leave, regenerate the code.
class MembersTab extends ConsumerWidget {
  const MembersTab({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final all = ref.watch(groupMembersProvider(groupId)).valueOrNull ??
        const <GroupMemberRow>[];
    final members = [for (final m in all) if (m.leftAt == null) m];
    final me = ref.watch(myMemberIdProvider(groupId)).valueOrNull;
    final isOwner = all.where((m) => m.id == me).firstOrNull?.role == 'owner';

    return SliverList(
      delegate: SliverChildListDelegate([
        for (final m in members) _MemberRow(member: m, isMe: m.id == me),
        const SizedBox(height: AppSpacing.sm),
        _ActionRow(
          icon: AppIcons.personAdd,
          label: 'Add person',
          hint: 'Someone who isn’t on the app yet',
          onTap: () => _addPerson(context, ref),
        ),
        if (isOwner)
          _ActionRow(
            icon: AppIcons.refresh,
            label: 'New join code',
            hint: 'The old code stops working',
            onTap: () => _regenerate(context, ref),
          ),
        _ActionRow(
          icon: AppIcons.leave,
          label: 'Leave group',
          color: p.dangerContent,
          onTap: () => _leave(context, ref, me),
        ),
      ]),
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
  }

  Future<void> _regenerate(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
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
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('New code ready')));
    } catch (_) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
            content: Text('Couldn’t change the code. Check your connection.')));
    }
  }

  Future<void> _leave(BuildContext context, WidgetRef ref, String? me) async {
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final net = ref.read(groupBalancesProvider(groupId)).valueOrNull?.net[me] ?? 0;
    if (net != 0) {
      // The server refuses too (PT409); say so before it comes to that.
      AppHaptics.warning();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
            content: Text(
                'You can’t leave while you owe or are owed money. Settle up first.')));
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

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member, required this.isMe});
  final GroupMemberRow member;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final placeholder = member.userId == null;
    final tags = [
      if (isMe) 'You',
      if (member.role == 'owner') 'Owner',
      if (placeholder) 'Not on app yet',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          GroupAvatar(name: member.displayName, size: 40),
          const SizedBox(width: AppSpacing.cozy),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(member.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.body
                        .copyWith(color: p.label, fontWeight: FontWeight.w600)),
                if (tags.isNotEmpty)
                  Text(tags.join(' · '),
                      style: AppTextStyles.caption
                          .copyWith(color: p.labelSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.hint,
    this.color,
  });
  final IconData icon;
  final String label;
  final String? hint;
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final c = color ?? p.label;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minVerticalPadding: AppSpacing.sm,
      leading: Icon(icon, color: c),
      title: Text(label, style: AppTextStyles.body.copyWith(color: c)),
      subtitle: hint == null
          ? null
          : Text(hint!,
              style: AppTextStyles.caption.copyWith(color: p.labelSecondary)),
      onTap: onTap,
    );
  }
}
