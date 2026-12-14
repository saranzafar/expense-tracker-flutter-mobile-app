import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/debounce.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/routes.dart';
import '../../../core/search_text.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/sliding_segment.dart';
import '../../../core/widgets/tap_target.dart';
import '../../../data/database.dart';
import '../../../data/features.dart';
import '../../../data/providers.dart';
import '../../loans/ui/loans_board.dart';
import '../data/money_section.dart';
import 'money_filters.dart';
import '../../projects/data/project_providers.dart';
import '../../projects/ui/project_form_page.dart';
import '../../projects/ui/projects_board.dart';
import '../../records/ui/add_record_sheet.dart';
import '../../search/data/search_providers.dart';
import '../../shared/large_title_scaffold.dart';

/// Which half of the Money tab is showing.
enum MoneySegment { loans, projects }

/// The Money tab: Loans and Projects behind a [SlidingSegment] (brief §6
/// money). Owned by the money package; the shell mounts it as a tab.
///
/// The header search icon opens a scoped search field under the segment.
/// It filters the visible half (loans by counterparty / note / category via
/// `loansProvider`'s `instr()` query; projects by name and description).
/// Global search hands off here through `pendingSearchProvider` with
/// `tab` 2 (Loans) or 3 (Projects).
class MoneyPage extends ConsumerStatefulWidget {
  const MoneyPage({
    super.key,
    this.initialSegment = MoneySegment.loans,
    this.scrollController,
  });

  final MoneySegment initialSegment;

  /// Pass one to scroll to top when the tab is re-tapped.
  final ScrollController? scrollController;

  @override
  ConsumerState<MoneyPage> createState() => _MoneyPageState();
}

