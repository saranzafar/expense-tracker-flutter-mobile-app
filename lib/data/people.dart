/// People, group positions and the Groups badge — data for the Person page,
/// Home "Up next", Money rows and search links. No UI.
///
/// API:
/// - [peopleLedgerProvider] — `StreamProvider<PeopleLedger>`: every loan with
///   its repaid total, and every listed group with full member balances
///   ([GroupLedger.net], [GroupLedger.transfers]). One combined drift watch
///   shared by everything below.
/// - [personSummaryProvider] — an autoDispose `Provider.family` of
///   `AsyncValue<PersonSummary>` keyed by a name. Matches loan
///   counterparties and group member display names by [personKey] (case- and
///   whitespace-insensitive, exact).
/// - [peopleIndexProvider] — `Provider<AsyncValue<List<PersonIndexEntry>>>`:
///   every known person with their net, sorted by name.
/// - [groupsBadgeCountProvider] — `Provider<AsyncValue<int>>`: listed groups
///   where my net ≠ 0, in **any** currency.
///
/// Money rules: loans are ledger-currency, so they always count. A group's
/// balances are in the group's own currency, so only groups whose currency
/// equals the app currency feed money totals (no FX); other-currency groups
/// still appear per group with [PersonGroupNet.inAppCurrency] false, and still
/// count in the badge.
///
/// "Listed" groups are those `watchGroups` shows: not deleted, and I have not
/// left. "Me" is `Groups.myMemberId`; a group without one has no position.
/// Loans with `returned` set (settled, or forgiven via `markLoanReturned`)
/// and loans fully repaid are not outstanding at any amount.
library;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';

import '../core/balances.dart';
import 'database.dart';
import 'providers.dart';
import 'screen_common.dart';
import 'settings_repo.dart';

// ── Ledger snapshot ───────────────────────────────────────────────────────────

/// A loan record with its repayments folded in.
class LoanLedgerEntry {
  const LoanLedgerEntry({required this.loan, required this.repaidMinor});

  final RecordRow loan;
  final int repaidMinor;

  MoneyDirection get direction => loan.type == RecordType.loanGiven
      ? MoneyDirection.toYou
      : MoneyDirection.youOwe;

  /// `principal − repaid`, clamped at zero; zero once `returned` is set.
  int get outstandingMinor {
    if (loan.returned) return 0;
    final left = loan.amountMinor - repaidMinor;
    return left > 0 ? left : 0;
  }

  bool get isOpen => outstandingMinor > 0;
}

/// One listed group with everyone's balance.
class GroupLedger {
  const GroupLedger({
    required this.group,
    required this.members,
    required this.net,
    required this.transfers,
  });

  final GroupRow group;
  final List<GroupMemberRow> members;

  /// memberId → net minor units in the group's currency. Positive = is owed.
  final Map<String, int> net;

  /// Settle-up suggestions, the same rule as `groupBalancesProvider`:
  /// simplified when the group asks for it, plain pairwise otherwise.
  final List<Transfer> transfers;

  String? get myMemberId => group.myMemberId;

  /// My net position; 0 when "me" is unknown.
  int get myNetMinor => myMemberId == null ? 0 : (net[myMemberId] ?? 0);

  /// What [memberId] owes me, from the suggested transfers. Negative = I owe
  /// them. 0 when "me" is unknown.
  int netWithMe(String memberId) {
    final me = myMemberId;
    if (me == null || memberId == me) return 0;
    var n = 0;
    for (final t in transfers) {
      if (t.from == memberId && t.to == me) n += t.amountMinor;
      if (t.from == me && t.to == memberId) n -= t.amountMinor;
    }
    return n;
  }

  bool inCurrency(String code) =>
      group.currency.toUpperCase() == code.toUpperCase();
}

class PeopleLedger {
  const PeopleLedger({required this.loans, required this.groups});

  /// Every loan record (either direction, settled or not), newest first.
  final List<LoanLedgerEntry> loans;

  /// Listed groups, alphabetical.
  final List<GroupLedger> groups;

  static const empty = PeopleLedger(loans: [], groups: []);
}

