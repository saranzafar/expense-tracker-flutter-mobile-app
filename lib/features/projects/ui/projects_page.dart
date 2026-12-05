import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/hero.dart';
import '../../../core/currency.dart';
import '../../../core/date_range.dart';
import '../../../core/formatters.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../shared/category_filter_sheet.dart';
import '../../shared/pill_chip.dart';
import '../../shared/app_sheet.dart';
import '../../shared/loading.dart';
import '../../shared/empty_state.dart';
import '../../../core/icons.dart';
import '../../../core/widgets/tap_target.dart';
import '../../../core/routes.dart';
import '../../shared/totals_strip.dart';
import 'project_detail_page.dart';
import 'project_form_page.dart';
import '../../../core/debounce.dart';
import '../../../core/search_text.dart';
import '../../search/data/search_providers.dart';
import '../../search/ui/searchable_app_bar.dart';

class ProjectsPage extends ConsumerStatefulWidget {
  const ProjectsPage({super.key});

  @override
  ConsumerState<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends ConsumerState<ProjectsPage>
    with AutomaticKeepAliveClientMixin, SingleTickerProviderStateMixin {
  @override
  bool get wantKeepAlive => true;

  // ── Scoped search ──────────────────────────────────────────────────────────
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _searchDebounce = Debouncer();
  late final AnimationController _searchAnim = AnimationController(
    vsync: this,
    duration: AppMotion.expand,
    reverseDuration: AppMotion.slow,
  );
  String? _query;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    _searchDebounce.dispose();
    _searchAnim.dispose();
    ref.read(searchBackInterceptorProvider.notifier).state = null;
    super.dispose();
  }

  void _openSearch() {
    _searchAnim.forward();
    ref.read(searchBackInterceptorProvider.notifier).state = _closeSearch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _closeSearch() {
    _searchFocus.unfocus();
    _searchAnim.reverse();
    ref.read(searchBackInterceptorProvider.notifier).state = null;
  }

  void _clearSearch() {
    _searchController.clear();
    _searchDebounce.cancel();
    setState(() => _query = null);
    _closeSearch();
  }

  void _setQuery(String raw) {
    final next = normalizeQuery(raw);
    if (next == _query) return;
    setState(() => _query = next);
  }

  /// Multi-select: empty means no category filter.
  Set<String> _categoryIds = {};
  DateRangeFilter _range = DateRangeFilter.all;
  ProjectStatusFilter _status = ProjectStatusFilter.ongoing;

  // "Active" means "differs from the defaults" — both new defaults must appear
  // here or a fresh launch shows the green dot permanently.
  bool get _hasActiveFilters =>
      _categoryIds.isNotEmpty ||
      _range != DateRangeFilter.all ||
      _status != ProjectStatusFilter.ongoing;

  void _openFilterSheet() {
    AppSheet.show(
      context,
      transparent: true,
      builder: (_) => _ProjectFilterSheet(
        initialCategoryIds: _categoryIds,
        initialRange: _range,
        initialStatus: _status,
        onChanged: (categoryIds, range, status) {
          setState(() {
            _categoryIds = categoryIds;
            _range = range;
            _status = status;
          });
        },
        onReset: () => setState(() {
          _categoryIds = {};
          _range = DateRangeFilter.all;
          _status = ProjectStatusFilter.ongoing;
        }),
      ),
    );
  }

  List<ProjectRow> _applyFilters(List<ProjectRow> all) {
    // Null range = no date bound at all (the "All" chip).
    final resolved = _range.resolveOrNull(DateTime.now());
    final q = normalizeQuery(_query)?.toLowerCase();
    return all.where((p) {
      if (_categoryIds.isNotEmpty && !_categoryIds.contains(p.categoryId)) {
        return false;
      }
      switch (_status) {
        case ProjectStatusFilter.ongoing:
          if (p.completedAt != null) return false;
        case ProjectStatusFilter.completed:
          if (p.completedAt == null) return false;
        case ProjectStatusFilter.all:
          break;
      }
      if (resolved != null &&
          (p.startDate.isBefore(resolved.start) ||
              p.startDate.isAfter(resolved.end))) {
        return false;
      }
      if (q != null &&
          !'${p.name} ${p.description ?? ''}'.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // Deep-link from global search. Uses `watch`, not `listen`: the shell's
    // PageView builds pages lazily, so a page that had never been built yet
    // would miss the change entirely — `listen` only fires on transitions
    // observed while already listening. Applying post-frame (setState is
    // illegal during build) and clearing the provider makes this run once.
    final pending = ref.watch(pendingSearchProvider);
    if (pending != null && pending.tab == 3) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _query = pending.query;
          _searchController.text = pending.query;
          if (pending.categoryId != null) _categoryIds = {pending.categoryId!};
        });
        _searchAnim.value = 1;
        ref.read(searchBackInterceptorProvider.notifier).state = _closeSearch;
        ref.read(pendingSearchProvider.notifier).state = null;
      });
    }

