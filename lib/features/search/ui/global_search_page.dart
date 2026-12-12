import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/debounce.dart';
import '../../../core/haptics.dart';
import '../../../core/hero.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/routes.dart';
import '../../../core/search_text.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/tap_target.dart';
import '../../../data/database.dart';
import '../../../data/features.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../../shell/home_shell.dart';
import '../../projects/ui/project_detail_page.dart';
import '../../records/widgets/record_tile.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped_section.dart';
import '../../shared/money.dart';
import '../../shared/pill_chip.dart';
import '../../shared/section_header.dart';
import '../data/search_providers.dart';
import 'widgets/search_result_row.dart';

/// Global search across records, loans, projects and categories.
///
/// A long-lived page `State` owns the controller and focus node — the codebase
/// forbids controllers in transient overlays (see the crash documented at
/// `record_form_page.dart:260`).
class GlobalSearchPage extends ConsumerStatefulWidget {
  const GlobalSearchPage({super.key});

  @override
  ConsumerState<GlobalSearchPage> createState() => _GlobalSearchPageState();
}

class _GlobalSearchPageState extends ConsumerState<GlobalSearchPage> {
  /// Rows shown per section; the header carries the full count and total.
  static const _kShow = 4;

  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _debounce = Debouncer();

  /// Debounced, normalised query actually driving the providers.
  String? _query;

  /// Active quick filters. They work with or without typed text.
  final Set<SearchQuickFilter> _filters = {};

  @override
  void initState() {
    super.initState();
    // Focus after the reveal finishes, so the keyboard follows the surface
    // instead of racing it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final anim = ModalRoute.of(context)?.animation;
      if (anim == null || anim.isCompleted) {
        _focus.requestFocus();
        return;
      }
      void listener(AnimationStatus status) {
        if (status == AnimationStatus.completed) {
          anim.removeStatusListener(listener);
          if (mounted) _focus.requestFocus();
        }
      }

      anim.addStatusListener(listener);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    _debounce.dispose();
    super.dispose();
  }

  void _onChanged(String raw) {
    // Rebuild now for the clear button; the providers wait for the debounce.
    setState(() {});
    _debounce(() {
      if (!mounted) return;
      final next = normalizeQuery(raw);
      if (next != _query) setState(() => _query = next);
    });
  }

  void _clear() {
    _controller.clear();
    _debounce.cancel();
    setState(() => _query = null);
    _focus.requestFocus();
  }

  /// Fill the field from a recent search and run it at once.
  void _applyRecent(String q) {
    AppHaptics.selection();
    _controller.value = TextEditingValue(
      text: q,
      selection: TextSelection.collapsed(offset: q.length),
    );
    _debounce.cancel();
    setState(() => _query = normalizeQuery(q));
  }

  void _toggleFilter(SearchQuickFilter f) {
    setState(() {
      if (!_filters.remove(f)) _filters.add(f);
    });
  }

  /// A query the user acted on (submitted, opened a result, "See all") is
  /// worth remembering; one they typed and abandoned is not.
  void _remember() {
    final q = _query;
    if (q != null && q.isNotEmpty) {
      ref.read(recentSearchesProvider.notifier).add(q);
    }
  }