extension PeopleLedgerQueries on AppDatabase {
  /// Loans + repaid totals + every group table, folded into a [PeopleLedger].
  Stream<PeopleLedger> watchPeopleLedger() {
    final loanRows = (select(records)
          ..where((r) => r.type.isInValues(
              const [RecordType.loanGiven, RecordType.loanTaken]))
          ..orderBy([(r) => OrderingTerm.desc(r.occurredAt)]))
        .watch();
    return Rx.combineLatest7<
        List<RecordRow>,
        Map<String, int>,
        List<GroupRow>,
        List<GroupMemberRow>,
        List<GroupExpenseRow>,
        List<ExpenseShareRow>,
        List<SettlementRow>,
        PeopleLedger>(
      loanRows,
      watchRepaidTotals(),
      (select(groups)
            ..where((g) => g.deletedAt.isNull())
            ..orderBy([(g) => OrderingTerm.asc(g.name)]))
          .watch(),
      (select(groupMembers)
            ..orderBy([(m) => OrderingTerm.asc(m.displayName)]))
          .watch(),
      (select(groupExpenses)..where((e) => e.deletedAt.isNull())).watch(),
      select(expenseShares).watch(),
      (select(settlements)..where((s) => s.deletedAt.isNull())).watch(),
      buildPeopleLedger,
    );
  }
}

/// Pure fold behind [PeopleLedgerQueries.watchPeopleLedger].
PeopleLedger buildPeopleLedger(
  List<RecordRow> loanRows,
  Map<String, int> repaid,
  List<GroupRow> groupRows,
  List<GroupMemberRow> memberRows,
  List<GroupExpenseRow> expenseRows,
  List<ExpenseShareRow> shareRows,
  List<SettlementRow> settlementRows,
) {
  final membersBy = <String, List<GroupMemberRow>>{};
  for (final m in memberRows) {
    (membersBy[m.groupId] ??= []).add(m);
  }
  final sharesBy = <String, Map<String, int>>{};
  for (final s in shareRows) {
    (sharesBy[s.expenseId] ??= {})[s.memberId] = s.owedMinor;
  }
  final expensesBy = <String, List<GroupExpenseLite>>{};
  for (final e in expenseRows) {
    (expensesBy[e.groupId] ??= []).add(GroupExpenseLite(
        paidBy: e.paidByMemberId, shares: sharesBy[e.id] ?? const {}));
  }
  final settlementsBy = <String, List<SettlementLite>>{};
  for (final s in settlementRows) {
    (settlementsBy[s.groupId] ??= []).add(SettlementLite(
        from: s.fromMemberId, to: s.toMemberId, amountMinor: s.amountMinor));
  }

  final ledgers = <GroupLedger>[];
  for (final g in groupRows) {
    final members = membersBy[g.id] ?? const <GroupMemberRow>[];
    // Same rule as watchGroups: a group I have left drops out of the list.
    final me = g.myMemberId;
    final iLeft = me != null &&
        members.any((m) => m.id == me && m.leftAt != null);
    if (iLeft) continue;
    final exps = expensesBy[g.id] ?? const <GroupExpenseLite>[];
    final setts = settlementsBy[g.id] ?? const <SettlementLite>[];
    final net = netBalances(expenses: exps, settlements: setts);
    ledgers.add(GroupLedger(
      group: g,
      members: members,
      net: net,
      transfers: g.simplifyDebts
          ? simplifyDebts(net)
          : pairwiseDebts(expenses: exps, settlements: setts),
    ));
  }

  return PeopleLedger(
    loans: [
      for (final r in loanRows)
        LoanLedgerEntry(loan: r, repaidMinor: repaid[r.id] ?? 0),
    ],
    groups: ledgers,
  );
}

final peopleLedgerProvider = StreamProvider<PeopleLedger>(
    (ref) => ref.watch(databaseProvider).watchPeopleLedger());

// ── Person ───────────────────────────────────────────────────────────────────

/// One open loan with a person (outstanding > 0).
class PersonLoan {
  const PersonLoan(this.entry);
  final LoanLedgerEntry entry;

  String get loanId => entry.loan.id;
  MoneyDirection get direction => entry.direction;
  int get principalMinor => entry.loan.amountMinor;
  int get repaidMinor => entry.repaidMinor;
  int get outstandingMinor => entry.outstandingMinor;
  DateTime? get dueAt => entry.loan.expectedReturnAt;
  DateTime get occurredAt => entry.loan.occurredAt;
}

/// A person's position in one group.
class PersonGroupNet {
  const PersonGroupNet({
    required this.groupId,
    required this.groupName,
    required this.currencyCode,
    required this.memberId,
    required this.netMinor,
    required this.inAppCurrency,
  });

  final String groupId;
  final String groupName;
  final String currencyCode;
  final String memberId;

  /// What they owe me in this group (negative = I owe them), in
  /// [currencyCode]. Only summed into [PersonSummary.totalNetMinor] when
  /// [inAppCurrency].
  final int netMinor;
  final bool inAppCurrency;
}

class PersonSummary {
  const PersonSummary({
    required this.key,
    required this.displayName,
    required this.loans,
    required this.groups,
  });

  /// [personKey] of the name.
  final String key;

  /// The name as written on the most recent loan, else in the first group
  /// (alphabetical); trimmed. The query itself when the person is unknown.
  final String displayName;