    final projectsAsync = ref.watch(projectsProvider);
    final currency = ref.watch(currencyProvider);
    final received =
        ref.watch(receivedByProjectProvider).valueOrNull ?? const {};
    final cats = ref.watch(categoriesProvider).valueOrNull ?? const [];

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: SearchableAppBar(
        title: 'Projects',
        animation: _searchAnim,
        controller: _searchController,
        focusNode: _searchFocus,
        query: _query,
        onQueryChanged: (raw) =>
            _searchDebounce(() => mounted ? _setQuery(raw) : null),
        onSubmitted: (raw) => _searchDebounce.flush(() => _setQuery(raw)),
        onOpen: _openSearch,
        onClose: _closeSearch,
        onClear: _clearSearch,
        actions: [
          IconButton(
            tooltip: 'Filter',
            onPressed: _openFilterSheet,
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(AppIcons.filter),
                if (_hasActiveFilters)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: context.palette.label,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Add project',
            icon: const Icon(AppIcons.add),
            onPressed: () =>
                AppRoute.push<void>(context, const ProjectFormPage()),
          ),
        ],
      ),
      body: HeroScope(
        name: 'projects',
        child: SafeArea(
        // top: false — the list applies the inset itself as padding, so
        // cards scroll *under* the bar instead of stopping below it.
        top: false,
        bottom: false,
        child: RefreshIndicator(
          color: context.palette.label,
          onRefresh: () async {
            ref.invalidate(projectsProvider);
            ref.invalidate(receivedByProjectProvider);
            await ref.read(projectsProvider.future);
          },
          child: XSwitcher(
          child: projectsAsync.when(
            loading: () => const DelayedVisible(
                key: ValueKey('proj-loading'),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.md, AppSpacing.xl, 0),
                  child: SkeletonRows(rows: 4),
                )),
            error: (e, _) =>
                Center(key: const ValueKey('proj-error'), child: Text('$e')),
            data: (all) {
              final items = _applyFilters(all);
              if (all.isEmpty) {
                return EmptyState(
                  icon: AppIcons.projects,
                  title: 'No projects yet',
                  message: 'Track a project budget and its payments.',
                  actionLabel: 'New project',
                  onAction: () => AppRoute.push(
                      context, const ProjectFormPage(), modal: true),
                ).scrollable(context);
              }
              if (items.isEmpty) {
                return EmptyState(
                  icon: _query != null
                      ? AppIcons.noResults
                      : AppIcons.noFilterMatch,
                  title: _query != null
                      ? 'No projects match "$_query"'
                      : 'No projects match',
                  message: 'Try adjusting your filters.',
                ).scrollable(context);
              }
              final budget =
                  items.fold<int>(0, (s, p) => s + p.totalAmountMinor);
              final receivedTotal = items.fold<int>(
                  0, (s, p) => s + (received[p.id] ?? 0));
              final remaining = budget - receivedTotal;
              return ListView.builder(
                key: const ValueKey('proj-list'),
                physics: const AlwaysScrollableScrollPhysics(),
                // Status bar inset *plus* the toolbar: cards still scroll under
                // the glass bar, but at rest the first one clears it.
                padding: EdgeInsets.only(
                    top: MediaQuery.paddingOf(context).top + kToolbarHeight,
                    bottom: AppSpacing.navClearance),
                itemCount: items.length + 1,
                itemBuilder: (_, i) {
                  if (i == 0) {
                    return SummaryBoard(
                      left: BoardStat(
                        icon: AppIcons.wallet,
                        color: context.ink,
                        label: 'Budget',
                        value: formatMoney(budget, currency),
                      ),
                      middle: BoardStat(
                        icon: AppIcons.income,
                        color: context.palette.positive,
                        label: 'Received',
                        value: formatMoney(receivedTotal, currency),
                      ),
                      rightLabel: 'Remaining',
                      rightValue: formatMoney(remaining, currency),
                      rightColor: remaining <= 0
                          ? context.palette.positive
                          : context.ink,
                      padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.md, AppSpacing.xl, AppSpacing.xs),
                    );
                  }
                  final project = items[i - 1];
                  // Paid comes from the page's existing grouped-sum stream —
                  // no per-card subscription, and it can never disagree with
                  // the summary board above.
                  final catName = cats
                      .where((c) => c.id == project.categoryId)
                      .map((c) => c.name)
                      .firstOrNull;
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.tight, AppSpacing.xl, AppSpacing.tight),
                    child: FadeIn(
                      key: ValueKey(project.id),
                      child: _CardShell(
                        project: project,
                        catName: catName,
                        currency: currency,
                        paidMinor: received[project.id] ?? 0,
                        onTap: () => AppRoute.push<void>(
                          context,
                          ProjectDetailPage(initialProject: project),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
          ),
        ),
        ),
      ),
    );
  }
}

// ── Project card ──────────────────────────────────────────────────────────────

class _CardShell extends StatelessWidget {
  const _CardShell({
    required this.project,
    required this.catName,
    required this.onTap,
    required this.currency,
    required this.paidMinor,
  });
  final ProjectRow project;
  final String? catName;
  final VoidCallback onTap;
  final CurrencyOption currency;
  final int paidMinor;

