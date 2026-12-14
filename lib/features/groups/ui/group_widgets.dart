import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/balances.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/tap_target.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../people/ui/person_page.dart';
import '../../shared/family_drawer.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../data/group_providers.dart';

/// Hero scope shared by the list row and the detail hero.
const kGroupsHeroScope = 'groups';

/// Height of the member balance bar under a group row.
const double kMemberBarHeight = 4;

/// Gap between segments of an ink bar (brief §1: charts have 2px gaps).
const double kBarGap = 2;

/// Suggested transfers, largest first; ties by payer then payee id, so the
/// order is stable across rebuilds.
int compareTransfersLargestFirst(Transfer a, Transfer b) {
  final c = b.amountMinor.compareTo(a.amountMinor);
  if (c != 0) return c;
  final f = a.from.compareTo(b.from);
  return f != 0 ? f : a.to.compareTo(b.to);
}

/// Display name for a member id in a group ("You" for me).
String nameOf(
  String memberId,
  Map<String, GroupMemberRow> members, {
  String? me,
}) {
  if (memberId == me) return 'You';
  return members[memberId]?.displayName ?? 'Someone';
}

/// "Ali, Sara and 3 others".
String membersSemantics(List<String> names) {
  if (names.isEmpty) return 'No members';
  if (names.length == 1) return names.first;
  if (names.length == 2) return '${names[0]} and ${names[1]}';
  if (names.length == 3) return '${names[0]}, ${names[1]} and ${names[2]}';
  final others = names.length - 2;
  return '${names[0]}, ${names[1]} and $others others';
}

// ── Person page ─────────────────────────────────────────────────────────────

/// Opens the person page for [name] (a group member's display name).
void openPerson(BuildContext context, WidgetRef ref, String name) {
  AppHaptics.light();
  AppRoute.push<void>(context, PersonPage(name: name));
}

// ── Buttons ─────────────────────────────────────────────────────────────────

/// The primary button: ink fill, card-coloured text (brief §1).
class InkButton extends StatelessWidget {
  const InkButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final style = FilledButton.styleFrom(
      backgroundColor: p.primary,
      foregroundColor: p.onPrimary,
      minimumSize: const Size(0, AppSpacing.tapTarget),
      textStyle: AppTextStyles.button,
      shape: const StadiumBorder(),
    );
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return icon == null
        ? FilledButton(style: style, onPressed: onPressed, child: text)
        : FilledButton.icon(
            style: style,
            onPressed: onPressed,
            icon: Icon(icon, size: AppIconSize.dense),
            label: text,
          );
  }
}

/// The secondary button: neutral fill, ink text (brief §1).
class FillButton extends StatelessWidget {
  const FillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.destructive = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Negative text on the neutral fill, for "Delete for everyone".
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final style = FilledButton.styleFrom(
      backgroundColor: p.fill,
      foregroundColor: destructive ? p.negative : p.label,
      minimumSize: const Size(0, AppSpacing.tapTarget),
      textStyle: AppTextStyles.button,
      shape: const StadiumBorder(),
    );
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    return icon == null
        ? FilledButton(style: style, onPressed: onPressed, child: text)
        : FilledButton.icon(
            style: style,
            onPressed: onPressed,
            icon: Icon(icon, size: AppIconSize.dense),
            label: text,
          );
  }
}

// ── Sync chip ───────────────────────────────────────────────────────────────

/// "✓ Synced" / "Syncing 2" / "Problem". Ink on the neutral fill: sync status
/// is never green (green means money). "Problem" opens the outbox drawer
/// with Retry and Discard.
class GroupSyncChip extends ConsumerWidget {
  const GroupSyncChip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final pending = ref.watch(
      pendingOpsCountProvider.select((c) => c.valueOrNull ?? 0),
    );
    final failed = ref.watch(
      failedOpsProvider.select((f) => f.valueOrNull?.length ?? 0),
    );
    final (IconData icon, String text, Color color) = failed > 0
        ? (AppIcons.syncProblem, 'Problem', p.negative)
        : pending > 0
        ? (AppIcons.sync, 'Syncing $pending', p.labelSecondary)
        : (AppIcons.check, 'Synced', p.labelSecondary);
    final chip = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: AppIconSize.xs, color: color),
          const SizedBox(width: AppSpacing.xs),
          Text(
            text,
            maxLines: 1,
            style: AppTextStyles.caption.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    final spoken = failed > 0
        ? '$failed change${failed == 1 ? '' : 's'} couldn’t sync'
        : pending > 0
        ? 'Syncing $pending change${pending == 1 ? '' : 's'}'
        : 'Synced';
    if (failed == 0) {
      return Semantics(label: spoken, excludeSemantics: true, child: chip);
    }
    return TapTarget(
      label: '$spoken. Show details',
      minWidth: 0,
      onTap: () => showSyncProblemsDrawer(context),
      child: ExcludeSemantics(child: chip),
    );
  }
}

String _opLabel(String kind) => switch (kind) {
  'createGroup' => 'Create group',
  'addPlaceholder' => 'Add person',
  'claimPlaceholder' => 'Claim a name',
  'leaveGroup' => 'Leave group',
  'upsertExpense' => 'Save expense',
  'deleteExpense' => 'Delete expense',
  'upsertSettlement' => 'Record payment',
  'deleteSettlement' => 'Delete payment',
  'setSimplify' => 'Simplify debts',
  _ => 'Change',
};