  /// Dismiss the keyboard before popping, or the keyboard slide and the
  /// shrink animation fight each other.
  Future<void> _close() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await Future<void>.delayed(AppMotion.instant);
    if (mounted) Navigator.of(context).pop();
  }

  /// Hand the query to a shell tab, then leave. Provider first so the
  /// destination (kept alive) sees it on its very next build.
  void _seeAll({required int tab, RecordsFilter? type, String? categoryId}) {
    final q = _query;
    if (q == null || q.isEmpty) return;
    _remember();
    ref.read(pendingSearchProvider.notifier).state = PendingSearch(
      tab: tab,
      query: q,
      recordsType: type,
      categoryId: categoryId,
    );
    Navigator.of(context).pop();
    // `tab` is the search hand-off id (1 Records, 2 Loans, 3 Projects), not a
    // bar position: the bar's order depends on whether Groups is shown.
    ref.read(shellNavProvider.notifier).goToTab(const {
      1: ShellTab.records,
      2: ShellTab.loans,
      3: ShellTab.projects,
    }[tab]!);
  }

  @override
  Widget build(BuildContext context) {
    final query = _query ?? '';
    final searching = query.isNotEmpty || _filters.isNotEmpty;
    final filterKey =
        (_filters.map((f) => f.index).toList()..sort()).join(',');

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: context.palette.canvas,
        // The keyboard must not resize this Scaffold mid-transition, or the
        // target rect moves and the reveal stutters.
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _SearchField(
                controller: _controller,
                focusNode: _focus,
                onChanged: _onChanged,
                onSubmitted: (raw) => _debounce.flush(() {
                  if (!mounted) return;
                  setState(() => _query = normalizeQuery(raw));
                  _remember();
                }),
                onCancel: _close,
                onClear: _clear,
                hasText: _controller.text.isNotEmpty,
              ),
              _QuickFilters(selected: _filters, onToggle: _toggleFilter),
              Expanded(
                child: XSwitcher(
                  child: !searching
                      ? _InitialState(
                          key: const ValueKey('search-initial'),
                          onRecent: _applyRecent,
                        )
                      : Listener(
                          key: ValueKey('search-results-$query|$filterKey'),
                          // Touching a result counts as acting on the query.
                          onPointerDown: (_) => _remember(),
                          child: _Results(
                            query: query,
                            filters: Set.unmodifiable(_filters),
                            show: _kShow,
                            onSeeAll: _seeAll,
                            onRecent: _applyRecent,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Field ────────────────────────────────────────────────────────────────────

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
    required this.onCancel,
    required this.onClear,
    required this.hasText,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onCancel;
  final VoidCallback onClear;
  final bool hasText;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.sm, AppSpacing.xs, AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Container(
              decoration: groupedCardDecoration(p, radius: AppRadii.inner),
              padding: const EdgeInsetsDirectional.only(start: AppSpacing.md),
              child: Row(
                children: [
                  Icon(AppIcons.search,
                      size: AppIconSize.dense, color: p.labelSecondary),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: TextField(
                      controller: controller,
                      focusNode: focusNode,
                      onChanged: onChanged,
                      onSubmitted: onSubmitted,
                      textInputAction: TextInputAction.search,
                      style: AppTextStyles.body.copyWith(color: p.label),
                      cursorColor: p.label,
                      decoration: InputDecoration(
                        hintText: 'Search everything',
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.md),
                        hintStyle:
                            AppTextStyles.body.copyWith(color: p.labelTertiary),
                      ),
                    ),
                  ),
                  XSwitcher(
                    duration: AppMotion.fast,
                    child: hasText
                        ? TapTarget(
                            key: const ValueKey('clear'),
                            onTap: onClear,
                            label: 'Clear search',
                            child: Icon(AppIcons.close,
                                size: AppIconSize.sm, color: p.labelSecondary),
                          )
                        : const SizedBox(
                            key: ValueKey('no-clear'), width: AppSpacing.sm),
                  ),
                ],
              ),
            ),
          ),
          TapTarget(
            onTap: onCancel,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: Text('Cancel',
                  style: AppTextStyles.button.copyWith(color: p.label)),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickFilters extends ConsumerWidget {
  const _QuickFilters({required this.selected, required this.onToggle});

  final Set<SearchQuickFilter> selected;
  final ValueChanged<SearchQuickFilter> onToggle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);
    final features = ref.watch(featureAvailabilityProvider);
    // A filter for a hidden feature would only ever return nothing.
    final shown = [
      for (final f in SearchQuickFilter.values)
        if (!(f == SearchQuickFilter.overdueLoans && !features.loans) &&
            !(f == SearchQuickFilter.unpaidProjects && !features.projects))
          f,
    ];
    String label(SearchQuickFilter f) => switch (f) {
          SearchQuickFilter.overdueLoans => 'Overdue loans',
          SearchQuickFilter.unpaidProjects => 'Unpaid projects',
          SearchQuickFilter.large =>
            '> ${formatMoney(kLargeAmountMinor, currency)}',
          SearchQuickFilter.lastWeek => 'Last week',
        };
    return SizedBox(
      height: AppSpacing.tapTarget,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        itemCount: shown.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
        itemBuilder: (_, i) {
          final f = shown[i];
          return Center(
            child: PillChip(
              label: label(f),
              selected: selected.contains(f),
              size: PillSize.compact,
              onTap: () => onToggle(f),
            ),
          );
        },
      ),
    );
  }
}

