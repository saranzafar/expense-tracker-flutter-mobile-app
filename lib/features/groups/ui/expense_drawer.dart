import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/progress_rail.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../money/ui/money_common.dart' show maskedMoney;
import '../../records/ui/record_form_page.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/category_glyph.dart';
import '../../shared/family_drawer.dart';
import '../../shared/grouped_section.dart';
import '../../../core/icons.dart';
import '../../shared/island/island.dart';
import '../../shared/money.dart';
import '../../shared/monogram_avatar.dart';
import '../data/group_providers.dart';
import 'group_ledger.dart';
import 'group_widgets.dart';

/// Width of the per-person share rail in the split table.
const double _kRailWidth = 64;

/// The expense detail drawer, opened from a group activity row: the split
/// table with a rail per person, who added it, and Edit / Delete for everyone.
Future<void> showGroupExpenseDrawer(
  BuildContext context, {
  required String groupId,
  required String expenseId,
}) {
  // The drawer's own context is gone by the time Edit pushes the form, so
  // the page's navigator is captured up front.
  final nav = Navigator.of(context);
  return showFamilyDrawer<void>(
    context,
    semanticsLabel: 'Expense',
    steps: [
      FamilyDrawerStep(
        title: 'Expense',
        builder: (context, _) =>
            _ExpenseDetail(groupId: groupId, expenseId: expenseId),
        actions: (context, c) => _ExpenseActions(
          groupId: groupId,
          expenseId: expenseId,
          controller: c,
          navigator: nav,
        ),
      ),
    ],
  );
}

/// Opens the group-mode record form for [expense]: through my mirror record
/// when I have one, otherwise through a stand-in record carrying only the
/// expense id. That is what lets an expense I'm not part of be edited at all
/// (audit #21): the form loads the whole bill, payer and split from the
/// expense and saves through `saveGroupExpense`, never through the record.
///
/// Integrator: when the add drawer replaces `RecordFormPage`, point this at
/// its group-mode entry point; nothing else here needs to change.
Future<void> openGroupExpenseEditor(
  NavigatorState nav,
  AppDatabase db,
  GroupExpenseRow expense,
) async {
  final mirror = await (db.select(
    db.records,
  )..where((r) => r.groupExpenseId.equals(expense.id))).getSingleOrNull();
  final existing =
      mirror ??
      RecordRow(
        id: '',
        amountMinor: expense.amountMinor,
        type: RecordType.expense,
        description: expense.description,
        occurredAt: expense.occurredAt,
        createdAt: expense.updatedAt,
        returned: false,
        groupExpenseId: expense.id,
      );
  if (!nav.mounted) return;
  await openRecordForm(
    nav.context,
    type: RecordType.expense,
    existing: existing,
  );
}

String splitModeLabel(String mode) => switch (mode) {
  'equal' => 'equal',
  'exact' => 'exact',
  'percent' => 'by %',
  'shares' => 'by shares',
  _ => mode,
};

