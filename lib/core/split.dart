/// Pure-Dart split engine. Money is `int` minor units; no doubles anywhere.
library;

/// How a split fails. Lets the UI pick a message without parsing strings.
enum SplitErrorKind {
  noMembers,
  negativeTotal,
  negativeValue,
  exactMismatch,
  percentNotHundred,
  zeroWeights,
  overflow,
}

class SplitError implements Exception {
  const SplitError(this.kind, this.message, {this.diffMinor});

  final SplitErrorKind kind;
  final String message;

  /// Exact splits only: `total - sum(amounts)`. Positive means that much is
  /// still unassigned ("₹50 left to assign"); negative means over-assigned.
  final int? diffMinor;

  @override
  String toString() => 'SplitError(${kind.name}): $message';
}

sealed class SplitRule {
  const SplitRule();
}

class EqualSplit extends SplitRule {
  const EqualSplit(this.memberIds);
  final Set<String> memberIds;
}

class ExactSplit extends SplitRule {
  const ExactSplit(this.amountsMinor);
  final Map<String, int> amountsMinor;
}

/// 100% = 10000 basis points.
class PercentSplit extends SplitRule {
  const PercentSplit(this.basisPoints);
  final Map<String, int> basisPoints;
}

/// Whole-number shares only (1, 2, 3).
class SharesSplit extends SplitRule {
  const SharesSplit(this.shares);
  final Map<String, int> shares;
}

const int _kMaxSafe = 9007199254740992; // 2^53, keeps web ints exact too.

/// memberId → owedMinor, summing exactly to [totalMinor]. Zero shares are
/// dropped. Throws [SplitError] when the rule cannot produce a valid split.
///
/// [stepMinor] is the smallest amount a share may be. Minor units are always
/// 1/100 of a unit, so a currency with no fraction (PKR, JPY) passes 100 (see
/// `splitStepMinor`): Rs 100 three ways is then 34/33/33 rupees, not
/// 33.34/33.33/33.33, which would show as "Rs 33" three times and leave a
/// remainder nobody can type. Equal, percent and shares split whole steps; a
/// total that is not a whole number of steps has its remainder split by the
/// same rule at one minor unit. Exact amounts are taken as typed.
Map<String, int> computeShares(
  int totalMinor,
  SplitRule rule, {
  int stepMinor = 1,
}) {
  if (totalMinor < 0) {
    throw const SplitError(
      SplitErrorKind.negativeTotal,
      'Total must not be negative',
    );
  }
  if (stepMinor > 1 && rule is! ExactSplit) {
    final whole = computeShares(totalMinor ~/ stepMinor, rule);
    final rest = computeShares(totalMinor % stepMinor, rule);
    final ids = {...whole.keys, ...rest.keys}.toList()..sort();
    return {
      for (final id in ids) id: (whole[id] ?? 0) * stepMinor + (rest[id] ?? 0),
    };
  }
  final Map<String, int> out;
  switch (rule) {
    case EqualSplit(:final memberIds):
      out = _equal(totalMinor, memberIds);
    case ExactSplit(:final amountsMinor):
      out = _exact(totalMinor, amountsMinor);
    case PercentSplit(:final basisPoints):
      _checkWeights(basisPoints);
      final sum = basisPoints.values.fold(0, (a, b) => a + b);
      if (sum != 10000) {
        throw const SplitError(
          SplitErrorKind.percentNotHundred,
          'Percentages must add to 100%',
        );
      }
      out = _largestRemainder(totalMinor, basisPoints);
    case SharesSplit(:final shares):
      _checkWeights(shares);
      out = _largestRemainder(totalMinor, shares);
  }
  // Canonical order: sorted by id, so output never depends on input order.
  final ids = out.keys.where((k) => out[k]! > 0).toList()..sort();
  return {for (final id in ids) id: out[id]!};
}

Map<String, int> _equal(int total, Set<String> memberIds) {
  if (memberIds.isEmpty) {
    throw const SplitError(
      SplitErrorKind.noMembers,
      'No members to split with',
    );
  }
  final ids = memberIds.toList()..sort();
  final base = total ~/ ids.length;
  final remainder = total % ids.length;
  return {
    for (var i = 0; i < ids.length; i++) ids[i]: base + (i < remainder ? 1 : 0),
  };
}

Map<String, int> _exact(int total, Map<String, int> amounts) {
  if (amounts.isEmpty) {
    throw const SplitError(
      SplitErrorKind.noMembers,
      'No members to split with',
    );
  }
  if (amounts.values.any((v) => v < 0)) {
    throw const SplitError(
      SplitErrorKind.negativeValue,
      'Amounts must not be negative',
    );
  }
  final sum = amounts.values.fold(0, (a, b) => a + b);
  if (sum != total) {
    throw SplitError(
      SplitErrorKind.exactMismatch,
      'Amounts add to $sum, expected $total',
      diffMinor: total - sum,
    );
  }
  return Map.of(amounts);
}

void _checkWeights(Map<String, int> weights) {
  if (weights.isEmpty) {
    throw const SplitError(
      SplitErrorKind.noMembers,
      'No members to split with',
    );
  }
  if (weights.values.any((v) => v < 0)) {
    throw const SplitError(
      SplitErrorKind.negativeValue,
      'Weights must not be negative',
    );
  }
}

Map<String, int> _largestRemainder(int total, Map<String, int> weights) {
  final sumW = weights.values.fold(0, (a, b) => a + b);
  if (sumW == 0) {
    throw const SplitError(
      SplitErrorKind.zeroWeights,
      'At least one weight must be above zero',
    );
  }
  final maxW = weights.values.reduce((a, b) => a > b ? a : b);
  if (maxW != 0 && total > _kMaxSafe ~/ maxW) {
    throw const SplitError(
      SplitErrorKind.overflow,
      'Amount too large to split',
    );
  }

  final ids = weights.keys.toList()..sort();
  final floors = <String, int>{};
  final rems = <String, int>{};
  var assigned = 0;
  for (final id in ids) {
    final num = total * weights[id]!;
    floors[id] = num ~/ sumW;
    rems[id] = num % sumW;
    assigned += floors[id]!;
  }
  var leftover = total - assigned;
  // Largest fractional remainder first; ties by member id.
  final order = [...ids]
    ..sort((a, b) {
      final c = rems[b]!.compareTo(rems[a]!);
      return c != 0 ? c : a.compareTo(b);
    });
  for (final id in order) {
    if (leftover == 0) break;
    floors[id] = floors[id]! + 1;
    leftover--;
  }
  return floors;
}
