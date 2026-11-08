import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/theme.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/app_sheet.dart';
import '../../shared/loading.dart';
import '../../shared/timeline_step.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import 'project_form_page.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';

class ProjectDetailPage extends ConsumerWidget {
  const ProjectDetailPage({super.key, required this.initialProject});

  /// Snapshot handed over from the list — used only until the live row
  /// arrives, so edits and completion changes refresh in place.
  final ProjectRow initialProject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final project =
        ref.watch(projectByIdProvider(initialProject.id)).valueOrNull ??
            initialProject;
    final isCompleted = project.completedAt != null;
    final paymentsAsync = ref.watch(projectPaymentsProvider(project.id));
    final currency = ref.watch(currencyProvider);
    final cats = ref.watch(categoriesProvider).valueOrNull ?? [];
    final catName = cats
        .where((c) => c.id == project.categoryId)
        .map((c) => c.name)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(project.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Edit project',
            icon: const Icon(AppIcons.edit),
            onPressed: () =>
                AppRoute.push<void>(context, ProjectFormPage(existing: project)),
          ),
          PopupMenuButton<String>(
            tooltip: 'More actions',
            icon: const Icon(AppIcons.more),
            onSelected: (v) {
              if (v == 'status') {
                _toggleCompleted(context, ref, project);
              } else if (v == 'delete') {
                _confirmDelete(context, ref);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'status',
                child: Row(
                  children: [
                    Icon(
                      isCompleted
                          ? AppIcons.undo
                          : AppIcons.checkCircleOutline,
                      size: AppIconSize.md,
                      color: context.ink,
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Text(isCompleted ? 'Re-open project' : 'Mark complete'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(AppIcons.delete,
                        size: AppIconSize.md, color: context.palette.dangerContent),
                    const SizedBox(width: AppSpacing.md),
                    Text('Delete',
                        style: TextStyle(color: context.palette.dangerContent)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: paymentsAsync.when(
        loading: () =>
            const DelayedVisible(
              child: Center(child: CircularProgressIndicator())),
        error: (e, _) => Center(child: Text('$e')),
        data: (payments) {
          final paidMinor =
              payments.fold(0, (s, p) => s + p.amountMinor);
          final remaining = project.totalAmountMinor - paidMinor;
          final progress =
              (paidMinor / project.totalAmountMinor).clamp(0.0, 1.0);
          final isDone = remaining <= 0;

          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, 0),
                sliver: SliverList.list(
                  children: [
              // ── Header card ───────────────────────────────────────────────
              Container(
                margin: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xxl),
                padding: const EdgeInsets.all(AppSpacing.xl),
                decoration: BoxDecoration(
                  color:
                      isCompleted ? context.palette.accentSoft : Colors.transparent,
                  border: Border.all(color: context.hairline),
                  borderRadius: BorderRadius.circular(AppRadii.card),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (catName != null)
                                Container(
                                  margin: const EdgeInsets.only(bottom: AppSpacing.tight),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                                  decoration: BoxDecoration(
                                    color: context.palette.accentSoft,
                                    borderRadius: BorderRadius.circular(AppRadii.pill),
                                  ),
                                  child: Text(catName,
                                      style: AppTextStyles.micro.copyWith(color: context.ink,
                                          fontWeight: FontWeight.w700)),
                                ),
                              Text(project.name,
                                  style: AppTextStyles.headline
                                      .copyWith(color: context.ink)),
                              if (project.description?.isNotEmpty == true)
                                Padding(
                                  padding: const EdgeInsets.only(top: AppSpacing.xs),
                                  child: Text(project.description!,
                                      style: AppTextStyles.body.copyWith(
                                          color: context.inkMuted)),
                                ),
                            ],
                          ),
                        ),
                        // Two different ideas: `isCompleted` is the user's
                        // explicit mark, `isDone` is purely "fully paid".
                        if (isCompleted || isDone)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.snug, vertical: AppSpacing.tight),
                            decoration: BoxDecoration(
                              color: isCompleted
                                  ? context.palette.accent
                                  : context.palette.accentSoft,
                              borderRadius: BorderRadius.circular(AppRadii.pill),
                            ),
                            child: Text(
                              isCompleted ? 'Completed' : 'Fully paid',
                              style: AppTextStyles.caption.copyWith(
                                  color: isCompleted
                                      ? context.palette.onAccentSoft
                                      : context.ink,
                                  fontWeight: FontWeight.w700),
                            ),
                          ),
                      ],
                    ),
                    if (project.endDate != null) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        '${formatShortDate(project.startDate)} → ${formatShortDate(project.endDate!)}',
                        style: AppTextStyles.caption
                            .copyWith(color: context.inkSubtle),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 8,
                        backgroundColor: context.hairline,
                        valueColor: AlwaysStoppedAnimation<Color>(
                            context.palette.accent),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _StatChip(
                          label: 'Total',
                          value: formatMoney(
                              project.totalAmountMinor, currency),
                          color: context.inkMuted,
                        ),
                        _StatChip(
                          label: 'Paid',
                          value: formatMoney(paidMinor, currency),
                          color: context.palette.accent,
                        ),
                        _StatChip(
                          label: isDone ? 'Extra' : 'Remaining',
                          value: formatMoney(remaining.abs(), currency),
                          color: isDone
                              ? context.palette.accent
                              : context.inkMuted,
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // ── Timeline ──────────────────────────────────────────────────
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Payment history',
                      style: AppTextStyles.title
                          .copyWith(color: context.ink)),
                  TextButton.icon(
                    onPressed: () =>
                        _showAddPaymentSheet(context, ref, project),
                    icon: const Icon(AppIcons.add, size: AppIconSize.dense),
                    label: const Text('Add'),
                    style: TextButton.styleFrom(
                      foregroundColor: context.palette.accent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),

                  if (payments.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxl),
                  child: Center(
                    child: Text(
                      'No payments yet',
                      style: AppTextStyles.body
                          .copyWith(color: context.inkMuted),
                    ),
                  ),
                )
                  ],
                ),
              ),
              // Lazy: only the visible payments are built.
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                sliver: SliverList.builder(
                  itemCount: payments.length,
                  itemBuilder: (context, i) => TimelineStep(
                    key: ValueKey(payments[i].id),
                    stepNumber: i + 1,
                    isLast: i == payments.length - 1 && isDone,
                    child: _PaymentCard(
                      payment: payments[i],
                      currency: currency,
                      onDelete: () => ref
                          .read(databaseProvider)
                          .deleteProjectPayment(payments[i].id),
                    ),
                  ),
                ),
              ),
              // Remaining step (if not done)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.navClearance),
                sliver: SliverToBoxAdapter(
                  child: !isDone && payments.isNotEmpty
                      ? _RemainingStep(remaining: remaining, currency: currency)
                      : null,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Flips the explicit completion mark. Reversible, so no confirm dialog —
  /// an Undo action on the snackbar instead. Payments are untouched.
  Future<void> _toggleCompleted(
      BuildContext context, WidgetRef ref, ProjectRow project) async {
    final wasCompleted = project.completedAt != null;
    final db = ref.read(databaseProvider);
    final messenger = ScaffoldMessenger.of(context);
    await db.setProjectCompleted(project.id, completed: !wasCompleted);
    if (!context.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(wasCompleted ? 'Project re-opened' : 'Project completed'),
        // Flutter keeps a snackbar with an action on screen until dismissed
        // unless told otherwise; this is a passing offer, not a decision.
        persist: false,
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () =>
              db.setProjectCompleted(project.id, completed: wasCompleted),
        ),
      ));
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await confirmDestructive(
      context,
      title: 'Delete project?',
      message: 'This will delete the project and all payment history.',
    );
    if (!ok) return;
    await ref.read(databaseProvider).deleteProject(initialProject.id);
    if (context.mounted) Navigator.of(context).pop();
  }
}