class _MoneyPageState extends ConsumerState<MoneyPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  /// The visible half lives in [moneySectionProvider], not in this State, so
  /// `goToTab(ShellTab.loans / projects)` from Home or search lands on the
  /// half it asked for.
  ///
  /// With one half switched off (Settings → Features) the other is the only
  /// one there is, whatever the provider last held.
  MoneySegment _segmentOf(FeatureAvailability f, MoneySection s) {
    if (f.loans && !f.projects) return MoneySegment.loans;
    if (f.projects && !f.loans) return MoneySegment.projects;
    return s == MoneySection.loans ? MoneySegment.loans : MoneySegment.projects;
  }

  MoneySegment get _segment => _segmentOf(
        ref.watch(featureAvailabilityProvider),
        ref.watch(moneySectionProvider),
      );

  void _select(MoneySegment s) => ref
      .read(moneySectionProvider.notifier)
      .select(
        s == MoneySegment.loans ? MoneySection.loans : MoneySection.projects,
      );

  @override
  void initState() {
    super.initState();
    _backInterceptor = ref.read(searchBackInterceptorProvider.notifier);
    if (widget.initialSegment != MoneySegment.loans) {
      // Providers can't be written during build; defer one microtask.
      Future.microtask(() {
        if (mounted) _select(widget.initialSegment);
      });
    }
  }

  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _debounce = Debouncer();
  bool _searchOpen = false;
  String? _query;

  /// Held because `ref` is already unusable by the time dispose() runs.
  late final StateController<VoidCallback?> _backInterceptor;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    _debounce.dispose();
    if (_searchOpen) _backInterceptor.state = null;
    super.dispose();
  }

  void _openSearch({bool focus = true}) {
    setState(() => _searchOpen = true);
    ref.read(searchBackInterceptorProvider.notifier).state = _closeSearch;
    if (focus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchFocus.requestFocus();
      });
    }
  }

  /// Closing the field also clears it: a hidden filter would leave rows
  /// missing with nothing on screen saying why.
  void _closeSearch() {
    _searchFocus.unfocus();
    _debounce.cancel();
    _searchController.clear();
    setState(() {
      _searchOpen = false;
      _query = null;
    });
    ref.read(searchBackInterceptorProvider.notifier).state = null;
  }

  void _setQuery(String raw) {
    final next = normalizeQuery(raw);
    if (next == _query || !mounted) return;
    setState(() => _query = next);
  }

  void _add() {
    final segment = _segmentOf(
      ref.read(featureAvailabilityProvider),
      ref.read(moneySectionProvider),
    );
    switch (segment) {
      case MoneySegment.loans:
        openAddRecordSheet(context, initialType: RecordType.loanGiven);
      case MoneySegment.projects:
        AppRoute.push<void>(context, const ProjectFormPage());
    }
  }

  Future<void> _refresh() async {
    ref.invalidate(loansProvider);
    ref.invalidate(loanRepaidTotalsProvider);
    ref.invalidate(projectsProvider);
    ref.invalidate(receivedByProjectProvider);
    ref.invalidate(projectPaymentAmountsProvider);
    await ref.read(projectsProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // Deep-link from global search. `watch`, not `listen`: a tab page that
    // has never been built would miss a listen-only change (CLAUDE.md §
    // Search). Applied post-frame and cleared, so it runs once.
    final pending = ref.watch(pendingSearchProvider);
    if (pending != null && (pending.tab == 2 || pending.tab == 3)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _searchController.text = pending.query;
        _select(pending.tab == 2 ? MoneySegment.loans : MoneySegment.projects);
        setState(() => _query = normalizeQuery(pending.query));
        _openSearch(focus: false);
        ref.read(pendingSearchProvider.notifier).state = null;
      });
    }

    final p = context.palette;
    final loans = _segment == MoneySegment.loans;
    final features = ref.watch(featureAvailabilityProvider);
    final bothHalves = features.loans && features.projects;

    return LargeTitleScaffold(
      title: 'Money',
      controller: widget.scrollController,
      onRefresh: _refresh,
      actions: [
        CircleIconButton(
          icon: _searchOpen ? AppIcons.close : AppIcons.search,
          tooltip: _searchOpen
              ? 'Close search'
              : (loans ? 'Search loans' : 'Search projects'),
          onPressed: _searchOpen ? _closeSearch : _openSearch,
        ),
        CircleIconButton(
          icon: AppIcons.add,
          tooltip: loans ? 'Add loan' : 'New project',
          onPressed: _add,
        ),
      ],
      slivers: [
        // Both halves on: the Loans / Projects segment. One half off: no
        // segment, the page is just the half that is left.
        if (bothHalves)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            sliver: SliverToBoxAdapter(
              child: SlidingSegment<MoneySegment>(
                options: const [
                  SegmentOption(MoneySegment.loans, 'Loans'),
                  SegmentOption(MoneySegment.projects, 'Projects'),
                ],
                selected: _segment,
                onChanged: _select,
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: AnimatedSize(
            duration: AppMotion.resolve(context, AppMotion.height),
            curve: AppMotion.heightCurve,
            alignment: Alignment.topCenter,
            child: _searchOpen
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.sm,
                      AppSpacing.lg,
                      0,
                    ),
                    child: _SearchField(
                      controller: _searchController,
                      focusNode: _searchFocus,
                      hint: loans
                          ? 'Search names and notes'
                          : 'Search projects',
                      onChanged: (raw) => _debounce(() => _setQuery(raw)),
                      onSubmitted: (raw) =>
                          _debounce.flush(() => _setQuery(raw)),
                      onClear: () {
                        _searchController.clear();
                        _debounce.cancel();
                        _setQuery('');
                      },
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ),
        SliverToBoxAdapter(
          child: MoneyFilterBar(loans: loans, query: _query),
        ),
        if (bothHalves || _searchOpen)
          const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.lg)),
        SliverToBoxAdapter(
          child: ColoredBox(
            color: p.canvas,
            child: DirectionalSwitcher(
              index: _segment.index,
              child: loans
                  ? LoansBoard(key: const ValueKey('loans'), query: _query)
                  : ProjectsBoard(
                      key: const ValueKey('projects'),
                      query: _query,
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadii.chip),
      borderSide: BorderSide.none,
    );
    return TextField(
      controller: controller,
      focusNode: focusNode,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textInputAction: TextInputAction.search,
      style: AppTextStyles.rowTitle.copyWith(
        color: p.label,
        fontWeight: FontWeight.w500,
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: p.fill,
        hintText: hint,
        hintStyle: AppTextStyles.rowTitle.copyWith(
          color: p.labelSecondary,
          fontWeight: FontWeight.w500,
        ),
        prefixIcon: Icon(
          AppIcons.search,
          size: AppIconSize.dense,
          color: p.labelSecondary,
        ),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, v, _) => v.text.isEmpty
              ? const SizedBox.shrink()
              : TapTarget(
                  onTap: onClear,
                  label: 'Clear search',
                  child: Icon(
                    AppIcons.close,
                    size: AppIconSize.dense,
                    color: p.labelSecondary,
                  ),
                ),
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: border,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
      ),
    );
  }
}
