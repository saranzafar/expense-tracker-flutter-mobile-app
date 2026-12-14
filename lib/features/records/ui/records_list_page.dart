import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/date_range.dart';
import '../../../core/debounce.dart';
import '../../../core/formatters.dart';
import '../../../core/hero.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/routes.dart';
import '../../../core/search_text.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/rolling_money.dart';
import '../../../core/widgets/swipe_action_row.dart';
import '../../../data/activity_filter.dart';
import '../../../data/database.dart';
import '../../../data/filters.dart';
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../../data/settings_repo.dart';
import '../../../shell/home_shell.dart';
import '../../groups/ui/group_detail_page.dart';
import '../../search/data/search_providers.dart';
import '../../search/ui/searchable_app_bar.dart';
import '../../reports/data/report_loaders.dart';
import '../../reports/ui/report_sheet.dart';
import '../../shared/bin_restore.dart';
import '../../shared/category_filter_sheet.dart';
import '../../shared/empty_state.dart';
import '../../shared/filters/filter_drawer.dart';
import '../../shared/filters/filter_widgets.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/loading.dart';
import '../../shared/money.dart';
import '../../shared/pill_chip.dart';
import '../../shared/section_header.dart';
import '../data/activity_data.dart';
import '../widgets/record_tile.dart';
import 'add_record_sheet.dart';
import 'record_form_page.dart';

/// The inline panel the filter toolbar has open, if any. Date and type are the
/// two quick ones; everything else lives in the filter drawer.
enum _Panel { range, type }

/// The Activity tab: income, expense and (opt-in) loan rows, filtered by a
/// toolbar (a Filters chip that opens the shared drawer, plus date range and
/// type panels that open inline), a summary strip, and rows grouped under
/// sticky day headers.
///
/// **Opening it filtered.** Two ways, same [ActivityFilter] value:
///  * as the shell tab — `ref.read(activityFilterProvider.notifier)
///    .request(ActivityFilter(...))` and switch to the tab. The page applies
///    it once (consume) and keeps whatever the user changes afterwards;
///  * as a pushed page — `RecordsListPage(initialFilter: ...)`.
/// A null field leaves that part of the filter at its default; the default
/// range is the current calendar month ([activityThisMonth]).
class RecordsListPage extends ConsumerStatefulWidget {
  const RecordsListPage({super.key, this.initialFilter});

  final ActivityFilter? initialFilter;

  @override
  ConsumerState<RecordsListPage> createState() => _RecordsListPageState();
}

