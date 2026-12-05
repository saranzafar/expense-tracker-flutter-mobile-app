import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/currency.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/people.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/screen_common.dart';
import 'package:xpense_traker/data/settings_repo.dart';

class _FixedCurrency extends CurrencyNotifier {
  @override
  CurrencyOption build() => currencyByCode('PKR');
}

/// The Person page's data: who matches a name, and the one number that sums
/// loans and groups. Against the in-memory database, through the providers
/// the page reads.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        currencyProvider.overrideWith(_FixedCurrency.new),
        clockProvider.overrideWithValue(() => DateTime(2026, 12, 5)),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<T> settle<T>(
    ProviderContainer c,
    ProviderListenable<AsyncValue<T>> p,
  ) async {
    final done = Completer<T>();
    final sub = c.listen<AsyncValue<T>>(p, (_, next) {
      if (done.isCompleted) return;
      if (next.hasError) done.completeError(next.error!);
      if (next.hasValue) done.complete(next.value as T);
    }, fireImmediately: true);
    try {
      return await done.future.timeout(const Duration(seconds: 5));
    } finally {
      sub.close();
    }
  }

  Future<String> loan(RecordType type, int amount, String counterparty) async {
    final row = await db
        .into(db.records)
        .insertReturning(
          RecordsCompanion.insert(
            amountMinor: amount,
            type: type,
            occurredAt: DateTime(2026, 11, 1),
            counterparty: Value(counterparty),
          ),
        );
    return row.id;
  }

  Future<(String, String, Map<String, String>)> mkGroup(
    String name,
    String currency,
    List<String> others,
  ) async {
    final gid = await db.createGroupLocal(
      name: name,
      currency: currency,
      ownerUserId: 'u1',
      ownerDisplayName: 'Me',
      placeholderNames: others,
    );
    final ms = await db.groupMembersOnce(gid);
    final me = ms.firstWhere((m) => m.userId == 'u1').id;
    return (
      gid,
      me,
      {
        for (final m in ms)
          if (m.id != me) m.displayName: m.id,
      },
    );
  }

  var seq = 0;
  Future<void> expense(
    String gid,
    String me,
    String paidBy,
    Map<String, int> shares,
  ) {
    final total = shares.values.fold(0, (a, b) => a + b);
    return db.saveGroupExpense(
      expense: GroupExpensesCompanion.insert(
        id: 'x${seq++}',
        groupId: gid,
        paidByMemberId: paidBy,
        amountMinor: total,
        occurredAt: DateTime(2026, 11, 2),
        splitMode: 'exact',
        createdByMemberId: me,
        updatedByMemberId: me,
      ),
      shares: shares,
      myMemberId: me,
    );
  }

  group('matching', () {
    test('case and whitespace do not matter; a different name does', () async {
      await loan(RecordType.loanGiven, 3000, 'Zara Khan');
      await loan(RecordType.loanGiven, 2000, '  zara   KHAN ');
      await loan(RecordType.loanGiven, 900, 'Zara');
      await loan(RecordType.loanGiven, 400, 'Zara Khanum');

      final c = container();
      for (final q in ['Zara Khan', 'ZARA KHAN', ' zara  khan ']) {
        final s = await settle(c, personSummaryProvider(q));
        expect(s.loans, hasLength(2), reason: q);
        expect(s.loansOwedToYouMinor, 5000, reason: q);
      }
      final zara = await settle(c, personSummaryProvider('zara'));
      expect(zara.loansOwedToYouMinor, 900);
    });

    test(
      'a loan counterparty and a group member are the same person',
      () async {
        await loan(RecordType.loanGiven, 5000, 'Ali');
        final (gid, me, o) = await mkGroup('Flat 4B', 'PKR', ['ALI']);
        await expense(gid, me, me, {me: 600, o['ALI']!: 1200});

        final s = await settle(container(), personSummaryProvider('ali'));
        expect(s.isKnown, isTrue);
        expect(s.displayName, 'Ali');
        expect(s.loans.single.outstandingMinor, 5000);
        expect(s.groups.single.groupName, 'Flat 4B');
        expect(s.groups.single.netMinor, 1200);
        expect(s.totalNetMinor, 6200);
      },
    );

    test('an unknown name is not an error, just unknown', () async {
      await loan(RecordType.loanGiven, 5000, 'Ali');
      final s = await settle(container(), personSummaryProvider('Nobody'));
      expect(s.isKnown, isFalse);
      expect(s.displayName, 'Nobody');
      expect(s.totalNetMinor, 0);
    });

    test('I am never a person, even when my display name matches', () async {
      final (gid, me, o) = await mkGroup('Trip', 'PKR', ['Sam']);
      await expense(gid, me, o['Sam']!, {me: 300, o['Sam']!: 300});
      final s = await settle(container(), personSummaryProvider('me'));
      expect(s.groups, isEmpty);
    });
  });

  group('totals', () {
    test('loans count what is outstanding, not the principal', () async {
      final id = await loan(RecordType.loanGiven, 30000, 'Zara');
      await db.addLoanPayment(
        loanId: id,
        amountMinor: 12000,
        paidAt: DateTime(2026, 11, 20),
      );
      final owe = await loan(RecordType.loanTaken, 8000, 'zara');
      await db.addLoanPayment(
        loanId: owe,
        amountMinor: 3000,
        paidAt: DateTime(2026, 11, 21),
      );

      final s = await settle(container(), personSummaryProvider('Zara'));
      expect(s.loansOwedToYouMinor, 18000);
      expect(s.loansYouOweMinor, 5000);
      expect(s.totalNetMinor, 13000);
      final lent = s.loans.firstWhere((l) => l.loanId == id);
      expect(lent.principalMinor, 30000);
      expect(lent.repaidMinor, 12000);
    });

    test('settled, forgiven and fully repaid loans drop out', () async {
      final forgiven = await loan(RecordType.loanGiven, 1000, 'Ali');
      await db.markLoanReturned(forgiven, returned: true);
      final repaid = await loan(RecordType.loanGiven, 2000, 'Ali');
      await db.addLoanPayment(
        loanId: repaid,
        amountMinor: 2000,
        paidAt: DateTime(2026, 11, 3),
      );
      await loan(RecordType.loanGiven, 700, 'Ali');

      final s = await settle(container(), personSummaryProvider('Ali'));
      expect(s.loans, hasLength(1));
      expect(s.totalNetMinor, 700);
    });

    test('I owe them: the total is negative', () async {
      await loan(RecordType.loanTaken, 9500, 'Father');
      final s = await settle(container(), personSummaryProvider('father'));
      expect(s.totalNetMinor, -9500);
    });

    test('groups in another currency are listed but never summed', () async {
      final (pk, pme, po) = await mkGroup('Home', 'PKR', ['Hamza']);
      await expense(pk, pme, po['Hamza']!, {pme: 2200, po['Hamza']!: 2200});
      final (us, ume, uo) = await mkGroup('Trip', 'USD', ['Hamza']);
      await expense(us, ume, ume, {ume: 50, uo['Hamza']!: 70});

      final s = await settle(container(), personSummaryProvider('Hamza'));
      expect(
        {for (final g in s.groups) g.groupName: (g.netMinor, g.inAppCurrency)},
        {'Home': (-2200, true), 'Trip': (70, false)},
      );
      expect(s.groupNetMinor, -2200);
      expect(s.totalNetMinor, -2200);
    });

    test('the people index carries the same total', () async {
      await loan(RecordType.loanGiven, 5000, 'Ali');
      final (gid, me, o) = await mkGroup('Flat', 'PKR', ['ali']);
      await expense(gid, me, o['ali']!, {me: 400, o['ali']!: 100});

      final c = container();
      final index = await settle(c, peopleIndexProvider);
      final ali = index.singleWhere((e) => e.key == 'ali');
      final s = await settle(c, personSummaryProvider('ALI'));
      expect(ali.netMinor, s.totalNetMinor);
      expect(ali.netMinor, 5000 - 400);
    });
  });
}
