/// Where a notification or a home-screen widget button sends the user.
///
/// One small vocabulary for both, so the shell has a single consumer
/// ([pendingNotificationRouteProvider], a one-shot request like
/// `pendingSearchProvider`).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

enum NotificationRoute { addExpense, addIncome, loans }

/// Notification action ids and payloads (written when scheduling).
const kActionAddExpense = 'add_expense';
const kActionAddIncome = 'add_income';
const kPayloadLoans = 'loans';

/// A tapped notification: an action button wins over the body's payload.
NotificationRoute? routeFromNotification(String? actionId, String? payload) {
  switch (actionId) {
    case kActionAddExpense:
      return NotificationRoute.addExpense;
    case kActionAddIncome:
      return NotificationRoute.addIncome;
  }
  return payload == kPayloadLoans ? NotificationRoute.loans : null;
}

/// `xpense://add/expense`, `xpense://add/income`; anything else (the balance
/// widget's `xpense://home`) just opens the app.
NotificationRoute? routeFromWidgetUri(Uri? uri) {
  if (uri == null || uri.scheme != 'xpense' || uri.host != 'add') return null;
  return switch (uri.pathSegments.isEmpty ? '' : uri.pathSegments.first) {
    'expense' => NotificationRoute.addExpense,
    'income' => NotificationRoute.addIncome,
    _ => null,
  };
}

/// Set by a notification / widget tap, consumed once by the shell (which
/// opens the add drawer or the Loans tab, then clears it). The shell reads it
/// with `ref.watch`: on a cold start the request exists before the shell does.
final pendingNotificationRouteProvider = StateProvider<NotificationRoute?>(
  (_) => null,
);