class _RecordsListPageState extends ConsumerState<RecordsListPage>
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

  /// Held because `ref` is already unusable by the time dispose() runs.
  late final StateController<VoidCallback?> _backInterceptor;

  /// Last good data, kept so an autoDispose reload doesn't flash a spinner on
  /// every keystroke.
  List<RecordRow>? _lastItems;
  RecordsTotals? _lastTotals;

  // ── Filters ────────────────────────────────────────────────────────────────
  RecordsFilter _filter = RecordsFilter.all;

  /// The calendar month the page was opened in. Not "the last 30 days": a
  /// month can be named ("Nothing in December"), a rolling window can't.
  final DateRangeFilter _defaultRange = activityThisMonth(DateTime.now());
  late DateRangeFilter _range = _defaultRange;

  /// A Set, not a single id: categories are multi-select. Empty == no
  /// category filter. Passed to keys through [categoryKey], which sorts.
  Set<String> _categoryIds = {};
  RecordSort _sort = RecordSort.newest;

  /// Inclusive amount bounds in minor units, or null.
  int? _minAmount;
  int? _maxAmount;
  _Panel? _panel;

  /// Bumped when a committed swipe turns out to be refused, so the collapsed
  /// row is rebuilt fresh rather than left at zero height.
  int _swipeEpoch = 0;

  // Pagination
  static const _pageSize = 50;
  int _limit = _pageSize;
  // Last emitted count, so the scroll listener can decide whether to fetch
  // more without a setState.
  int _lastCount = 0;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _backInterceptor = ref.read(searchBackInterceptorProvider.notifier);
    final f = widget.initialFilter;
    if (f != null) _apply(f);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _searchDebounce.dispose();
    _searchAnim.dispose();
    // Never leave a stale back-interceptor pointing at a dead State.
    _backInterceptor.state = null;
    super.dispose();
  }

  /// Applies a requested filter; null fields keep the current value.
  void _apply(ActivityFilter f) {
    if (f.type != null) _filter = f.type!;
    if (f.categoryIds != null) _categoryIds = f.categoryIds!.toSet();
    if (f.range != null) _range = f.range!;
    _panel = null;
    _limit = _pageSize;
  }

  void _update(VoidCallback change) {
    setState(() {
      change();
      _limit = _pageSize; // every filter change restarts pagination
    });
  }

  // ── Scoped search plumbing ─────────────────────────────────────────────────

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
    _update(() => _query = null);
    _closeSearch();
  }

  void _setQuery(String raw) {
    final next = normalizeQuery(raw);
    if (next == _query) return;
    _update(() => _query = next);
  }

  void _onScroll() {
    // Only when the last batch was full: if fewer came back we're done.
    if (_lastCount < _limit) return;
    final pos = _scrollController.position;
    if (pos.pixels >= pos.maxScrollExtent - 400) {
      setState(() => _limit += _pageSize);
    }
  }

  bool get _narrowed =>
      _filter != RecordsFilter.all ||
      _categoryIds.isNotEmpty ||
      _minAmount != null ||
      _maxAmount != null;

  void _togglePanel(_Panel p) =>
      setState(() => _panel = _panel == p ? null : p);

  /// The one key for the list on screen. Pull-to-refresh awaits the same key.
  RecordsQuery _currentQuery() => RecordsQuery(
    type: _filter,
    range: _range,
    categoryIds: categoryKey(_categoryIds),
    limit: _limit,
    query: _query,
    sort: _sort,
    minAmountMinor: _minAmount,
    maxAmountMinor: _maxAmount,
  );

  // ── Filter drawer and report ───────────────────────────────────────────────

  /// What the filters are now, as the drawer's value.
  ActivityFilters _filters() => ActivityFilters(
    types: _filter,
    range: _range,
    categoryIds: _categoryIds,
    minAmountMinor: _minAmount,
    maxAmountMinor: _maxAmount,
    sort: _sort,
  );

  /// What "Reset" returns to: the page as it opens.
  ActivityFilters _defaults() =>
      ActivityFilters(types: RecordsFilter.all, range: _defaultRange);

  Future<void> _openFilters() async {
    final currency = ref.read(currencyProvider);
    final now = ref.read(clockProvider)();
    final result = await showFilterDrawer<ActivityFilters>(
      context,
      title: 'Filters',
      initial: _filters(),
      reset: _defaults(),
      finalize: (f) {
        final (lo, hi) = normalizeAmountRange(
          f.minAmountMinor,
          f.maxAmountMinor,
        );
        return f.copyWith(minAmountMinor: lo, maxAmountMinor: hi);
      },
      sections: (context, d, set) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilterSection(
            title: 'Date',
            child: DateRangeSection(
              value: d.range,
              now: now,
              onChanged: (r) => set(d.copyWith(range: r)),
            ),
          ),
          FilterSection(
            title: 'Type',
            child: MultiChoiceChips<RecordType>(
              options: const [
                ('Expenses', RecordType.expense),
                ('Income', RecordType.income),
                ('Loans given', RecordType.loanGiven),
                ('Loans taken', RecordType.loanTaken),
              ],
              selected: d.types.types,
              onChanged: (s) {
                // At least one type stays on: an empty set would mean "no
                // filter" to the query, the opposite of what was tapped.
                if (s.isEmpty) return;
                // The default shows Expenses and Income both lit. Tapping one
                // of them means "just this", not "drop this": a plain toggle
                // would turn the tapped type off and keep the other.
                if (d.types == RecordsFilter.all && s.length == 1) {
                  set(
                    d.copyWith(
                      types: RecordsFilter({
                        ...RecordsFilter.all.types.difference(s),
                      }),
                    ),
                  );
                  return;
                }
                set(d.copyWith(types: RecordsFilter(s)));
              },
            ),
          ),
          CategoryFilterSection(
            selected: d.categoryIds.toSet(),
            hint: 'e.g. Food, Transport',
            onChanged: (ids) => set(d.copyWith(categoryIds: ids)),
          ),
          const SizedBox(height: AppSpacing.lg),
          FilterSection(
            title: 'Amount',
            child: AmountRangeSection(
              currency: currency,
              min: d.minAmountMinor,
              max: d.maxAmountMinor,
              onChanged: (lo, hi) =>
                  set(d.copyWith(minAmountMinor: lo, maxAmountMinor: hi)),
            ),
          ),
          FilterSection(
            title: 'Sort',
            child: ChoiceChips<RecordSort>(
              options: const [
                ('Newest', RecordSort.newest),
                ('Oldest', RecordSort.oldest),
                ('Largest', RecordSort.largest),
                ('Smallest', RecordSort.smallest),
                ('Due date', RecordSort.dueDate),
              ],
              value: d.sort,
              onChanged: (s) => set(d.copyWith(sort: s)),
            ),
          ),
          Text(
            'Due date puts open loans with a due date first, soonest on top. '
            'Turn on a loan type to see them here.',
            style: AppTextStyles.caption.copyWith(
              color: context.palette.labelSecondary,
            ),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    _update(() {
      _filter = result.types;
      _range = result.range;
      _categoryIds = result.categoryIds.toSet();
      _minAmount = result.minAmountMinor;
      _maxAmount = result.maxAmountMinor;
      _sort = result.sort;
      _panel = null;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _openReport() {
    final filters = _filters();
    final query = _query;
    final now = ref.read(clockProvider)();
    showReportSheet(
      context,
      title: 'Activity report',
      load: (ref) =>
          loadActivityReport(ref, filters: filters, query: query, now: now),
    );
  }

  // ── Row actions ────────────────────────────────────────────────────────────

  static String _nameOf(RecordRow r) {
    final isLoan =
        r.type == RecordType.loanGiven || r.type == RecordType.loanTaken;
    final s = isLoan ? r.counterparty : r.description;
    if (s != null && s.trim().isNotEmpty) return s.trim();
    return switch (r.type) {
      RecordType.income => 'Income',
      RecordType.expense => 'Expense',
      RecordType.loanGiven => 'Loan given',
      RecordType.loanTaken => 'Loan taken',
    };
  }

  Future<void> _delete(RecordRow r) async {
    final db = ref.read(databaseProvider);
    final island = ref.read(islandProvider.notifier);
    try {
      final binId = await db.deleteRecord(r.id);
      if (binId == null) return;
      // The undo closes over the database, not this State: it still works if
      // the user has switched tabs in the 5s window. It restores from the
      // bin, so the item stays recoverable after the pill is gone.
      island.showUndo(
        'Moved to bin · ${_nameOf(r)}',
        () => restoreBinnedWithFeedback(db, island, binId),
      );
    } on GroupMirrorLockedException {
      // Became a mirror between the swipe and the delete (a sync landed).
      if (!mounted) return;
      setState(() => _swipeEpoch++);
      island.showInfo(AppIcons.groups, 'Shared expense · open it in its group');
    }
  }

  Future<void> _duplicate(RecordRow r) async {
    final db = ref.read(databaseProvider);
    final island = ref.read(islandProvider.notifier);
    final id = await db.duplicateRecord(r, at: DateTime.now());
    island.showUndo('Duplicated · ${_nameOf(r)}', () => db.deleteRecord(id, bin: false));
  }

  void _openInGroup(RecordRow r) {
    final mirror = ref
        .read(recordMirrorsProvider)
        .valueOrNull?[r.groupExpenseId];
    if (mirror != null) {
      AppRoute.push(context, GroupDetailPage(groupId: mirror.groupId));
    } else {
      // The group row has not synced down yet: the group-mode form is the
      // other way into the same expense.
      openRecordForm(context, type: r.type, existing: r);
    }
  }

  Future<void> _pickCustomRange() async {
    final now = DateTime.now();
    final current = isCustomRange(_range) ? _range.resolve(now) : null;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: current,
    );
    if (picked == null || !mounted) return;
    final end = DateTime(
      picked.end.year,
      picked.end.month,
      picked.end.day + 1,
    ).subtract(const Duration(microseconds: 1));
    _update(() {
      _range = DateRangeFilter.custom(picked.start, end);
      _panel = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // Re-tapping Activity in the dock scrolls to the top. This list owns its
    // controller, so the shell's PrimaryScrollController doesn't reach it.
    ref.listen<ShellReselect?>(shellReselectProvider, (_, e) {
      if (e?.tab != ShellTab.records || !_scrollController.hasClients) return;
      _scrollController.animateTo(
        0,
        duration: AppMotion.resolve(context, AppMotion.med),
        curve: AppMotion.emphasized,
      );
    });
    // Deep-link from global search. `watch`, not `listen`: the shell builds
    // pages lazily, so a page that had never been built would miss a change
    // it was not yet listening for. Applied post-frame (setState is illegal
    // during build) and cleared, so it runs once.
    final pending = ref.watch(pendingSearchProvider);
    if (pending != null && pending.tab == 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _update(() {
          _query = pending.query;
          _searchController.text = pending.query;
          if (pending.recordsType != null) _filter = pending.recordsType!;
          if (pending.categoryId != null) _categoryIds = {pending.categoryId!};
        });
        _searchAnim.value = 1;
        ref.read(searchBackInterceptorProvider.notifier).state = _closeSearch;
        ref.read(pendingSearchProvider.notifier).state = null;
      });
    }

    // A filtered open from Home / Insights. Same watch-then-consume pattern,
    // for the same reason.
    final request = ref.watch(activityFilterProvider);
    if (request != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final r = ref.read(activityFilterProvider.notifier).consume();
        if (r == null) return; // another frame already applied it
        setState(() => _apply(r));
        if (_scrollController.hasClients) _scrollController.jumpTo(0);
      });
    }

    final records = ref.watch(filteredRecordsProvider(_currentQuery()));
    final currency = ref.watch(currencyProvider);
    // Unlimited, so the strip stays exact regardless of pagination; same
    // filter fields as the list, so the two can never disagree.
    final totals = ref.watch(
      filteredTotalsProvider(
        RecordsTotalsQuery(
          type: _filter,
          range: _range,
          categoryIds: categoryKey(_categoryIds),
          query: _query,
          minAmountMinor: _minAmount,
          maxAmountMinor: _maxAmount,
        ),
      ),
    );
    if (records.hasValue) _lastItems = records.value;
    if (totals.hasValue) _lastTotals = totals.value;

    // A new autoDispose key starts in AsyncLoading. Keep the last good value
    // and dim it rather than flashing a spinner on every keystroke.
    final items = records.valueOrNull ?? _lastItems;
    final shownTotals = totals.valueOrNull ?? _lastTotals;
    final isStale = records.isLoading && _lastItems != null;

    return HeroScope(
      name: 'records',
      child: LargeTitleScaffold(
        title: 'Activity',
        controller: _scrollController,
        pinTopInset: true,
        appBarBuilder: (context, compactTitleOpacity) => SearchableAppBar(
          title: 'Activity',
          titleOpacity: compactTitleOpacity,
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
          actions: const [],
        ),
        onRefresh: () async {
          ref.invalidate(filteredRecordsProvider);
          ref.invalidate(filteredTotalsProvider);
          await ref.read(filteredRecordsProvider(_currentQuery()).future);
        },
        slivers: [
          SliverToBoxAdapter(child: _toolbar(context)),
          SliverToBoxAdapter(child: _panelArea(context)),
          if (shownTotals != null && items != null && items.isNotEmpty)
            SliverToBoxAdapter(child: _SummaryStrip(totals: shownTotals)),
          ...switch ((items, records)) {
            (final list?, _) => _content(context, list, isStale, currency),
            (null, AsyncError()) => [
              SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(
                  icon: AppIcons.errorOutline,
                  title: "Couldn't load your activity",
                  message:
                      'Your records are safe on this device. '
                      'Try again in a moment.',
                  actionLabel: 'Retry',
                  onAction: () => ref.invalidate(filteredRecordsProvider),
                ),
              ),
            ],
            _ => [
              const SliverToBoxAdapter(
                child: DelayedVisible(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                    child: SkeletonRows(),
                  ),
                ),
              ),
            ],
          },
        ],
      ),
    );
  }

  // ── Toolbar ────────────────────────────────────────────────────────────────

  String _typeLabel() => _filter == RecordsFilter.expenseOnly
      ? 'Expenses'
      : _filter == RecordsFilter.incomeOnly
      ? 'Income'
      : _filter == RecordsFilter.all
      ? 'All types'
      : 'Custom types';

  /// The header over a list that is not in date order (amount or due date).
  String _flatHeader() => switch (_sort) {
    RecordSort.largest => 'Largest first',
    RecordSort.smallest => 'Smallest first',
    RecordSort.dueDate => 'Due date first',
    _ => '',
  };

  /// Newest and oldest read as days; every other order cuts across days.
  bool get _byDay => _sort == RecordSort.newest || _sort == RecordSort.oldest;

  Widget _toolbar(BuildContext context) {
    final now = DateTime.now();
    final chips = [
      FiltersChip(
        count: _filters().activeCountVs(_defaults()),
        onTap: _openFilters,
      ),
      _ToolbarChip(
        name: 'Date range',
        label: activityRangeLabel(_range, now),
        // The range always constrains the list unless it is all time, so it
        // reads as active: the old page hid it in a sheet (audit #1).
        active: !isAllTime(_range),
        open: _panel == _Panel.range,
        onTap: () => _togglePanel(_Panel.range),
      ),
      _ToolbarChip(
        name: 'Type',
        label: _typeLabel(),
        active: _filter != RecordsFilter.all,
        open: _panel == _Panel.type,
        onTap: () => _togglePanel(_Panel.type),
      ),
      ReportChip(onTap: _openReport),
    ];
    return SizedBox(
      height: MediaQuery.textScalerOf(context).scale(AppSpacing.tapTarget),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (_, i) => chips[i],
      ),
    );
  }

  Widget _panelArea(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final panel = _panel;
    return AnimatedSize(
      duration: reduced ? AppMotion.reducedFade : AppMotion.height,
      curve: AppMotion.heightCurve,
      alignment: Alignment.topCenter,
      child: panel == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.xs,
                AppSpacing.lg,
                AppSpacing.sm,
              ),
              child: Container(
                width: double.infinity,
                decoration: groupedCardDecoration(context.palette),
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: FadeIn(
                  key: ValueKey(panel),
                  child: _panelContent(panel),
                ),
              ),
            ),
    );
  }

  Widget _choices(List<(String, bool, VoidCallback)> options) => Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    children: [
      for (final (label, selected, onTap) in options)
        PillChip(label: label, selected: selected, onTap: onTap),
    ],
  );

  Widget _panelContent(_Panel panel) {
    switch (panel) {
      case _Panel.range:
        final now = DateTime.now();
        final presets = <(String, DateRangeFilter)>[
          ('This month', activityThisMonth(now)),
          ('Last month', activityMonthOf(now.year, now.month - 1)),
          ('Last 7 days', DateRangeFilter.week),
          ('Last 30 days', DateRangeFilter.month),
          ('This year', DateRangeFilter.calendarYear(now.year)),
          ('All time', DateRangeFilter.all),
        ];
        final isPreset = presets.any((e) => e.$2 == _range);
        return _choices([
          for (final (label, range) in presets)
            (
              label,
              _range == range,
              () => _update(() {
                _range = range;
                _panel = null;
              }),
            ),
          (
            isPreset || !isCustomRange(_range)
                ? 'Custom…'
                : activityRangeLabel(_range, now),
            !isPreset && isCustomRange(_range),
            _pickCustomRange,
          ),
        ]);
      case _Panel.type:
        return _choices([
          for (final (label, f) in const [
            ('All types', RecordsFilter.all),
            ('Expenses', RecordsFilter.expenseOnly),
            ('Income', RecordsFilter.incomeOnly),
          ])
            (
              label,
              _filter == f,
              () => _update(() {
                _filter = f;
                _panel = null;
              }),
            ),
        ]);
    }
  }

  // ── List ───────────────────────────────────────────────────────────────────

  List<Widget> _content(
    BuildContext context,
    List<RecordRow> items,
    bool isStale,
    CurrencyOption currency,
  ) {
    _lastCount = items.length;
    if (items.isEmpty) {
      return [SliverFillRemaining(hasScrollBody: false, child: _emptyState())];
    }
    final mayHaveMore = items.length >= _limit;
    final scaler = MediaQuery.textScalerOf(context);
    final canvas = context.palette.canvas;
    final headerExtent =
        scaler.scale(AppTextStyles.sectionHeader.fontSize!) * 1.5 +
        AppSpacing.lg +
        AppSpacing.sm;

    final sections = <Widget>[];
    if (!_byDay) {
      // Amount and due-date order cut across days, so one section without day
      // headers.
      sections.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xl,
              AppSpacing.lg,
              AppSpacing.xl,
              AppSpacing.sm,
            ),
            child: SectionHeader(_flatHeader()),
          ),
        ),
      );
      sections.add(_section(items, currency, showTime: false));
    } else {
      for (final g in _groupByDay(items)) {
        sections.add(
          SliverMainAxisGroup(
            key: ValueKey(g.day),
            slivers: [
              SliverPersistentHeader(
                pinned: true,
                delegate: () {
                  final total = g.items.fold<int>(
                    0,
                    (s, r) => s + cashDelta(r),
                  );
                  return _DayHeader(
                    label: _dayLabel(g.day),
                    total: total,
                    tone: dayTotalTone(total, g.items),
                    extent: headerExtent,
                    canvas: canvas,
                  );
                }(),
              ),
              _section(g.items, currency, showTime: true),
            ],
          ),
        );
      }
    }

    return [
      SliverAnimatedOpacity(
        opacity: isStale ? 0.55 : 1,
        duration: AppMotion.fast,
        sliver: SliverMainAxisGroup(
          slivers: [
            ...sections,
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
                child: Center(
                  child: mayHaveMore
                      ? SizedBox.square(
                          dimension: AppSpacing.xl,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.palette.label,
                          ),
                        )
                      : Text(
                          '${items.length} record${items.length == 1 ? '' : 's'}',
                          style: AppTextStyles.caption.copyWith(
                            color: context.palette.labelSecondary,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Widget _section(
    List<RecordRow> rows,
    CurrencyOption currency, {
    required bool showTime,
  }) {
    return SliverGroupedSection(
      itemCount: rows.length,
      itemBuilder: (context, i) => _row(
        rows[i],
        currency,
        showTime: showTime,
        first: i == 0,
        last: i == rows.length - 1,
      ),
    );
  }

  Widget _row(
    RecordRow r,
    CurrencyOption currency, {
    required bool showTime,
    required bool first,
    required bool last,
  }) {
    final isMirror = r.groupExpenseId != null;
    // A copy of a mirror would be neither a share nor a payment; duplicating
    // one makes no sense, so only plain records offer it.
    final canDuplicate = !isMirror && r.projectPaymentId == null;
    Widget row = SwipeActionRow(
      key: ValueKey('swipe-${r.id}-$_swipeEpoch'),
      startAction: canDuplicate
          ? SwipeAction(
              icon: AppIcons.copy,
              label: 'Duplicate',
              collapsesRow: false,
              onCommit: () => _duplicate(r),
            )
          : null,
      // A shared expense belongs to the group: deleting it here would remove
      // it for nobody else, so the swipe points at the group instead.
      endAction: isMirror
          ? SwipeAction(
              icon: AppIcons.groups,
              label: 'Open in group',
              collapsesRow: false,
              onCommit: () => _openInGroup(r),
            )
          : SwipeAction(
              icon: AppIcons.delete,
              label: 'Delete',
              destructive: true,
              onCommit: () => _delete(r),
            ),
      child: ColoredBox(
        // Opaque, so the revealed action never shows through the row.
        color: context.palette.card,
        child: RecordTile(record: r, currency: currency, showTime: showTime),
      ),
    );
    if (first || last) {
      // The section's card does not clip; the swipe background would
      // otherwise square off its rounded corners.
      const radius = Radius.circular(kGroupedRadius);
      row = ClipRRect(
        borderRadius: BorderRadius.vertical(
          top: first ? radius : Radius.zero,
          bottom: last ? radius : Radius.zero,
        ),
        child: row,
      );
    }
    return row;
  }

  static String _dayLabel(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (day == today) return 'Today';
    if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
    return formatDayHeader(day);
  }

  List<_DayGroup> _groupByDay(List<RecordRow> items) {
    // Rows arrive sorted (newest or oldest first), so days come out in order.
    final groups = <_DayGroup>[];
    for (final r in items) {
      final d = DateTime(
        r.occurredAt.year,
        r.occurredAt.month,
        r.occurredAt.day,
      );
      if (groups.isEmpty || groups.last.day != d) groups.add(_DayGroup(d, []));
      groups.last.items.add(r);
    }
    return groups;
  }

  // ── Empty state ────────────────────────────────────────────────────────────

  Widget _emptyState() {
    final now = DateTime.now();
    final allTime = isAllTime(_range);
    final rangePhrase = activityRangePhrase(_range, now);
    void showAllTime() => _update(() => _range = DateRangeFilter.all);
    void clearFilters() => _update(() {
      _filter = RecordsFilter.all;
      _categoryIds = {};
      _minAmount = null;
      _maxAmount = null;
    });

    if (_query != null) {
      return EmptyState(
        icon: AppIcons.noResults,
        title: [
          'No records match "$_query"',
          rangePhrase,
        ].where((s) => s.isNotEmpty).join(' '),
        message: 'Try a different word or clear the search.',
        actionLabel: allTime ? null : 'Show all time',
        onAction: allTime ? null : showAllTime,
        secondaryLabel: 'Clear search',
        onSecondary: _clearSearch,
      );
    }

    // Only an unfiltered, all-time list is truly empty. The default month is
    // a filter too: the old page called that "No records yet" (audit #1).
    if (allTime && !_narrowed) {
      return EmptyState(
        icon: AppIcons.records,
        title: 'No records yet',
        message: 'Track your first expense or income.',
        actionLabel: 'Add a record',
        onAction: () => openAddRecordSheet(context),
      );
    }

    final subject = _filter == RecordsFilter.expenseOnly
        ? 'No expenses'
        : _filter == RecordsFilter.incomeOnly
        ? 'No income'
        : 'Nothing';
    final catPhrase = _categoryIds.isEmpty
        ? ''
        : _categoryIds.length == 1
        ? 'in ${ref.read(categoryMapProvider)[_categoryIds.first]?.name ?? 'this category'}'
        : 'in ${_categoryIds.length} categories';
    final title = [
      subject,
      catPhrase,
      rangePhrase,
    ].where((s) => s.isNotEmpty).join(' ');

    return EmptyState(
      icon: AppIcons.noFilterMatch,
      title: title,
      message: allTime
          ? 'Try fewer filters.'
          : 'Records from other dates are hidden by the date filter.',
      actionLabel: allTime ? 'Clear filters' : 'Show all time',
      onAction: allTime ? clearFilters : showAllTime,
      secondaryLabel: !allTime && _narrowed ? 'Clear filters' : null,
      onSecondary: !allTime && _narrowed ? clearFilters : null,
    );
  }
}

class _DayGroup {
  final DateTime day;
  final List<RecordRow> items;
  _DayGroup(this.day, this.items);
}

// ── Toolbar chip ──────────────────────────────────────────────────────────────

/// A filter chip that opens an inline panel. Ink when its filter narrows the
/// list, card with a hairline otherwise. 48dp target, smaller visual.
class _ToolbarChip extends StatelessWidget {
  const _ToolbarChip({
    required this.name,
    required this.label,
    required this.active,
    required this.open,
    required this.onTap,
  });

  /// What the chip filters, for screen readers ("Date range").
  final String name;
  final String label;
  final bool active;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fg = active ? p.card : p.label;
    return Semantics(
      button: true,
      expanded: open,
      label: '$name: $label',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          widthFactor: 1,
          child: AnimatedContainer(
            duration: AppMotion.fast,
            curve: AppMotion.enter,
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.tight,
              AppSpacing.sm,
              AppSpacing.tight,
            ),
            decoration: BoxDecoration(
              color: active ? p.label : p.card,
              borderRadius: BorderRadius.circular(AppRadii.pill),
              border: Border.all(
                color: active ? p.label : p.hairline,
                width: kHairlineWidth,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  style: AppTextStyles.rowDetail.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: AppSpacing.xxs),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: AppMotion.fast,
                  curve: AppMotion.enter,
                  child: Icon(
                    AppIcons.dropdown,
                    size: AppIconSize.sm,
                    color: fg,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Summary strip ─────────────────────────────────────────────────────────────

/// In / Out / Net / Count for the whole filter (unlimited totals provider),
/// so it stays exact however far the list has paginated.
///
/// All four values share one size: the widest one decides a single
/// scale-down for every cell, so Net never renders smaller than In and the
/// cells keep a real gutter. When even that would shrink them too far (large
/// text, big numbers), the strip becomes a 2×2 grid.
class _SummaryStrip extends ConsumerWidget {
  const _SummaryStrip({required this.totals});

  final RecordsTotals totals;

  /// Text scale at which four cells in a row stop fitting a phone.
  static const double _gridTextScale = 1.15;

  /// The smallest shared scale-down a one-row strip may use before it
  /// switches to the grid.
  static const double _minRowScale = 0.8;

  /// Headroom so sub-pixel differences between the measure and the rolling
  /// digits never push a value into its neighbour.
  static const double _measureSlack = 0.97;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final net = totals.netMinor;

    String shown(int minor, {bool plus = false}) => hidden
        ? kHiddenAmountMask
        : formatRollingAmount(minor, currency, showPlus: plus);
    final texts = [
      shown(totals.incomeMinor),
      shown(totals.expenseMinor),
      shown(net, plus: true),
      '${totals.count}',
    ];

    Size measure(String text, TextStyle style) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: style),
        textScaler: scaler,
        textDirection: direction,
        maxLines: 1,
      )..layout();
      final size = tp.size;
      tp.dispose();
      return size;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.xs,
        AppSpacing.lg,
        AppSpacing.xs,
      ),
      child: Container(
        decoration: groupedCardDecoration(p),
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.md,
          horizontal: AppSpacing.sm,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gutter = AppSpacing.sm;
            const base = AppTextStyles.amount;
            final widest = texts
                .map((t) => measure(t, base).width)
                .fold<double>(0, (a, b) => a > b ? a : b);
            double fit(int perRow) {
              final cell =
                  (constraints.maxWidth - gutter * (perRow - 1)) / perRow;
              if (widest <= 0) return 1;
              final f = cell * _measureSlack / widest;
              return f < 1 ? f : 1;
            }

            final rowScale = fit(4);
            final grid =
                scaler.scale(1) > _gridTextScale || rowScale < _minRowScale;
            final scale = grid ? fit(2) : rowScale;
            final style = base.copyWith(fontSize: base.fontSize! * scale);
            final valueHeight = measure('0', style).height;

            Widget cell(String label, Widget value) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The value carries the label ("In, Rs 222,500"), so
                // the caption above it is not a second stop.
                ExcludeSemantics(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: p.labelSecondary,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                SizedBox(
                  height: valueHeight,
                  child: Center(
                    child: FittedBox(fit: BoxFit.scaleDown, child: value),
                  ),
                ),
              ],
            );

            final cells = [
              cell(
                'In',
                AppRollingMoney(
                  minor: totals.incomeMinor,
                  color: totals.incomeMinor > 0 ? p.positive : p.label,
                  style: style,
                  semanticsPrefix: 'In',
                ),
              ),
              cell(
                'Out',
                AppRollingMoney(
                  minor: totals.expenseMinor,
                  style: style,
                  semanticsPrefix: 'Out',
                ),
              ),
              cell(
                'Net',
                AppRollingMoney(
                  minor: net,
                  showPlus: true,
                  // Green only when money came in on balance; a net spend is
                  // the ordinary case and stays ink, with its "−".
                  color: net > 0 ? p.positive : p.label,
                  style: style,
                  semanticsPrefix: 'Net',
                ),
              ),
              cell(
                'Count',
                Semantics(
                  label: 'Count, ${totals.count}',
                  excludeSemantics: true,
                  child: Text(
                    '${totals.count}',
                    style: style.copyWith(color: p.label),
                  ),
                ),
              ),
            ];

            Widget row(List<Widget> items) => Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(width: gutter),
                  Expanded(child: items[i]),
                ],
              ],
            );

            if (!grid) return row(cells);
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                row(cells.sublist(0, 2)),
                const SizedBox(height: AppSpacing.md),
                row(cells.sublist(2)),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ── Sticky day header ─────────────────────────────────────────────────────────

/// "Today ········ − Rs 1,200". The total is the sum of the rows' signed
/// amounts (cash direction, loans included), so it always matches the rows
/// under it (audit #17). Opaque canvas, so rows scroll beneath it cleanly.
class _DayHeader extends SliverPersistentHeaderDelegate {
  _DayHeader({
    required this.label,
    required this.total,
    required this.tone,
    required this.extent,
    required this.canvas,
  });

  final String label;
  final int total;
  final MoneyTone tone;
  final double extent;

  /// Read by the page in its own build and passed in, so a theme switch
  /// builds a new delegate that [shouldRebuild] sees as changed. Reading the
  /// palette only inside [build] left the pinned header on the old canvas.
  final Color canvas;

  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    return ColoredBox(
      color: canvas,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.lg,
          AppSpacing.xl,
          AppSpacing.sm,
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          // One node per day ("Today, minus Rs 20,736"), not a title and a
          // stray amount that a screen reader reads as two stops.
          child: MergeSemantics(
            child: SectionHeader(
              label,
              trailing: AppMoneyText(
                minor: total,
                tone: tone,
                showSign: total != 0,
                style: AppTextStyles.sectionHeader,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  bool shouldRebuild(_DayHeader old) =>
      old.label != label ||
      old.total != total ||
      old.tone != tone ||
      old.extent != extent ||
      old.canvas != canvas;
}
