import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The two halves of the Money tab (brief §5).
enum MoneySection { loans, projects }

/// Which half the Money tab shows. Shared state rather than page-local so a
/// deep link (Home's loans tile, global search) can land on the right half:
/// `goToTab(ShellTab.loans)` sets it before switching to Money.
class MoneySectionController extends Notifier<MoneySection> {
  @override
  MoneySection build() => MoneySection.loans;

  void select(MoneySection section) => state = section;
}

final moneySectionProvider =
    NotifierProvider<MoneySectionController, MoneySection>(
  MoneySectionController.new,
);
