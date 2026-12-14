import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/tap_target.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/recycle_bin.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import '../../money/ui/money_common.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/large_title_scaffold.dart';

/// Settings → Recycle bin. Everything deleted in the last
/// [kBinRetention] days, newest first and grouped by the day it was deleted.
class RecycleBinPage extends ConsumerStatefulWidget {
  const RecycleBinPage({super.key});

  @override
  ConsumerState<RecycleBinPage> createState() => _RecycleBinPageState();
}

class _RecycleBinPageState extends ConsumerState<RecycleBinPage> {
  /// Rows being restored: kept in the list after the database row is gone so
  /// they can collapse instead of vanishing.
  final Map<String, TrashRow> _kept = {};
  final Set<String> _collapsed = {};

  Future<void> _restore(TrashRow row) async {
    if (_kept.containsKey(row.id)) return;
    final db = ref.read(databaseProvider);
    final island = ref.read(islandProvider.notifier);
    setState(() => _kept[row.id] = row);
    final result = await db.restoreFromBin(row.id);
    if (!mounted) return;
    if (!result.ok) {
      setState(() => _kept.remove(row.id));
      await showAppMessage(
        context,
        title: 'Can\'t restore yet',
        message: result.message ?? 'Could not restore',
      );
      return;
    }
    AppHaptics.success();
    island.showSaved('Restored · ${row.title}');
    setState(() => _collapsed.add(row.id));
    await Future<void>.delayed(AppMotion.med);
    if (!mounted) return;
    setState(() {
      _kept.remove(row.id);
      _collapsed.remove(row.id);
    });
  }

  Future<void> _empty(int count) async {
    final ok = await confirmDestructive(
      context,
      title: 'Empty the bin?',
      message:
          '$count ' '${count == 1 ? 'item' : 'items'} will be deleted for '
          'good. This can\'t be undone.',
      confirmLabel: 'Empty bin',
    );
    if (!ok || !mounted) return;
    await ref.read(databaseProvider).emptyBin();
  }

  static IconData _iconFor(String kind) => switch (kind) {
        'loan' || 'loanPayment' => AppIcons.loans,
        'project' || 'projectPayment' => AppIcons.projects,
        'category' => AppIcons.category,
        _ => AppIcons.receipt,
      };

  static String _kindLabel(String kind) => switch (kind) {
        'loan' => 'Loan',
        'loanPayment' => 'Repayment',
        'project' => 'Project',
        'projectPayment' => 'Project payment',
        'category' => 'Category',
        _ => 'Record',
      };

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final live = ref.watch(trashProvider).valueOrNull ?? const <TrashRow>[];
    final rows = <TrashRow>[
      ...live,
      for (final k in _kept.values)
        if (!live.any((r) => r.id == k.id)) k,
    ]..sort((a, b) => b.deletedAt.compareTo(a.deletedAt));

    final days = <DateTime, List<TrashRow>>{};
    for (final r in rows) {
      days.putIfAbsent(dayOf(r.deletedAt), () => []).add(r);
    }
    final today = dayOf(now);

    return LargeTitleScaffold(
      title: 'Recycle bin',
      backLabel: 'Settings',
      bottomPadding: AppSpacing.xxxl,
      actions: [
        if (live.isNotEmpty)
          CircleIconButton(
            icon: AppIcons.deleteSweep,
            tooltip: 'Empty bin',
            onPressed: () => _empty(live.length),
          ),
      ],
      slivers: [
        if (rows.isEmpty)
          const SliverToBoxAdapter(
            child: FadeIn(
              child: EmptyState(
                icon: AppIcons.delete,
                title: 'The bin is empty',
                message:
                    'Deleted records, loans, projects and categories wait here '
                    'for 30 days before they are removed for good.',
              ),
            ),
          )
        else
          SliverList.list(
            children: [
              for (final e in days.entries) ...[
                GroupedSection(
                  header: e.key == today ? 'Today' : formatDayHeader(e.key),
                  children: [
                    for (final r in e.value)
                      _CollapsingRow(
                        key: ValueKey(r.id),
                        collapsed: _collapsed.contains(r.id),
                        child: _BinRow(
                          row: r,
                          icon: _iconFor(r.kind),
                          kindLabel: _kindLabel(r.kind),
                          now: now,
                          onRestore: () => _restore(r),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxl),
              ],
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                child: Text(
                  'Items are removed for good after 30 days. Shared group '
                  'expenses and settlements are never kept here, because '
                  'they are deleted for everyone.',
                  style: AppTextStyles.caption
                      .copyWith(color: context.palette.labelSecondary),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Animates a row's height and opacity to nothing when [collapsed].
class _CollapsingRow extends StatelessWidget {
  const _CollapsingRow({super.key, required this.collapsed, required this.child});
  final bool collapsed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final d = AppMotion.resolve(context, AppMotion.med);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: collapsed ? 0 : 1),
      duration: d,
      curve: AppMotion.heightCurve,
      // The row keeps its own layout; only the slot around it shrinks.
      child: child,
      builder: (context, t, child) => ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: t.clamp(0.0, 1.0),
          child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
        ),
      ),
    );
  }
}

class _BinRow extends ConsumerWidget {
  const _BinRow({
    required this.row,
    required this.icon,
    required this.kindLabel,
    required this.now,
    required this.onRestore,
  });

  final TrashRow row;
  final IconData icon;
  final String kindLabel;
  final DateTime now;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final left = binDaysLeft(row, now);
    final leftText = left <= 0
        ? 'Removed today'
        : left == 1
            ? '1 day left'
            : '$left days left';
    final amount = row.amountMinor;
    final money = amount == null
        ? null
        : maskedMoney(
            amount, ref.watch(currencyProvider), ref.watch(balanceHiddenProvider));
    // The restore control sits beside the row, not inside it: AppListRow
    // merges its semantics into one node.
    return Row(
      children: [
        Expanded(
          child: AppListRow(
            leading: CategoryGlyph(icon: icon),
            title: row.title,
            detail: [kindLabel, ?money, leftText].join(' · '),
          ),
        ),
        TapTarget(
          onTap: onRestore,
          label: 'Restore ${row.title}',
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(AppIcons.undo, size: AppIconSize.sm, color: p.label),
                const SizedBox(width: AppSpacing.xs),
                Text('Restore',
                    style: AppTextStyles.button.copyWith(color: p.label)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
