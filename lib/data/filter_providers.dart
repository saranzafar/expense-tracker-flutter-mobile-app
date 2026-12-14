/// The filter state each tab keeps while the app runs. Plain state providers:
/// the Loans and Projects boards swap in and out of the Money tab, so a
/// widget `State` would lose its filter on every segment switch.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/date_range.dart';
import 'filters.dart';
import 'providers.dart';
import 'screen_common.dart';

final loansFilterProvider = StateProvider<LoansFilter>((_) => LoansFilter.none);

final projectsFilterProvider = StateProvider<ProjectsFilter>(
  (_) => ProjectsFilter.none,
);

final groupsFilterProvider = StateProvider<GroupsFilter>(
  (_) => GroupsFilter.none,
);

/// A person who appears on a loan, for the Loans person filter.
class LoanPerson {
  const LoanPerson(this.key, this.name);

  /// `personKey(name)`.
  final String key;

  /// The first spelling seen, for display.
  final String name;
}

/// Everyone who has a loan counterparty, sorted by name. Read from the two
/// unfiltered loan streams so the picker offers people a filter has hidden.
final loanPeopleProvider = Provider<List<LoanPerson>>((ref) {
  const open = LoansQuery(
    returned: false,
    type: LoanTypeFilter.all,
    range: DateRangeFilter.all,
  );
  const settled = LoansQuery(
    returned: true,
    type: LoanTypeFilter.all,
    range: DateRangeFilter.all,
  );
  final rows = [
    ...?ref.watch(loansProvider(open)).valueOrNull,
    ...?ref.watch(loansProvider(settled)).valueOrNull,
  ];
  final seen = <String, String>{};
  for (final r in rows) {
    final name = r.counterparty?.trim() ?? '';
    if (name.isEmpty) continue;
    seen.putIfAbsent(personKey(name), () => name);
  }
  final out = [for (final e in seen.entries) LoanPerson(e.key, e.value)]
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return out;
});