String _errorText(String? e) {
  final s = e ?? '';
  if (s.contains('PT409')) return 'Settle your balance before leaving.';
  if (s.contains('42501')) return 'Not allowed for this account.';
  if (s.contains('23505')) return 'Already exists on the server.';
  if (s.contains('23503')) return 'The group or person no longer exists.';
  return 'The server refused this change.';
}

/// Lists parked (permanently rejected) changes with Retry all and a Discard
/// per row. Discarding keeps the local row; the next pull restores the
/// server's version.
Future<void> showSyncProblemsDrawer(BuildContext context) =>
    showFamilyDrawer<void>(
      context,
      steps: [
        FamilyDrawerStep(
          title: 'Couldn’t sync',
          builder: (context, _) => const _SyncProblems(),
          actions: (context, c) => Consumer(
            builder: (context, ref, _) => SizedBox(
              width: double.infinity,
              child: InkButton(
                label: 'Retry all',
                onPressed: () async {
                  AppHaptics.light();
                  c.close();
                  await ref.read(databaseProvider).retryFailedOps();
                  await ref.read(groupSyncServiceProvider).syncAll(force: true);
                },
              ),
            ),
          ),
        ),
      ],
    );

class _SyncProblems extends ConsumerWidget {
  const _SyncProblems();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final failed = ref.watch(failedOpsProvider).valueOrNull ?? const [];
    final pending = ref.watch(
      pendingOpsCountProvider.select((c) => c.valueOrNull ?? 0),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          pending > 0
              ? '$pending change${pending == 1 ? '' : 's'} still waiting to send. '
                    'These were refused:'
              : 'These changes were refused by the server:',
          style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
        ),
        const SizedBox(height: AppSpacing.md),
        if (failed.isEmpty)
          Text(
            'Nothing left to fix.',
            style: AppTextStyles.rowTitle.copyWith(color: p.label),
          )
        else
          GroupedSection(
            margin: EdgeInsets.zero,
            dividerIndent: AppSpacing.md,
            children: [
              for (final o in failed)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: AppSpacing.md,
                    top: AppSpacing.xs,
                    bottom: AppSpacing.xs,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _opLabel(o.kind),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.rowTitle.copyWith(
                                color: p.label,
                              ),
                            ),
                            Text(
                              _errorText(o.lastError),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.rowDetail.copyWith(
                                color: p.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: p.negative,
                          minimumSize: const Size(0, AppSpacing.tapTarget),
                        ),
                        onPressed: () async {
                          AppHaptics.warning();
                          await ref.read(databaseProvider).discardOp(o.id);
                          // Put the server's version back over the local edit.
                          await ref
                              .read(groupSyncServiceProvider)
                              .syncAll(force: true);
                        },
                        child: const Text('Discard'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

// ── Member balance bar ──────────────────────────────────────────────────────

/// One segment per member, width proportional to how far they are from zero,
/// in descending shades of ink with 2px gaps. All-settled groups draw equal
/// segments in the tertiary grey.
class MemberBalanceBar extends StatelessWidget {
  const MemberBalanceBar({super.key, required this.nets});

  /// Each member's net, any sign.
  final List<int> nets;

  static const _shades = [1.0, 0.6, 0.38, 0.22];

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (nets.isEmpty) return const SizedBox(height: kMemberBarHeight);
    final mags = [for (final n in nets) n.abs()]..sort((a, b) => b - a);
    final settled = mags.every((m) => m == 0);
    return ExcludeSemantics(
      child: SizedBox(
        height: kMemberBarHeight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < mags.length; i++) ...[
              if (i > 0) const SizedBox(width: kBarGap),
              if (settled || mags[i] > 0)
                Expanded(
                  // flex needs an int; scale so small debts still show.
                  flex: settled
                      ? 1
                      : (mags[i] * 1000 ~/ mags.first).clamp(1, 1000),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: settled
                          ? p.labelTertiary
                          : p.label.withValues(
                              alpha: _shades[i.clamp(0, _shades.length - 1)],
                            ),
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Remind ──────────────────────────────────────────────────────────────────

/// Opens the system share sheet with a prefilled reminder, then shows
/// "Reminder sent" in the island. Local only: there is no push backend.
Future<void> remindPeople(
  BuildContext context,
  WidgetRef ref, {
  required String groupName,
  required List<String> lines,
}) async {
  AppHaptics.light();
  final island = ref.read(islandProvider.notifier);
  final body = lines.join('\n');
  final text =
      'A friendly reminder from $groupName on Xpense:\n$body\n'
      'Settle up in the app when you can.';
  try {
    final result = await SharePlus.instance.share(ShareParams(text: text));
    if (result.status == ShareResultStatus.dismissed) return;
  } catch (_) {
    return;
  }
  island.showSaved('Reminder sent', subtitle: groupName);
}

/// The grouped card the group screens sit on.
BoxDecoration groupCard(BuildContext context) =>
    groupedCardDecoration(context.palette);
