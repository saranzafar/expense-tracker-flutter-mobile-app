import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/swipe_action_row.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import '../../money/ui/money_common.dart';
import '../../money/ui/payment_drawer.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/bin_restore.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/loading.dart';
import '../../shared/money.dart';
import '../../shared/receipt/receipt_actions.dart';
import '../data/project_providers.dart';
import 'project_form_page.dart';
import 'project_widgets.dart';

/// A project and its payment timeline.
///
/// Hero card: state chip, what has been received (the hero number), the
/// segmented payment bar and Total / Received / Left. Every payment is also
/// an income record (the project-payment ↔ income invariant, kept by the
/// database methods this page calls), so adding or deleting one moves the
/// balance too.
class ProjectDetailPage extends ConsumerWidget {
  const ProjectDetailPage({super.key, required this.initialProject});

  /// Snapshot handed over from the list — used only until the live row
  /// arrives, so edits and completion changes refresh in place.
  final ProjectRow initialProject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final project =
        ref.watch(projectByIdProvider(initialProject.id)).valueOrNull ??
        initialProject;
    final paymentsAsync = ref.watch(projectPaymentsProvider(project.id));
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final now = ref.watch(clockProvider)();
    final catName = ref.watch(
      categoryMapProvider.select((m) => m[project.categoryId]?.name),
    );

    final state = projectState(
      completedAt: project.completedAt,
      endDate: project.endDate,
      now: now,
    );
    final payments = paymentsAsync.valueOrNull;

