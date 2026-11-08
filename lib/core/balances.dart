/// Pure-Dart balance engine. Money is `int` minor units.
library;

bool _sameMap(Map<String, int> a, Map<String, int> b) {
  if (a.length != b.length) return false;
  for (final e in a.entries) {
    if (b[e.key] != e.value) return false;
  }
  return true;
}

class GroupExpenseLite {
  const GroupExpenseLite({required this.paidBy, required this.shares});

  final String paidBy;

  /// memberId → owed minor units. The expense total is their sum.
  final Map<String, int> shares;

  int get totalMinor => shares.values.fold(0, (a, b) => a + b);

  @override
  bool operator ==(Object other) =>
      other is GroupExpenseLite &&
      other.paidBy == paidBy &&
      _sameMap(other.shares, shares);

  @override
  int get hashCode => Object.hash(
    paidBy,
    Object.hashAllUnordered(
      shares.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

/// [from] paid [to] [amountMinor] to settle up.
class SettlementLite {
  const SettlementLite({
    required this.from,
    required this.to,
    required this.amountMinor,
  });

  final String from;
  final String to;
  final int amountMinor;

  @override
  bool operator ==(Object other) =>
      other is SettlementLite &&
      other.from == from &&
      other.to == to &&
      other.amountMinor == amountMinor;

  @override
  int get hashCode => Object.hash(from, to, amountMinor);
}

/// [from] owes [to] [amountMinor].
class Transfer {
  const Transfer({
    required this.from,
    required this.to,
    required this.amountMinor,
  });

  final String from;
  final String to;
  final int amountMinor;

  @override
  bool operator ==(Object other) =>
      other is Transfer &&
      other.from == from &&
      other.to == to &&
      other.amountMinor == amountMinor;

  @override
  int get hashCode => Object.hash(from, to, amountMinor);

  @override
  String toString() => 'Transfer($from -> $to, $amountMinor)';
}

/// memberId → net minor units. Positive = is owed money. Sums to exactly 0.
Map<String, int> netBalances({
  required List<GroupExpenseLite> expenses,
  required List<SettlementLite> settlements,
}) {
  final net = <String, int>{};
  void add(String id, int delta) => net[id] = (net[id] ?? 0) + delta;
  for (final e in expenses) {
    add(e.paidBy, e.totalMinor);
    e.shares.forEach((id, owed) => add(id, -owed));
  }
  for (final s in settlements) {
    add(s.from, s.amountMinor);
    add(s.to, -s.amountMinor);
  }
  return net;
}

/// Who owes whom without simplification, netted per member pair. Sorted by
/// (from, to) so the output is order-independent.
List<Transfer> pairwiseDebts({
  required List<GroupExpenseLite> expenses,
  required List<SettlementLite> settlements,
}) {
  // Key is the ordered pair (a, b) with a < b; value > 0 means a owes b.
  final owed = <(String, String), int>{};
  void owes(String debtor, String creditor, int amount) {
    if (debtor == creditor || amount == 0) return;
    if (debtor.compareTo(creditor) < 0) {
      owed.update(
        (debtor, creditor),
        (v) => v + amount,
        ifAbsent: () => amount,
      );
    } else {
      owed.update(
        (creditor, debtor),
        (v) => v - amount,
        ifAbsent: () => -amount,
      );
    }
  }

  for (final e in expenses) {
    e.shares.forEach((id, share) => owes(id, e.paidBy, share));
  }
  for (final s in settlements) {
    owes(s.to, s.from, s.amountMinor); // paying reduces what `from` owes `to`
  }

  final out = <Transfer>[];
  owed.forEach((pair, v) {
    if (v > 0) {
      out.add(Transfer(from: pair.$1, to: pair.$2, amountMinor: v));
    } else if (v < 0) {
      out.add(Transfer(from: pair.$2, to: pair.$1, amountMinor: -v));
    }
  });
  out.sort((a, b) {
    final c = a.from.compareTo(b.from);
    return c != 0 ? c : a.to.compareTo(b.to);
  });
  return out;
}

/// Greedy min-cash-flow. At most n−1 transfers, deterministic.
/// [net] must sum to zero.
List<Transfer> simplifyDebts(Map<String, int> net) {
  if (net.values.fold(0, (a, b) => a + b) != 0) {
    throw ArgumentError('Net balances must sum to zero');
  }
  int bySize(MapEntry<String, int> a, MapEntry<String, int> b) {
    final c = b.value.abs().compareTo(a.value.abs());
    return c != 0 ? c : a.key.compareTo(b.key);
  }

  final creditors = [
    for (final e in net.entries)
      if (e.value > 0) MapEntry(e.key, e.value),
  ]..sort(bySize);
  final debtors = [
    for (final e in net.entries)
      if (e.value < 0) MapEntry(e.key, -e.value),
  ]..sort(bySize);

  final out = <Transfer>[];
  while (creditors.isNotEmpty && debtors.isNotEmpty) {
    final c = creditors.removeAt(0);
    final d = debtors.removeAt(0);
    final amount = c.value < d.value ? c.value : d.value;
    out.add(Transfer(from: d.key, to: c.key, amountMinor: amount));
    if (c.value > amount) {
      creditors.add(MapEntry(c.key, c.value - amount));
      creditors.sort(bySize);
    }
    if (d.value > amount) {
      debtors.add(MapEntry(d.key, d.value - amount));
      debtors.sort(bySize);
    }
  }
  return out;
}
