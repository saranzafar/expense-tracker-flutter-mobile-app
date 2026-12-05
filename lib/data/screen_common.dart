/// Shared pieces for the redesigned screens' data layer (no UI).
///
/// - [clockProvider] — "now", overridable in tests. Every screen provider that
///   needs today's date reads it instead of calling `DateTime.now()` directly.
/// - [MoneyDirection] — the sign meaning of an unsigned amount: [toYou]
///   renders positive, [youOwe] negative.
/// - [dayOf] — a local calendar day (midnight), the key for day buckets.
/// - [combineAsync] — merge several `AsyncValue`s for derived providers.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Returns the current time. Override in tests for deterministic due dates
/// and period boundaries.
final clockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// What an unsigned `amountMinor` means for the user.
enum MoneyDirection {
  /// Money coming to the user: they lent it, are owed it, will be paid it.
  toYou,

  /// Money the user owes.
  youOwe,
}

/// Local midnight of [t]'s calendar day.
DateTime dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

/// Normalises a person's name for matching: trimmed, inner whitespace runs
/// collapsed to one space, lower-cased. "  Ali  Khan " and "ali khan" match;
/// "Ali" and "Ali Khan" do not (exact match, not prefix).
String personKey(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Merges [values] into one: the first error wins, then loading (unless every
/// value already has data), then [combine] over the values.
AsyncValue<R> combineAsync<R>(
  List<AsyncValue<Object?>> values,
  R Function(List<Object?> data) combine,
) {
  for (final v in values) {
    if (v.hasError) return AsyncValue<R>.error(v.error!, v.stackTrace ?? StackTrace.empty);
  }
  if (values.any((v) => !v.hasValue)) return AsyncValue<R>.loading();
  return AsyncValue.data(combine([for (final v in values) v.value]));
}