    final List<Widget> body;
    if (paymentsAsync.hasError) {
      body = [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: EmptyState(
              icon: AppIcons.errorOutline,
              title: "Couldn't load the payments",
              message: 'Your data is safe on this phone. Try again.',
              actionLabel: 'Retry',
              onAction: () =>
                  ref.invalidate(projectPaymentsProvider(project.id)),
              compact: true,
            ),
          ),
        ),
      ];
    } else if (payments == null) {
      body = const [
        SliverToBoxAdapter(
          child: DelayedVisible(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: SkeletonRows(rows: 3),
            ),
          ),
        ),
      ];
    } else {
      final paid = payments.fold<int>(0, (s, x) => s + x.amountMinor);
      final left = project.totalAmountMinor - paid;
      final hero = Container(
        decoration: groupedCardDecoration(p),
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CategoryGlyph(
                  name: catName,
                  icon: catName == null ? AppIcons.projects : null,
                ),
                const SizedBox(width: AppSpacing.snug),
                Expanded(
                  child: Text(
                    catName ?? 'Project',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.rowDetail.copyWith(
                      color: p.labelSecondary,
                    ),
                  ),
                ),
                ProjectStateChip(state: state),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text(
              'Received',
              style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
            ),
            const SizedBox(height: AppSpacing.xxs),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: AppRollingMoney(minor: paid, semanticsPrefix: 'Received'),
            ),
            const SizedBox(height: AppSpacing.md),
            SegmentedPaymentBar(
              amounts: [for (final x in payments) x.amountMinor],
              totalMinor: project.totalAmountMinor,
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                _Figure(
                  label: 'Total',
                  value: maskedMoney(
                    project.totalAmountMinor,
                    currency,
                    hidden,
                  ),
                ),
                _Figure(
                  label: left < 0 ? 'Extra' : 'Left',
                  value: maskedMoney(left, currency, hidden),
                  color: left > 0 ? p.positive : null,
                ),
                _Figure(
                  label: 'Payments',
                  value: '${payments.length}',
                  end: true,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            const GroupedDivider(indent: 0),
            const SizedBox(height: AppSpacing.sm),
            Text(
              project.endDate == null
                  ? 'Started ${formatDate(project.startDate)}'
                  : '${formatDate(project.startDate)} → '
                        '${formatDate(project.endDate!)}',
              style: AppTextStyles.caption.copyWith(
                color: state == ProjectState.overdue
                    ? p.negative
                    : p.labelSecondary,
              ),
            ),
            if (project.description?.trim().isNotEmpty == true) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                project.description!.trim(),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.rowDetail.copyWith(color: p.label),
              ),
            ],
          ],
        ),
      );

      body = [
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          sliver: SliverList.list(
            children: [
              hero,
              const SizedBox(height: AppSpacing.lg),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: MoneyButton(
                        label: 'Add payment',
                        onPressed: () =>
                            _addPayment(context, ref, project, left),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: MoneyButton(
                        primary: false,
                        label: project.completedAt == null
                            ? 'Mark delivered'
                            : 'Re-open',
                        onPressed: () => _toggleDelivered(ref, project),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
            ],
          ),
        ),
        if (payments.isEmpty)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: EmptyState(
                icon: AppIcons.money,
                title: 'No payments yet',
                message: 'Each payment is also recorded as income.',
                compact: true,
                boxed: true,
              ),
            ),
          )
        else ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                0,
                AppSpacing.xl,
                AppSpacing.sm,
              ),
              child: Text(
                'Payments',
                style: AppTextStyles.sectionHeader.copyWith(
                  color: p.labelSecondary,
                ),
              ),
            ),
          ),
          SliverGroupedSection(
            itemCount: payments.length,
            itemBuilder: (context, i) {
              final pay = payments[payments.length - 1 - i];
              return _PaymentRow(
                key: ValueKey(pay.id),
                payment: pay,
                project: project,
                number: payments.length - i,
                onShare: () => shareProjectStatement(
                  context,
                  ref,
                  project: project,
                  payments: payments,
                  focusPaymentId: pay.id,
                ),
              );
            },
          ),
        ],
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xl),
            child: GroupedSection(
              children: [
                AppListRow(
                  leading: CategoryGlyph(
                    icon: AppIcons.delete,
                    color: p.negative,
                  ),
                  title: 'Delete project',
                  detail: 'Removes its payments and their income records',
                  onTap: () => _confirmDelete(context, ref),
                ),
              ],
            ),
          ),
        ),
      ];
    }

    return LargeTitleScaffold(
      title: project.name,
      bottomPadding: AppSpacing.xxxl,
      actions: [
        if (payments != null)
          CircleIconButton(
            icon: AppIcons.share,
            tooltip: 'Share statement',
            onPressed: () => shareProjectStatement(
              context,
              ref,
              project: project,
              payments: payments,
            ),
          ),
        CircleIconButton(
          icon: AppIcons.edit,
          tooltip: 'Edit project',
          onPressed: () =>
              AppRoute.push<void>(context, ProjectFormPage(existing: project)),
        ),
      ],
      slivers: body,
    );
  }

  Future<void> _addPayment(
    BuildContext context,
    WidgetRef ref,
    ProjectRow project,
    int left,
  ) async {
    final db = ref.read(databaseProvider);
    final island = ref.read(islandProvider.notifier);
    final currency = ref.read(currencyProvider);
    final input = await showPaymentDrawer(
      context,
      title: 'Payment for ${project.name}',
      currency: currency,
      suggestedMinor: left > 0 ? left : null,
      saveLabel: 'Save payment',
      noteHint: 'e.g. second milestone',
    );
    if (input == null) return;
    await db.addProjectPayment(
      projectId: project.id,
      projectName: project.name,
      projectCategoryId: project.categoryId,
      amountMinor: input.amountMinor,
      note: input.note,
      paidAt: input.paidAt,
    );
    AppHaptics.success();
    final added =
        await (db.select(db.projectPayments)
              ..where((x) => x.projectId.equals(project.id))
              ..orderBy([(x) => OrderingTerm.desc(x.createdAt)])
              ..limit(1))
            .getSingleOrNull();
    final money = maskedMoney(
      input.amountMinor,
      currency,
      ref.read(balanceHiddenProvider),
    );
    final label = 'Payment $money · ${project.name}';
    if (added == null) {
      island.showSaved(label, tone: IslandTone.income, icon: AppIcons.income);
    } else {
      // deleteProjectPayment removes the mirrored income record too.
      island.showUndo(label, () => db.deleteProjectPayment(added.id, bin: false));
    }
  }

  /// Flips the explicit completion mark. Reversible, so no confirm: island
  /// undo instead. Payments are untouched.
  Future<void> _toggleDelivered(WidgetRef ref, ProjectRow project) async {
    final db = ref.read(databaseProvider);
    final island = ref.read(islandProvider.notifier);
    final was = project.completedAt != null;
    final before = project.completedAt;
    await db.setProjectCompleted(project.id, completed: !was);
    AppHaptics.success();
    island.showUndo(
      was ? 'Project re-opened' : 'Marked delivered',
      () => db.restoreProjectCompletedAt(project.id, before),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDestructive(
      context,
      title: 'Delete project?',
      message:
          'The project, its payments and the income records they created '
          'move to the recycle bin for 30 days.',
    );
    if (!ok) return;
    final db = ref.read(databaseProvider);
    final island = ref.read(islandProvider.notifier);
    final binId = await db.deleteProject(initialProject.id);
    if (context.mounted) Navigator.of(context).pop();
    if (binId != null) {
      island.showUndo(
        'Moved to bin · ${initialProject.name}',
        () => restoreBinnedWithFeedback(db, island, binId),
      );
    }
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.value,
    this.color,
    this.end = false,
  });

  final String label;
  final String value;
  final Color? color;
  final bool end;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // An amount is never ellipsised ("Rs 450,0…" reads as a different
    // number): it scales down to its third of the row instead, with a gap
    // before the next figure so neighbours never run together.
    return Expanded(
      child: Padding(
        padding: EdgeInsetsDirectional.only(end: end ? 0 : AppSpacing.sm),
        child: Column(
          crossAxisAlignment: end
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
            ),
            const SizedBox(height: AppSpacing.xxs),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: end
                  ? AlignmentDirectional.centerEnd
                  : AlignmentDirectional.centerStart,
              child: Text(
                value,
                maxLines: 1,
                softWrap: false,
                style: AppTextStyles.amount.copyWith(color: color ?? p.label),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentRow extends ConsumerWidget {
  const _PaymentRow({
    super.key,
    required this.payment,
    required this.project,
    required this.number,
    required this.onShare,
  });

  final ProjectPaymentRow payment;
  final ProjectRow project;
  final int number;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final note = payment.note?.trim();
    return SwipeActionRow(
      startAction: SwipeAction(
        icon: AppIcons.share,
        label: 'Share',
        collapsesRow: false,
        onCommit: onShare,
      ),
      endAction: SwipeAction(
        icon: AppIcons.delete,
        label: 'Delete',
        destructive: true,
        onCommit: () => _delete(ref),
      ),
      child: ColoredBox(
        color: p.card,
        child: AppListRow(
          leading: CategoryGlyph(icon: AppIcons.income),
          title: note == null || note.isEmpty ? 'Payment $number' : note,
          detail: formatDate(payment.paidAt),
          onLongPress: onShare,
          trailing: AppMoneyText(
            minor: payment.amountMinor,
            tone: MoneyTone.positive,
          ),
        ),
      ),
    );
  }

  /// Deletes the payment and its income record, with island undo that puts
  /// both rows back with their ids (nothing, if the project is gone by then).
  Future<void> _delete(WidgetRef ref) async {
    final db = ref.read(databaseProvider);
    final island = ref.read(islandProvider.notifier);
    final currency = ref.read(currencyProvider);
    final binId = await db.deleteProjectPayment(payment.id);
    if (binId == null) return;
    final hidden = ref.read(balanceHiddenProvider);
    island.showUndo(
      'Moved to bin · Payment ${maskedMoney(payment.amountMinor, currency, hidden)}',
      () => restoreBinnedWithFeedback(db, island, binId),
    );
  }
}