  /// Open loans only, newest first.
  final List<PersonLoan> loans;

  /// Every listed group the person is a member of (excluding me), including
  /// settled-up ones (net 0) and other-currency ones.
  final List<PersonGroupNet> groups;

  bool get isKnown => loans.isNotEmpty || groups.isNotEmpty;

  int get loansOwedToYouMinor => loans
      .where((l) => l.direction == MoneyDirection.toYou)
      .fold(0, (a, l) => a + l.outstandingMinor);

  int get loansYouOweMinor => loans
      .where((l) => l.direction == MoneyDirection.youOwe)
      .fold(0, (a, l) => a + l.outstandingMinor);

  /// Σ per-group net over app-currency groups.
  int get groupNetMinor => groups
      .where((g) => g.inAppCurrency)
      .fold(0, (a, g) => a + g.netMinor);

  /// Positive = they owe me overall. Loans + app-currency groups.
  int get totalNetMinor =>
      loansOwedToYouMinor - loansYouOweMinor + groupNetMinor;
}

/// Builds the summary for [name] from a ledger. Pure; used by the provider.
PersonSummary summarizePerson(
    PeopleLedger ledger, String name, String appCurrencyCode) {
  final key = personKey(name);
  String? display;
  final loans = <PersonLoan>[];
  for (final e in ledger.loans) {
    final cp = e.loan.counterparty;
    if (cp == null || personKey(cp) != key) continue;
    display ??= cp.trim();
    if (e.isOpen) loans.add(PersonLoan(e));
  }
  final groups = <PersonGroupNet>[];
  for (final g in ledger.groups) {
    for (final m in g.members) {
      if (m.id == g.myMemberId || personKey(m.displayName) != key) continue;
      display ??= m.displayName.trim();
      groups.add(PersonGroupNet(
        groupId: g.group.id,
        groupName: g.group.name,
        currencyCode: g.group.currency,
        memberId: m.id,
        netMinor: g.netWithMe(m.id),
        inAppCurrency: g.inCurrency(appCurrencyCode),
      ));
    }
  }
  return PersonSummary(
    key: key,
    displayName: display ?? name.trim(),
    loans: loans,
    groups: groups,
  );
}

/// autoDispose: keyed by free text (any name a screen links to).
final personSummaryProvider = Provider.autoDispose
    .family<AsyncValue<PersonSummary>, String>((ref, name) {
  final code = ref.watch(currencyProvider.select((c) => c.code));
  return ref
      .watch(peopleLedgerProvider)
      .whenData((l) => summarizePerson(l, name, code));
});

class PersonIndexEntry {
  const PersonIndexEntry({
    required this.key,
    required this.displayName,
    required this.netMinor,
  });

  final String key;
  final String displayName;

  /// Same meaning as [PersonSummary.totalNetMinor].
  final int netMinor;
}

/// Every known person: loan counterparties (settled loans included, so past
/// people stay linkable) and members of listed groups other than me.
List<PersonIndexEntry> buildPeopleIndex(
    PeopleLedger ledger, String appCurrencyCode) {
  final names = <String, String>{}; // key → first-seen display name
  for (final e in ledger.loans) {
    final cp = e.loan.counterparty;
    if (cp == null || cp.trim().isEmpty) continue;
    names.putIfAbsent(personKey(cp), () => cp.trim());
  }
  for (final g in ledger.groups) {
    for (final m in g.members) {
      if (m.id == g.myMemberId || m.displayName.trim().isEmpty) continue;
      names.putIfAbsent(personKey(m.displayName), () => m.displayName.trim());
    }
  }
  final out = [
    for (final e in names.entries)
      PersonIndexEntry(
        key: e.key,
        displayName: e.value,
        netMinor: summarizePerson(ledger, e.value, appCurrencyCode).totalNetMinor,
      ),
  ]..sort((a, b) => a.key.compareTo(b.key));
  return out;
}

final peopleIndexProvider = Provider<AsyncValue<List<PersonIndexEntry>>>((ref) {
  final code = ref.watch(currencyProvider.select((c) => c.code));
  return ref
      .watch(peopleLedgerProvider)
      .whenData((l) => buildPeopleIndex(l, code));
});

// ── Groups badge ─────────────────────────────────────────────────────────────

/// Listed groups where my net ≠ 0, in any currency (a count needs no FX).
int groupsBadgeCount(PeopleLedger ledger) =>
    ledger.groups.where((g) => g.myNetMinor != 0).length;

final groupsBadgeCountProvider = Provider<AsyncValue<int>>(
    (ref) => ref.watch(peopleLedgerProvider).whenData(groupsBadgeCount));
