import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../shared/family_drawer.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/monogram_avatar.dart';
import '../data/group_providers.dart';
import '../data/join_code.dart';
import 'group_widgets.dart';

/// What a QR for [code] encodes. The scanner also accepts the bare code and a
/// future `https://…/j/<code>` link (see `normalizeJoinCode`).
String inviteQrData(String code) => 'XPENSE:$code';

/// The QR's quiet-zone tile. A QR needs dark modules on a light ground in
/// both themes or many scanners give up, so this is fixed, not themed.
const double _kQrSize = 168;

/// The invite as a drawer: the ticket, then Copy and Share.
Future<void> showInviteDrawer(
  BuildContext context, {
  required String groupId,
}) => showFamilyDrawer<void>(
  context,
  semanticsLabel: 'Invite people',
  steps: [inviteStep(groupId)],
);

/// The ticket step, reused as the last step of creating a group.
FamilyDrawerStep<T> inviteStep<T>(String groupId, {String? title}) =>
    FamilyDrawerStep<T>(
      title: title,
      builder: (context, _) => InviteTicket(groupId: groupId),
      actions: (context, _) => InviteActions(groupId: groupId),
    );

/// Kept as a route so anything that pushes "Invite people" still lands on
/// the ticket. The group screen itself opens [showInviteDrawer].
class InvitePage extends StatelessWidget {
  const InvitePage({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context) => LargeTitleScaffold(
    title: 'Invite people',
    bottomPadding: AppSpacing.xxl,
    slivers: [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        sliver: SliverList.list(
          children: [
            InviteTicket(groupId: groupId),
            const SizedBox(height: AppSpacing.lg),
            InviteActions(groupId: groupId),
          ],
        ),
      ),
    ],
  );
}

/// Monogram, "Join Flat 4B", the QR and the code in groups of three.
class InviteTicket extends ConsumerWidget {
  const InviteTicket({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final group = ref.watch(groupByIdProvider(groupId)).valueOrNull;
    final count = ref.watch(
      groupMembersProvider(groupId).select(
        (m) => m.valueOrNull?.where((x) => x.leftAt == null).length ?? 0,
      ),
    );
    final code = group?.joinCode;
    final name = group?.name ?? 'Group';

    return Container(
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: groupCard(context),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MonogramAvatar(
            name: name,
            size: AppSpacing.tapTarget,
            semanticLabel: '',
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Join $name',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.title.copyWith(color: p.label),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            [
              if (count > 0) '$count ${count == 1 ? 'member' : 'members'}',
              if (group != null) group.currency,
              'anyone with the code can join',
            ].join(' · '),
            textAlign: TextAlign.center,
            style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
          ),
          const SizedBox(height: AppSpacing.xl),
          if (code == null)
            const _WaitingForCode()
          else ...[
            Semantics(
              label: 'QR code for the join code',
              excludeSemantics: true,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadii.chip),
                child: QrImageView(
                  data: inviteQrData(code),
                  size: _kQrSize,
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  backgroundColor: AppColors.surface,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: AppColors.ink,
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Semantics(
              label: 'Join code ${code.split('').join(' ')}',
              excludeSemantics: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SelectableText(
                  joinCodeGroups(code).join('-'),
                  style: AppTextStyles.title.copyWith(
                    color: p.label,
                    letterSpacing: AppSpacing.xs,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Copy (secondary) and Share link (primary).
class InviteActions extends ConsumerWidget {
  const InviteActions({super.key, required this.groupId});

  final String groupId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(groupByIdProvider(groupId)).valueOrNull;
    final code = group?.joinCode;
    return Row(
      children: [
        Expanded(
          child: FillButton(
            label: 'Copy',
            onPressed: code == null
                ? null
                : () async {
                    AppHaptics.light();
                    final island = ref.read(islandProvider.notifier);
                    await Clipboard.setData(ClipboardData(text: code));
                    island.showNeutral(AppIcons.copy, 'Code copied');
                  },
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: InkButton(
            label: 'Share link',
            onPressed: code == null
                ? null
                : () {
                    AppHaptics.light();
                    SharePlus.instance.share(
                      ShareParams(
                        text:
                            'Join ${group!.name} on Xpense with the code ${joinCodeGroups(code).join('-')}',
                      ),
                    );
                  },
          ),
        ),
      ],
    );
  }
}

class _WaitingForCode extends StatelessWidget {
  const _WaitingForCode();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      children: [
        SizedBox.square(
          dimension: AppSpacing.xxl,
          child: CircularProgressIndicator(
            color: p.label,
            strokeWidth: kHairlineWidth * 4,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'The code is made by the server. It appears here as soon as the group syncs.',
          textAlign: TextAlign.center,
          style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
        ),
      ],
    );
  }
}