  @override
  Widget build(BuildContext context) {
    // Guard the divide: a zero-budget project would yield NaN and trip
    // LinearProgressIndicator's assert.
    final progress = project.totalAmountMinor > 0
        ? (paidMinor / project.totalAmountMinor).clamp(0.0, 1.0)
        : 0.0;
    final isDone = paidMinor >= project.totalAmountMinor;
    final remaining = project.totalAmountMinor - paidMinor;
    final remainingLabel = remaining > 0
        ? '${formatMoney(remaining, currency)} remaining'
        : remaining == 0
            ? 'Fully paid'
            : '${formatMoney(-remaining, currency)} extra';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.card),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.roomy),
        decoration: BoxDecoration(
          color: context.cardSurface,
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
                      Text(project.name,
                          style: AppTextStyles.rowTitle
                              .copyWith(color: context.ink),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      if (project.description?.isNotEmpty == true) ...[
                        const SizedBox(height: AppSpacing.xxs),
                        Text(project.description!,
                            style: AppTextStyles.caption
                                .copyWith(color: context.inkMuted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ],
                    ],
                  ),
                ),
                if (catName != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: context.palette.fill,
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                    child: Text(catName!,
                        style: AppTextStyles.micro.copyWith(color: context.ink,
                            fontWeight: FontWeight.w600)),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.cozy),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: context.hairline,
                valueColor:
                    AlwaysStoppedAnimation<Color>(context.palette.label),
              ),
            ),
            const SizedBox(height: AppSpacing.snug),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${formatMoney(paidMinor, currency)} paid',
                  style: AppTextStyles.caption.copyWith(
                      color: isDone ? context.palette.positive : context.inkMuted),
                ),
                Text(
                  'of ${formatMoney(project.totalAmountMinor, currency)}',
                  style: AppTextStyles.caption
                      .copyWith(color: context.inkMuted),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            // Right-aligned so it reads as a continuation of "of <total>".
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                remainingLabel,
                style: AppTextStyles.micro.copyWith(color: remaining <= 0 ? context.palette.positive : context.inkMuted,
                  fontWeight: FontWeight.w600),
              ),
            ),
            if (project.endDate != null) ...[
              const SizedBox(height: AppSpacing.tight),
              Text(
                '${formatShortDate(project.startDate)} → ${formatShortDate(project.endDate!)}',
                style: AppTextStyles.micro.copyWith(color: context.inkMuted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Filter sheet ──────────────────────────────────────────────────────────────

class _ProjectFilterSheet extends ConsumerStatefulWidget {
  const _ProjectFilterSheet({
    required this.initialCategoryIds,
    required this.initialRange,
    required this.initialStatus,
    required this.onChanged,
    required this.onReset,
  });
  final Set<String> initialCategoryIds;
  final DateRangeFilter initialRange;
  final ProjectStatusFilter initialStatus;
  final void Function(Set<String>, DateRangeFilter, ProjectStatusFilter)
      onChanged;
  final VoidCallback onReset;

  @override
  ConsumerState<_ProjectFilterSheet> createState() =>
      _ProjectFilterSheetState();
}

class _ProjectFilterSheetState extends ConsumerState<_ProjectFilterSheet> {
  late Set<String> _categoryIds;
  late DateRangeFilter _quickRange;
  late ProjectStatusFilter _status;
  bool _isCustom = false;
  DateTime? _customStart;
  DateTime? _customEnd;

  @override
  void initState() {
    super.initState();
    _categoryIds = {...widget.initialCategoryIds};
    _status = widget.initialStatus;
    if (isCustomRange(widget.initialRange)) {
      _isCustom = true;
      final r = widget.initialRange.resolve(DateTime.now());
      _customStart = r.start;
      _customEnd = r.end;
      _quickRange = DateRangeFilter.all;
    } else {
      _quickRange = widget.initialRange;
    }
  }

  DateRangeFilter get _effectiveRange {
    if (_isCustom && _customStart != null && _customEnd != null) {
      return DateRangeFilter.custom(_customStart!, _customEnd!);
    }
    return _quickRange;
  }

  bool get _hasActiveFilters =>
      _categoryIds.isNotEmpty ||
      _isCustom ||
      _quickRange != DateRangeFilter.all ||
      _status != ProjectStatusFilter.ongoing;

  void _notify() =>
      widget.onChanged(_categoryIds, _effectiveRange, _status);

  void _reset() {
    setState(() {
      _categoryIds = {};
      _status = ProjectStatusFilter.ongoing;
      _quickRange = DateRangeFilter.all;
      _isCustom = false;
      _customStart = null;
      _customEnd = null;
    });
    widget.onReset();
  }

  Future<void> _pickDate({required bool isStart}) async {
    final now = DateTime.now();
    final initial = isStart
        ? (_customStart ?? now)
        : (_customEnd ?? _customStart ?? now);
    final firstDate =
        isStart ? DateTime(2020) : (_customStart ?? DateTime(2020));

    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(now) ? now : initial,
      firstDate: firstDate,
      lastDate: DateTime(2040),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _customStart = picked;
        if (_customEnd != null && _customEnd!.isBefore(picked)) {
          _customEnd = null;
        }
      } else {
        _customEnd = picked;
      }
    });
    _notify();
  }

  @override
  Widget build(BuildContext context) {

    return GlassSheet(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xxxl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Drag handle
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

              // Title + reset
              Row(
                children: [
                  Text('Filter Projects',
                      style: AppTextStyles.headline
                          .copyWith(color: context.ink)),
                  const Spacer(),
                  AnimatedOpacity(
                    opacity: _hasActiveFilters ? 1.0 : 0.0,
                    duration: AppMotion.fast,
                    child: TapTarget(
                      onTap: _hasActiveFilters ? _reset : null,
                      label: 'Reset filters',
                      child: Container(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        decoration: BoxDecoration(
                          color: context.hairline,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(AppIcons.refresh,
                            size: AppIconSize.dense, color: context.ink),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xxl),

              // ── Status ────────────────────────────────────────────────────
              _sectionLabel('Status'),
              const SizedBox(height: AppSpacing.snug),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final (label, value) in const [
                    ('All', ProjectStatusFilter.all),
                    ('Ongoing', ProjectStatusFilter.ongoing),
                    ('Completed', ProjectStatusFilter.completed),
                  ])
                    PillChip(
                      label: label,
                      selected: _status == value,
                      onTap: () {
                        setState(() => _status = value);
                        _notify();
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xl),

              // ── Category ──────────────────────────────────────────────────
              CategoryFilterSection(
                selected: _categoryIds,
                hint: 'e.g. Construction, IT',
                onChanged: (ids) {
                  setState(() => _categoryIds = ids);
                  _notify();
                },
              ),

              // ── Date range ────────────────────────────────────────────────
              const SizedBox(height: AppSpacing.xl),
              _sectionLabel('Start Date Range'),
              const SizedBox(height: AppSpacing.snug),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  PillChip(
                    label: 'All',
                    selected: !_isCustom && _quickRange == DateRangeFilter.all,
                    onTap: () {
                      setState(() {
                        _isCustom = false;
                        _quickRange = DateRangeFilter.all;
                      });
                      _notify();
                    },
                  ),
                  PillChip(
                    label: '1W',
                    selected:
                        !_isCustom && _quickRange == DateRangeFilter.week,
                    onTap: () {
                      setState(() {
                        _isCustom = false;
                        _quickRange = DateRangeFilter.week;
                      });
                      _notify();
                    },
                  ),
                  PillChip(
                    label: '1M',
                    selected:
                        !_isCustom && _quickRange == DateRangeFilter.month,
                    onTap: () {
                      setState(() {
                        _isCustom = false;
                        _quickRange = DateRangeFilter.month;
                      });
                      _notify();
                    },
                  ),
                  PillChip(
                    label: '1Y',
                    selected:
                        !_isCustom && _quickRange == DateRangeFilter.year,
                    onTap: () {
                      setState(() {
                        _isCustom = false;
                        _quickRange = DateRangeFilter.year;
                      });
                      _notify();
                    },
                  ),
                  PillChip(
                    label: 'Custom',
                    selected: _isCustom,
                    onTap: () {
                      setState(() => _isCustom = !_isCustom);
                      _notify();
                    },
                  ),
                ],
              ),

              // Custom date pickers
              AnimatedSize(
                duration: AppMotion.med,
                curve: AppMotion.enter,
                alignment: Alignment.topCenter,
                child: _isCustom
                    ? Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.md),
                        child: Row(
                          children: [
                            Expanded(
                              child: _DateTile(
                                label: 'From',
                                date: _customStart,
                                onTap: () => _pickDate(isStart: true),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: _DateTile(
                                label: 'To',
                                date: _customEnd,
                                onTap: () => _pickDate(isStart: false),
                              ),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),

              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String text) =>
      Text(text, style: AppTextStyles.rowTitle.copyWith(color: context.ink));
}

class _DateTile extends StatelessWidget {
  const _DateTile(
      {required this.label, required this.date, required this.onTap});
  final String label;
  final DateTime? date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.cozy, vertical: AppSpacing.md),
        decoration: BoxDecoration(
          border: Border.all(color: context.hairline),
          borderRadius: BorderRadius.circular(AppRadii.chip),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: AppTextStyles.micro.copyWith(color: context.inkMuted)),
            const SizedBox(height: AppSpacing.xs),
            Row(
              children: [
                Icon(AppIcons.calendar,
                    size: AppIconSize.xs, color: context.inkSubtle),
                const SizedBox(width: AppSpacing.tight),
                Text(
                  date != null ? formatShortDate(date!) : 'Select',
                  style: AppTextStyles.body.copyWith(
                      color: date != null ? context.ink : context.inkSubtle),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
