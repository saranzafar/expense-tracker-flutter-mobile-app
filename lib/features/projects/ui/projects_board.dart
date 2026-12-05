import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formatters.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import '../../money/ui/money_common.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped_section.dart';
import '../../shared/loading.dart';
import '../../shared/money.dart';
import '../../shared/stat_tile.dart';
import '../data/project_providers.dart';
import 'project_detail_page.dart';
import 'project_form_page.dart';
import 'project_widgets.dart';

/// The Projects half of the Money tab: "To receive" / "Received" tiles, then
/// ongoing projects (overdue first) and delivered ones.
///
/// Each project is a two-line row with a segmented payment bar and a state
/// chip from `completedAt` (audit fix #13: the old 220dp card ignored
/// completion, so delivered and paid looked the same).
class ProjectsBoard extends ConsumerWidget {
  const ProjectsBoard({super.key, this.query});

  /// Normalised search text, or null. Matches name and description.
  final String? query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final projectsAsync = ref.watch(projectsProvider);
    final received =
        ref.watch(receivedByProjectProvider).valueOrNull ?? const {};
    final now = ref.watch(clockProvider)();

    if (projectsAsync.hasError) {
      return Padding(
        key: const ValueKey('projects-error'),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        child: EmptyState(
          icon: AppIcons.errorOutline,
          title: "Couldn't load your projects",
          message: 'Your data is safe on this phone. Try again.',
          actionLabel: 'Retry',
          onAction: () => ref.invalidate(projectsProvider),
          compact: true,
        ),
      );
    }
    if (!projectsAsync.hasValue) {
      return const DelayedVisible(
        key: ValueKey('projects-loading'),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          child: SkeletonRows(rows: 4),
        ),
      );
    }

    final all = projectsAsync.value!;
    if (all.isEmpty) {
      return Padding(
        key: const ValueKey('projects-empty'),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.xxl,
          AppSpacing.lg,
          0,
        ),
        child: EmptyState(
          icon: AppIcons.projects,
          title: 'No projects yet',
          message: 'Track a project budget and the payments against it.',
          actionLabel: 'New project',
          onAction: () => AppRoute.push<void>(context, const ProjectFormPage()),
          compact: true,
        ),
      );
    }

    final needle = query?.toLowerCase();
    final shown = needle == null
        ? all
        : all
              .where(
                (x) => '${x.name} ${x.description ?? ''}'
                    .toLowerCase()
                    .contains(needle),
              )
              .toList();

    ProjectState stateOf(ProjectRow x) =>
        projectState(completedAt: x.completedAt, endDate: x.endDate, now: now);
    final ongoing =
        [
          for (final x in shown)
            if (stateOf(x) != ProjectState.delivered) x,
        ]..sort((a, b) {
          final ao = stateOf(a) == ProjectState.overdue;
          final bo = stateOf(b) == ProjectState.overdue;
          if (ao != bo) return ao ? -1 : 1;
          return 0; // keep newest-first from the query
        });
    final delivered = [
      for (final x in shown)
        if (stateOf(x) == ProjectState.delivered) x,
    ];

    // Tiles cover every project, not just the matches: search narrows rows.
    var toReceive = 0, got = 0;
    for (final x in all) {
      final r = received[x.id] ?? 0;
      got += r;
      final left = x.totalAmountMinor - r;
      if (left > 0) toReceive += left;
    }
    final openCount = all.where((x) => x.completedAt == null).length;

    return Column(
      key: const ValueKey('projects-board'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: StatTile(
                  label: 'To receive',
                  valueWidget: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: AppRollingMoney(
                      minor: toReceive,
                      style: AppTextStyles.title,
                      color: toReceive > 0 ? p.positive : p.label,
                      semanticsPrefix: 'Still to receive',
                    ),
                  ),
                  note: '$openCount ongoing',
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: StatTile(
                  label: 'Received',
                  valueWidget: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: AppRollingMoney(
                      minor: got,
                      style: AppTextStyles.title,
                      semanticsPrefix: 'Received',
                    ),
                  ),
                  note:
                      '${all.length} '
                      '${all.length == 1 ? 'project' : 'projects'}',
                ),
              ),
            ],
          ),
        ),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xl,
              AppSpacing.lg,
              0,
            ),
            child: EmptyState(
              icon: AppIcons.noResults,
              title: 'No projects match "$query"',
              message: 'Try a different name or note.',
              compact: true,
            ),
          ),
        if (ongoing.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          GroupedSection(
            header: 'Ongoing',
            children: [
              for (final x in ongoing)
                ProjectRowTile(
                  key: ValueKey(x.id),
                  project: x,
                  receivedMinor: received[x.id] ?? 0,
                  state: stateOf(x),
                ),
            ],
          ),
        ],
        if (delivered.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xl),
          GroupedSection(
            header: 'Delivered',
            children: [
              for (final x in delivered)
                ProjectRowTile(
                  key: ValueKey(x.id),
                  project: x,
                  receivedMinor: received[x.id] ?? 0,
                  state: ProjectState.delivered,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// One project: glyph, name, "received of total · due" and the state chip,
/// with the segmented payment bar under the text.
class ProjectRowTile extends ConsumerWidget {
  const ProjectRowTile({
    super.key,
    required this.project,
    required this.receivedMinor,
    required this.state,
  });

  final ProjectRow project;
  final int receivedMinor;
  final ProjectState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final catName = ref.watch(
      categoryMapProvider.select((m) => m[project.categoryId]?.name),
    );
    final amounts =
        ref.watch(
          projectPaymentAmountsProvider.select(
            (a) => a.valueOrNull?[project.id],
          ),
        ) ??
        const <int>[];

    final end = project.endDate;
    final detail = [
      '${maskedMoney(receivedMinor, currency, hidden)} of '
          '${maskedMoney(project.totalAmountMinor, currency, hidden)}',
      if (end != null && state != ProjectState.delivered)
        'due ${formatShortDate(end)}',
    ].join(' · ');

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppListRow(
          leading: catName == null
              ? const CategoryGlyph(icon: AppIcons.projects)
              : CategoryGlyph(name: catName),
          title: project.name,
          detail: detail,
          detailColor: state == ProjectState.overdue
              ? context.palette.negative
              : null,
          trailing: ProjectStateChip(state: state),
          onTap: () => AppRoute.push<void>(
            context,
            ProjectDetailPage(initialProject: project),
          ),
        ),
        Padding(
          padding: const EdgeInsetsDirectional.only(
            start: kGroupedDividerIndent,
            end: AppSpacing.md,
            bottom: AppSpacing.snug,
          ),
          child: SegmentedPaymentBar(
            amounts: amounts,
            totalMinor: project.totalAmountMinor,
          ),
        ),
      ],
    );
  }
}