class _ExpenseDetail extends ConsumerWidget {
  const _ExpenseDetail({required this.groupId, required this.expenseId});
  final String groupId;
  final String expenseId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final ledger = ref.watch(groupLedgerProvider(groupId)).valueOrNull;
    final group = ref.watch(groupByIdProvider(groupId)).valueOrNull;
    final me = ref.watch(myMemberIdProvider(groupId)).valueOrNull;
    final hidden = ref.watch(balanceHiddenProvider);
    final members = {
      for (final m
          in ref.watch(groupMembersProvider(groupId)).valueOrNull ??
              const <GroupMemberRow>[])
        m.id: m,
    };
    final e = ledger?.expenses.where((x) => x.id == expenseId).firstOrNull;
    if (ledger == null || group == null) {
      return const SizedBox(height: AppSpacing.tapTarget);
    }
    if (e == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
        child: Text(
          'This expense was deleted.',
          style: AppTextStyles.rowTitle.copyWith(color: p.label),
        ),
      );
    }
    final cur = currencyByCode(group.currency);
    final shares = ledger.shares[e.id] ?? const <String, int>{};
    final title = (e.description?.trim().isNotEmpty ?? false)
        ? e.description!.trim()
        : 'Expense';
    final payer = nameOf(e.paidByMemberId, members, me: me);
    final effect = ledger.effectOn(e, me);
    final adder = nameOf(e.createdByMemberId, members, me: me);
    final editor = nameOf(e.updatedByMemberId, members, me: me);
    final rows = shares.entries.toList()
      ..sort((a, b) {
        if (a.key == me) return -1;
        if (b.key == me) return 1;
        return b.value - a.value;
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            CategoryGlyph(
              name: e.categoryName,
              size: AppSpacing.tapTarget - AppSpacing.xs,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.rowTitle.copyWith(color: p.label),
                  ),
                  Text(
                    [
                      formatDate(e.occurredAt),
                      if (e.categoryName != null) e.categoryName!,
                      splitModeLabel(e.splitMode),
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.rowDetail.copyWith(
                      color: p.labelSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: AppMoneyText(
            minor: e.amountMinor,
            currency: cur,
            showSign: false,
            style: AppTextStyles.largeTitle,
          ),
        ),
        const SizedBox(height: AppSpacing.xxs),
        // Only the money fragment carries the colour; "$payer paid" is
        // context, not money moving to or from you.
        Text.rich(
          TextSpan(
            text: '$payer paid · ',
            children: [
              TextSpan(
                text: effect > 0
                    ? 'you lent ${maskedMoney(effect, cur, hidden)}'
                    : effect < 0
                    ? 'you borrowed ${maskedMoney(effect, cur, hidden)}'
                    : shares.containsKey(me)
                    ? 'your share is covered'
                    : 'you’re not in this one',
                style: TextStyle(
                  color: effect > 0
                      ? p.positive
                      : effect < 0
                      ? p.negative
                      : p.labelSecondary,
                ),
              ),
            ],
          ),
          style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
        ),
        const SizedBox(height: AppSpacing.lg),
        GroupedSection(
          margin: EdgeInsets.zero,
          header:
              'Split · ${shares.length} ${shares.length == 1 ? 'person' : 'people'}',
          children: [
            for (final s in rows)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    MonogramAvatar(
                      name: members[s.key]?.displayName ?? '?',
                      semanticLabel: '',
                    ),
                    const SizedBox(width: AppSpacing.snug),
                    Expanded(
                      child: Text(
                        nameOf(s.key, members, me: me) +
                            (s.key == e.paidByMemberId ? ' · paid' : ''),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.rowTitle.copyWith(color: p.label),
                      ),
                    ),
                    SizedBox(
                      width: _kRailWidth,
                      child: ProgressRail(
                        value: e.amountMinor == 0 ? 0 : s.value / e.amountMinor,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    AppMoneyText(
                      minor: s.value,
                      currency: cur,
                      showSign: false,
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          e.updatedByMemberId != e.createdByMemberId
              ? 'Added by $adder · edited by $editor ${timeAgo(e.updatedAt)}'
              : 'Added by $adder · ${timeAgo(e.updatedAt)}',
          style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
        ),
      ],
    );
  }
}

class _ExpenseActions extends ConsumerWidget {
  const _ExpenseActions({
    required this.groupId,
    required this.expenseId,
    required this.controller,
    required this.navigator,
  });

  final String groupId;
  final String expenseId;
  final FamilyDrawerController<void> controller;
  final NavigatorState navigator;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref
        .watch(
          groupLedgerProvider(groupId).select((l) => l.valueOrNull?.expenses),
        )
        ?.where((x) => x.id == expenseId)
        .firstOrNull;
    if (!ref.watch(canWriteGroupProvider(groupId))) {
      // The previous account's cached group after a switch: read-only.
      final p = context.palette;
      return Text(
        'Read only. This group belongs to another account on this phone.',
        textAlign: TextAlign.center,
        style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
      );
    }
    final delete = FillButton(
      label: _deleteLabel,
      destructive: true,
      onPressed: e == null
          ? null
          : () async {
              final db = ref.read(databaseProvider);
              final sync = ref.read(groupSyncServiceProvider);
              final island = ref.read(islandProvider.notifier);
              final ok = await confirmDestructive(
                context,
                title: 'Delete for everyone?',
                message:
                    'This removes the expense for every member of the group.',
                confirmLabel: 'Delete for everyone',
              );
              if (!ok) return;
              AppHaptics.warning();
              await db.deleteGroupExpense(e.id);
              unawaited(sync.drain().then<void>((_) {}, onError: (_) {}));
              island.showSaved('Deleted for everyone',
                  tone: IslandTone.neutral, icon: AppIcons.delete);
              controller.close();
            },
    );
    final edit = InkButton(
      label: 'Edit',
      onPressed: e == null
          ? null
          : () {
              AppHaptics.light();
              final db = ref.read(databaseProvider);
              controller.close();
              openGroupExpenseEditor(navigator, db, e);
            },
    );
    return LayoutBuilder(
      builder: (context, c) {
        // Side by side only when "Delete for everyone" fits its half whole;
        // otherwise stacked, Edit first. The label is never ellipsized.
        final half = (c.maxWidth - AppSpacing.md) / 2;
        if (_deleteFits(context, half)) {
          return Row(
            children: [
              Expanded(child: delete),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: edit),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [edit, const SizedBox(height: AppSpacing.sm), delete],
        );
      },
    );
  }

  static const _deleteLabel = 'Delete for everyone';

  /// Whether the delete label fits in [width] with the button's own padding
  /// (FilledButton: 24dp a side), at the current text scale.
  static bool _deleteFits(BuildContext context, double width) {
    final tp = TextPainter(
      text: const TextSpan(text: _deleteLabel, style: AppTextStyles.button),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final needed = tp.width + 2 * AppSpacing.xxl + AppSpacing.xs;
    tp.dispose();
    return needed <= width;
  }
}