// ── Add Payment Sheet ─────────────────────────────────────────────────────────

Future<void> _showAddPaymentSheet(
    BuildContext context, WidgetRef ref, ProjectRow project) {
  return AppSheet.show(
      context,
      transparent: true,
      builder: (_) => _AddPaymentSheet(project: project),
  );
}

class _AddPaymentSheet extends ConsumerStatefulWidget {
  const _AddPaymentSheet({required this.project});
  final ProjectRow project;

  @override
  ConsumerState<_AddPaymentSheet> createState() => _AddPaymentSheetState();
}

class _AddPaymentSheetState extends ConsumerState<_AddPaymentSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late DateTime _paidAt;

  @override
  void initState() {
    super.initState();
    _paidAt = DateTime.now();
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final minor = int.parse(_amount.text) * 100;
    await ref.read(databaseProvider).addProjectPayment(
          projectId: widget.project.id,
          projectName: widget.project.name,
          projectCategoryId: widget.project.categoryId,
          amountMinor: minor,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          paidAt: _paidAt,
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    return GlassSheet(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xxxl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: AppSpacing.md),
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: context.hairline,
                      borderRadius: BorderRadius.circular(AppRadii.handle),
                    ),
                  ),
                ),
                Text('Add payment',
                    style: AppTextStyles.headline
                        .copyWith(color: context.ink)),
                const SizedBox(height: AppSpacing.xl),
                Text('Amount (${currency.code})',
                    style: AppTextStyles.caption
                        .copyWith(color: context.inkMuted)),
                const SizedBox(height: AppSpacing.sm),
                TextFormField(
                  controller: _amount,
                  autofocus: true,
                  style: AppTextStyles.amountInput.copyWith(color: context.ink),
                  decoration: InputDecoration(
                    prefixText: '${currency.symbol}  ',
                    hintText: '0',
                  ),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: false),
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: (v) {
                    final n = int.tryParse(v ?? '');
                    if (n == null || n <= 0) return 'Enter a valid amount';
                    return null;
                  },
                ),
                const SizedBox(height: AppSpacing.xl),
                Text('Note (optional)',
                    style: AppTextStyles.caption
                        .copyWith(color: context.inkMuted)),
                const SizedBox(height: AppSpacing.sm),
                TextFormField(
                  controller: _note,
                  decoration:
                      const InputDecoration(hintText: 'e.g. Second installment'),
                ),
                const SizedBox(height: AppSpacing.xl),
                Text('Date',
                    style: AppTextStyles.caption
                        .copyWith(color: context.inkMuted)),
                const SizedBox(height: AppSpacing.sm),
                InkWell(
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _paidAt,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                    );
                    if (picked != null && mounted) {
                      setState(() => _paidAt = picked);
                    }
                  },
                  borderRadius: BorderRadius.circular(AppRadii.inner),
                  child: Container(
                    height: 56,
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                    decoration: BoxDecoration(
                      border: Border.all(color: context.hairline),
                      borderRadius: BorderRadius.circular(AppRadii.inner),
                    ),
                    child: Row(
                      children: [
                        Icon(AppIcons.calendar,
                            size: AppIconSize.dense, color: context.inkSubtle),
                        const SizedBox(width: AppSpacing.md),
                        Text(formatShortDate(_paidAt),
                            style: AppTextStyles.body
                                .copyWith(color: context.ink)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.jumbo),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: context.palette.accent,
                    foregroundColor: context.palette.onAccent,
                  ),
                  onPressed: _save,
                  child: const Text('Save payment'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Timeline Widgets ──────────────────────────────────────────────────────────

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({
    required this.payment,
    required this.currency,
    required this.onDelete,
  });
  final ProjectPaymentRow payment;
  final CurrencyOption currency;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.cozy),
        decoration: BoxDecoration(
          border: Border.all(color: context.hairline),
          borderRadius: BorderRadius.circular(AppRadii.inner),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatMoney(payment.amountMinor, currency),
                    style: AppTextStyles.title.copyWith(color: context.ink),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    formatShortDate(payment.paidAt),
                    style: AppTextStyles.caption
                        .copyWith(color: context.inkMuted),
                  ),
                  if (payment.note?.isNotEmpty == true) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      payment.note!,
                      style: AppTextStyles.caption
                          .copyWith(color: context.inkSubtle),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              tooltip: 'Delete payment',
              icon: Icon(AppIcons.delete,
                  size: AppIconSize.dense, color: context.inkSubtle),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

class _RemainingStep extends StatelessWidget {
  const _RemainingStep({required this.remaining, required this.currency});
  final int remaining;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context) {
    return TimelineStep(
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.cozy),
          decoration: BoxDecoration(
            color: context.hairline.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(AppRadii.inner),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${formatMoney(remaining, currency)} remaining',
                style: AppTextStyles.body.copyWith(color: context.inkMuted),
              ),
              Text(
                'Tap "Add" to record next payment',
                style:
                    AppTextStyles.caption.copyWith(color: context.inkSubtle),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip(
      {required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: AppTextStyles.caption.copyWith(color: context.inkSubtle)),
        const SizedBox(height: AppSpacing.xxs),
        Text(value,
            style: AppTextStyles.title
                .copyWith(color: color, fontWeight: FontWeight.w700)),
      ],
    );
  }
}