// ── States ───────────────────────────────────────────────────────────────────

class _InitialState extends ConsumerWidget {
  const _InitialState({super.key, required this.onRecent});

  final ValueChanged<String> onRecent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentSearchesProvider);
    if (recent.isEmpty) {
      return const EmptyState(
        icon: AppIcons.search,
        compact: true,
        title: 'Search records, loans, projects and categories',
        message: 'Try a name, a note or a category.',
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xxxl),
      children: [_RecentSearches(recent: recent, onRecent: onRecent)],
    );
  }
}

/// "Recent searches" with a Clear link over a wrap of chips. Shown on the
/// initial state and, as in r3, under the results while a query is active.
class _RecentSearches extends ConsumerWidget {
  const _RecentSearches({required this.recent, required this.onRecent});

  final List<String> recent;
  final ValueChanged<String> onRecent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: SectionHeader(
            'Recent searches',
            trailing: TapTarget(
              onTap: () => ref.read(recentSearchesProvider.notifier).clear(),
              alignment: Alignment.centerRight,
              child: Text('Clear',
                  style: AppTextStyles.button.copyWith(color: p.label)),
            ),
          ),
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final q in recent)
              PillChip(
                label: q,
                selected: false,
                size: PillSize.compact,
                onTap: () => onRecent(q),
              ),
          ],
        ),
      ],
    );
  }
}

// ── Results ──────────────────────────────────────────────────────────────────

/// Today at midnight, minus [days]. Day-stable, so it never churns a key.
DateTime _daysAgo(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - days);
}

class _Results extends ConsumerWidget {
  const _Results({
    required this.query,
    required this.filters,
    required this.show,
    required this.onSeeAll,
    required this.onRecent,
  });

  /// Normalised; may be empty when only quick filters are active.
  final String query;
  final Set<SearchQuickFilter> filters;
  final int show;
  final void Function({required int tab, RecordsFilter? type, String? categoryId})
      onSeeAll;
  final ValueChanged<String> onRecent;

  bool _has(SearchQuickFilter f) => filters.contains(f);

  /// The type-scoped filters pick which sections exist at all.
  bool get _typeScoped =>
      _has(SearchQuickFilter.overdueLoans) ||
      _has(SearchQuickFilter.unpaidProjects);

  /// Amount and date only make sense for records.
  bool get _recordScoped =>
      _has(SearchQuickFilter.large) || _has(SearchQuickFilter.lastWeek);

