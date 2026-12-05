import 'package:flutter/widgets.dart';

import '../../../data/database.dart';
import 'record_form_page.dart';

/// Opens the add-record drawer (brief §6). The type is picked inside it with
/// the Expense / Income / Lent / Borrowed segment, so there is no separate
/// type picker any more; [initialType] preselects one (the "+" tray's
/// Expense / Income), and [startWithSplit] starts an expense with the split
/// already on (the tray's Split). It still opens on the keypad step: the split
/// step needs an amount to divide.
Future<void> openAddRecordSheet(
  BuildContext context, {
  RecordType? initialType,
  bool startWithSplit = false,
}) =>
    openRecordForm(
      context,
      type: initialType ?? RecordType.expense,
      startWithSplit: startWithSplit,
    );
