import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/icons.dart';
import '../../../core/report_model.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/progress_rail.dart';
import '../../../core/widgets/rolling_money.dart' show kHiddenAmountMask;
import '../../../data/settings_repo.dart';
import '../../shared/empty_state.dart';
import '../../shared/family_drawer.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/loading.dart';
import '../../shared/stat_tile.dart';
import '../data/report_actions.dart';

/// A light report for the tab that opened it, on that tab's current filter:
/// totals, top categories, top people, this period against the last, and an
/// "Export PDF" button.
///
/// [load] builds the model from the filter values the screen holds, so the
/// numbers are the ones on the screen. Money is masked while "Hide amounts"
/// is on; the PDF always carries real amounts and the sheet says so.
Future<void> showReportSheet(
  BuildContext context, {
  required String title,
  required Future<ReportModel> Function(WidgetRef ref) load,
}) {
  // Not disposed: the card is still on screen while it animates out.
  final model = ValueNotifier<ReportModel?>(null);
  final busy = ValueNotifier<bool>(false);
  return showFamilyDrawer<void>(
    context,
    semanticsLabel: title,
    steps: [
      FamilyDrawerStep<void>(
        title: title,
        builder: (context, c) => _ReportBody(load: load, model: model),
        actions: (context, c) => _ExportButton(model: model, busy: busy),
      ),
    ],
  );
}

class _ReportBody extends ConsumerStatefulWidget {
  const _ReportBody({required this.load, required this.model});

  final Future<ReportModel> Function(WidgetRef ref) load;
  final ValueNotifier<ReportModel?> model;

  @override
  ConsumerState<_ReportBody> createState() => _ReportBodyState();
}

class _ReportBodyState extends ConsumerState<_ReportBody> {
  late final Future<ReportModel> _future = widget.load(ref).then((m) {
    widget.model.value = m;
    return m;
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ReportModel>(
      future: _future,
      builder: (context, snap) {
        final m = snap.data;
        if (m != null) return ReportView(model: m);
        if (snap.hasError) {
          return const EmptyState(
            icon: AppIcons.errorOutline,
            title: "Couldn't build the report",
            message: 'Your data is safe on this phone. Try again.',
            compact: true,
          );
        }
        return const DelayedVisible(child: SkeletonRows(rows: 4));
      },
    );
  }
}

/// The report's content. Public so a test can pump it with a plain model.
class ReportView extends ConsumerWidget {
  const ReportView({super.key, required this.model});

  final ReportModel model;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final hidden = ref.watch(balanceHiddenProvider);
    String money(String text) => hidden ? kHiddenAmountMask : text;
    Color tone(ReportTone t) => switch (t) {
      ReportTone.positive => p.positive,
      ReportTone.negative => p.negative,
      ReportTone.neutral => p.label,
    };

    Widget statPair(ReportStat a, ReportStat? b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _stat(a, money, tone)),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: b == null ? const SizedBox() : _stat(b, money, tone)),
      ],
    );

    final stats = model.stats;
    return Column(
      key: const ValueKey('report-view'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          [
            if (model.periodLabel.isNotEmpty) model.periodLabel,
            if (model.filterSummary.isEmpty)
              'No filters'
            else
              ...model.filterSummary,
          ].join('  ·  '),
          style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
        ),
        const SizedBox(height: AppSpacing.md),
        for (var i = 0; i < stats.length; i += 2) ...[
          if (i > 0) const SizedBox(height: AppSpacing.md),
          statPair(stats[i], i + 1 < stats.length ? stats[i + 1] : null),
        ],
        for (final c in model.comparisons) ...[
          const SizedBox(height: AppSpacing.md),
          _ComparisonRow(c: c, money: money),
        ],
        if (model.categories.isNotEmpty)
          _BarsSection(
            title: model.categoriesTitle,
            bars: model.categories,
            money: money,
          ),
        if (model.people.isNotEmpty)
          _BarsSection(
            title: model.peopleTitle,
            bars: model.people,
            money: money,
          ),
        const SizedBox(height: AppSpacing.lg),
        Text(
          hidden
              ? '${model.rowCount} rows in the PDF. Amounts are hidden here; '
                    'the PDF shows them.'
              : '${model.rowCount} rows in the PDF.',
          style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
        ),
      ],
    );
  }

  Widget _stat(
    ReportStat s,
    String Function(String) money,
    Color Function(ReportTone) tone,
  ) => StatTile(
    label: s.label,
    value: s.isCount ? s.text : money(s.text),
    valueColor: tone(s.tone),
  );
}

class _ComparisonRow extends StatelessWidget {
  const _ComparisonRow({required this.c, required this.money});

  final ReportComparison c;
  final String Function(String) money;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pct = c.deltaPercent;
    final change = pct == null
        ? 'no earlier data'
        : '${pct > 0 ? '+' : ''}$pct%';
    return Container(
      decoration: groupedCardDecoration(p),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              '${c.label}: ${money(c.currentText)}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.rowTitle.copyWith(color: p.label),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            flex: 2,
            child: Text(
              'vs ${money(c.previousText)} before · $change',
              textAlign: TextAlign.end,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

/// A titled list of bars. The bar is ink: a hue per category would be a
/// second meaning for colour in an app where colour already says money
/// direction. (If a category colour token lands, pass it as [ProgressRail.color]
/// here and nowhere else.)
class _BarsSection extends StatelessWidget {
  const _BarsSection({
    required this.title,
    required this.bars,
    required this.money,
  });

  final String title;
  final List<ReportBar> bars;
  final String Function(String) money;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: AppTextStyles.rowTitle.copyWith(color: p.label)),
          const SizedBox(height: AppSpacing.sm),
          for (final b in bars)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Semantics(
                container: true,
                label:
                    '${b.label}, ${money(b.text)}, ${(b.share * 100).round()} percent',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            b.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.rowDetail.copyWith(
                              color: p.label,
                            ),
                          ),
                        ),
                        Text(
                          '${money(b.text)} · ${(b.share * 100).round()}%',
                          style: AppTextStyles.rowDetail.copyWith(
                            color: p.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    ProgressRail(
                      value: b.share,
                      thickness: AppSpacing.xs,
                      animateOnMount: false,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ExportButton extends ConsumerWidget {
  const _ExportButton({required this.model, required this.busy});

  final ValueNotifier<ReportModel?> model;
  final ValueNotifier<bool> busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final island = ref.read(islandProvider.notifier);
    return ListenableBuilder(
      listenable: Listenable.merge([model, busy]),
      builder: (context, _) {
        final m = model.value;
        final enabled = m != null && !busy.value;
        return FilledButton.icon(
          onPressed: enabled
              ? () async {
                  busy.value = true;
                  try {
                    await shareReportPdf(m);
                  } catch (_) {
                    island.showError(
                      AppIcons.errorOutline,
                      "Couldn't make the PDF",
                    );
                  } finally {
                    busy.value = false;
                  }
                }
              : null,
          icon: Icon(AppIcons.pdf, size: AppIconSize.dense),
          label: Text(busy.value ? 'Making PDF…' : 'Export PDF'),
          style: FilledButton.styleFrom(
            backgroundColor: p.primary,
            foregroundColor: p.onPrimary,
            disabledBackgroundColor: p.fill,
            disabledForegroundColor: p.labelTertiary,
            minimumSize: const Size.fromHeight(AppSpacing.tapTarget),
            textStyle: AppTextStyles.button,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.inner),
            ),
            elevation: 0,
          ),
        );
      },
    );
  }
}