  List<RecordRow> _records(WidgetRef ref, Set<RecordType> types,
      {bool? loanReturned}) {
    // Unlimited: the header shows the full count and total, and personal
    // ledgers are small (watchStats folds every record in Dart too).
    final rows = ref
            .watch(recordSearchProvider(RecordSearchQuery(
                query: query, types: types, loanReturned: loanReturned)))
            .valueOrNull ??
        const <RecordRow>[];
    if (!_recordScoped && !_has(SearchQuickFilter.overdueLoans)) return rows;
    final weekStart = _daysAgo(6);
    final today = _daysAgo(0);
    return [
      for (final r in rows)
        if ((!_has(SearchQuickFilter.large) ||
                r.amountMinor > kLargeAmountMinor) &&
            (!_has(SearchQuickFilter.lastWeek) ||
                !r.occurredAt.isBefore(weekStart)) &&
            (!_has(SearchQuickFilter.overdueLoans) ||
                (r.expectedReturnAt != null &&
                    r.expectedReturnAt!.isBefore(today))))
          r,
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final text = query.isNotEmpty;

    final showPlainRecords = !_typeScoped;
    final features = ref.watch(featureAvailabilityProvider);
    final showLoans = features.loans &&
        (!_typeScoped || _has(SearchQuickFilter.overdueLoans));
    final showProjects = features.projects &&
        ((!_typeScoped && !_recordScoped && text) ||
            _has(SearchQuickFilter.unpaidProjects));
    final showCategories = text && filters.isEmpty;

    final expenses = showPlainRecords
        ? _records(ref, const {RecordType.expense})
        : const <RecordRow>[];
    final income = showPlainRecords
        ? _records(ref, const {RecordType.income})
        : const <RecordRow>[];
    final loans = showLoans
        ? _records(ref, const {RecordType.loanGiven, RecordType.loanTaken},
            loanReturned: _has(SearchQuickFilter.overdueLoans) ? false : null)
        : const <RecordRow>[];

    var projects = showProjects
        ? ref.watch(projectSearchProvider(query))
        : const <ProjectRow>[];
    final received = ref.watch(receivedByProjectProvider).valueOrNull ??
        const <String, int>{};
    if (_has(SearchQuickFilter.unpaidProjects)) {
      projects = [
        for (final p in projects)
          if ((received[p.id] ?? 0) < p.totalAmountMinor) p,
      ];
    }
    final categories = showCategories
        ? ref.watch(categorySearchProvider(query))
        : const <CategoryRow>[];
    // r3 keeps the recent-search chips under the results while typing, so a
    // short result list doesn't leave the screen empty and a past query is
    // one tap away. Not with quick filters only: there is no query to swap.
    final recent =
        text ? ref.watch(recentSearchesProvider) : const <String>[];

    if (expenses.isEmpty &&
        income.isEmpty &&
        loans.isEmpty &&
        projects.isEmpty &&
        categories.isEmpty) {
      return EmptyState(
        key: const ValueKey('search-empty'),
        icon: AppIcons.noResults,
        compact: true,
        title:
            text ? 'No matches for "$query"' : 'Nothing matches these filters',
        message: text
            ? 'Try a shorter word, a person’s name, or a category.'
            : 'Turn a filter off to see more.',
      );
    }

    String money(int minor) => hidden ? '••••' : formatMoney(minor, currency);

    Widget recordSection(
      String label,
      List<RecordRow> items, {
      required int tab,
      RecordsFilter? type,
      bool withTotal = true,
    }) =>
        _Section(
          label: label,
          count: items.length,
          // A loans total would add lent and borrowed money together, which
          // means nothing; the count says enough there.
          total: withTotal
              ? items.fold<int>(0, (s, r) => s + r.amountMinor)
              : null,
          hasMore: text && items.length > show,
          onSeeAll: () => onSeeAll(tab: tab, type: type),
          children: [
            for (final r in items.take(show))
              RecordTile(record: r, currency: currency, highlight: query),
          ],
        );

    // One delay per section, not per row — five staggered groups read as
    // considered; twenty staggered rows read as a slot machine.
    final sections = <Widget>[
      if (expenses.isNotEmpty)
        recordSection('Expenses', expenses,
            tab: 1, type: RecordsFilter.expenseOnly),
      if (income.isNotEmpty)
        recordSection('Income', income, tab: 1, type: RecordsFilter.incomeOnly),
      if (loans.isNotEmpty)
        recordSection('Loans', loans, tab: 2, withTotal: false),
      if (projects.isNotEmpty)
        _Section(
          label: 'Projects',
          count: projects.length,
          hasMore: text && projects.length > show,
          onSeeAll: () => onSeeAll(tab: 3),
          children: [
            for (final p in projects.take(show))
              SearchResultRow(
                icon: AppIcons.projects,
                title: p.name,
                subtitle: p.description,
                trailing: money(p.totalAmountMinor),
                trailingDetail: (received[p.id] ?? 0) < p.totalAmountMinor
                    ? '${money(p.totalAmountMinor - (received[p.id] ?? 0))} due'
                    : 'Paid',
                highlight: query,
                // Push *onto* search rather than closing it first, exactly as
                // RecordTile does. Closing was a race that ate the new page:
                // _close() unfocuses, waits 80ms, then pops — by which time
                // the detail route is on top, so the pop killed it and you
                // landed back on the results. Leaving search underneath also
                // means Back returns to your results instead of Home.
                onTap: () {
                  AppHaptics.light();
                  AppRoute.push(context, ProjectDetailPage(initialProject: p));
                },
              ),
          ],
        ),
      if (categories.isNotEmpty)
        _Section(
          label: 'Categories',
          count: categories.length,
          hasMore: false,
          onSeeAll: null,
          children: [
            for (final c in categories.take(show))
              SearchResultRow(
                icon: AppIcons.category,
                glyphName: c.name,
                title: c.name,
                subtitle: 'Show records in this category',
                highlight: query,
                onTap: () => onSeeAll(tab: 1, categoryId: c.id),
              ),
          ],
        ),
      if (recent.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
          child: _RecentSearches(recent: recent, onRecent: onRecent),
        ),
    ];

    return HeroScope(
      name: 'search',
      child: ListView.builder(
        // The Scaffold deliberately does not resize for the keyboard (that
        // would move the reveal's target rect mid-transition), so the inset has
        // to be added here or the last results sit underneath it.
        padding: EdgeInsets.only(
          top: AppSpacing.xs,
          bottom:
              AppSpacing.navClearance + MediaQuery.viewInsetsOf(context).bottom,
        ),
        itemCount: sections.length,
        itemBuilder: (_, i) => FadeIn(
          // The query in the key is load-bearing: FadeIn animates on an
          // element's first build, so without it the stagger plays once and
          // never again.
          key: ValueKey('sec-$i-$query-${filters.length}'),
          delay: AppMotion.staggerDelay(i),
          offset: 4,
          child: sections[i],
        ),
      ),
    );
  }
}

/// A result section: "Expenses · 14 · Rs 21,600" over a grouped card. The
/// total goes through [AppMoneyText] so "hide amounts" masks it.
class _Section extends StatelessWidget {
  const _Section({
    required this.label,
    required this.count,
    required this.children,
    required this.hasMore,
    required this.onSeeAll,
    this.total,
  });

  final String label;
  final int count;
  final int? total;
  final List<Widget> children;
  final bool hasMore;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final headerStyle =
        AppTextStyles.sectionHeader.copyWith(color: p.labelSecondary);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg + AppSpacing.xs,
                0, AppSpacing.lg, AppSpacing.xxs),
            child: Semantics(
              header: true,
              // "Expenses · 16" is fixed and never ellipsizes (the count is
              // what the header is for); the total is the part that gives,
              // scaling down when a large text size runs out of room.
              child: Row(
                children: [
                  Text('$label · $count', maxLines: 1, style: headerStyle),
                  Expanded(
                    child: total == null
                        ? const SizedBox.shrink()
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(' · ', style: headerStyle),
                                AppMoneyText(
                                  minor: total!,
                                  showSign: false,
                                  style: headerStyle,
                                ),
                              ],
                            ),
                          ),
                  ),
                  if (hasMore && onSeeAll != null)
                    TapTarget(
                      onTap: onSeeAll!,
                      alignment: Alignment.centerRight,
                      child: Text('See all',
                          style: AppTextStyles.button.copyWith(color: p.label)),
                    )
                  else
                    const SizedBox(height: AppSpacing.tapTarget),
                ],
              ),
            ),
          ),
          GroupedSection(children: children),
        ],
      ),
    );
  }
}
