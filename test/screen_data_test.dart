import 'dart:async';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/currency.dart';
import 'package:xpense_traker/core/date_range.dart';
import 'package:xpense_traker/data/activity_filter.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/insights.dart';
import 'package:xpense_traker/data/people.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/screen_common.dart';
import 'package:xpense_traker/data/settings_repo.dart';
import 'package:xpense_traker/data/up_next.dart';

class _FixedCurrency extends CurrencyNotifier {
  _FixedCurrency(this.code);
  final String code;
  @override
  CurrencyOption build() => currencyByCode(code);
}

/// Thursday. Its week runs Mon 7 – Sun 13 December 2026.
final _now = DateTime(2026, 12, 10, 15);

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => db.close());

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      currencyProvider.overrideWith(() => _FixedCurrency('INR')),
      clockProvider.overrideWithValue(() => _now),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  /// First data value of a provider exposing an AsyncValue. Keeps a listener
  /// so autoDispose providers stay alive while we wait.
  Future<T> settle<T>(
      ProviderContainer c, ProviderListenable<AsyncValue<T>> p) async {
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

  Future<String> cat(String name) async => (await db.addCategory(name)).id;

  Future<String> record(RecordType type, int amount, DateTime at,
      {String? categoryId,
      String? counterparty,
      DateTime? due}) async {
    final row = await db.into(db.records).insertReturning(RecordsCompanion.insert(
          amountMinor: amount,
          type: type,
          occurredAt: at,
          categoryId: Value(categoryId),
          counterparty: Value(counterparty),
          expectedReturnAt: Value(due),
        ));
    return row.id;
  }

  /// A group where "me" + [others] are members. Returns (groupId, me, ids).
  Future<(String, String, Map<String, String>)> mkGroup(
      String name, String currency, List<String> others) async {
    final gid = await db.createGroupLocal(
      name: name,
      currency: currency,
      ownerUserId: 'u1',
      ownerDisplayName: 'Me',
      placeholderNames: others,
    );
    final ms = await db.groupMembersOnce(gid);
    final me = ms.firstWhere((m) => m.userId == 'u1').id;
    return (gid, me, {for (final m in ms) if (m.id != me) m.displayName: m.id});
  }

  var expSeq = 0;
  Future<void> groupExpense(String gid, String me, String paidBy,
      Map<String, int> shares,
      {DateTime? at}) {
    final total = shares.values.fold(0, (a, b) => a + b);
    return db.saveGroupExpense(
      expense: GroupExpensesCompanion.insert(
        id: 'e${expSeq++}',
        groupId: gid,
        paidByMemberId: paidBy,
        amountMinor: total,
        occurredAt: at ?? _now,
        splitMode: 'exact',
        createdByMemberId: me,
        updatedByMemberId: me,
      ),
      shares: shares,
      myMemberId: me,
    );
  }

  group('empty database', () {
    test('every provider yields an empty, zero result', () async {
      final c = container();
      final week =
          await c.read(insightsProvider(InsightsQuery(InsightsPeriod.week, _now)).future);
      expect(week.totalMinor, 0);
      expect(week.previousTotalMinor, 0);
      expect(week.buckets, hasLength(7));
      expect(week.buckets.every((b) => b.totalMinor == 0), isTrue);
      expect(week.categories, isEmpty);
      expect(week.biggestDay, isNull);
      expect(week.changeVsPrevious, isNull);
      expect(week.avgPerDayMinor, 0);
      expect(week.groupShare, 0);

      final month = await c
          .read(insightsProvider(InsightsQuery(InsightsPeriod.month, _now)).future);
      expect(month.buckets, hasLength(31));
      final year = await c
          .read(insightsProvider(InsightsQuery(InsightsPeriod.year, _now)).future);
      expect(year.buckets, hasLength(12));

      final mtd = await c.read(monthSoFarProvider.future);
      expect(mtd.totalMinor, 0);
      expect(mtd.top, isEmpty);
      expect(mtd.otherMinor, 0);

      expect(await settle(c, upNextProvider), isEmpty);
      expect(await settle(c, peopleIndexProvider), isEmpty);
      expect(await settle(c, groupsBadgeCountProvider), 0);
      final p = await settle(c, personSummaryProvider('Ali'));
      expect(p.isKnown, isFalse);
      expect(p.totalNetMinor, 0);
      expect(p.displayName, 'Ali');
    });
  });

  group('insights', () {
    test('query keys snap to the period start', () {
      final a = InsightsQuery(InsightsPeriod.week, DateTime(2026, 12, 7));
      final b = InsightsQuery(InsightsPeriod.week, DateTime(2026, 12, 13, 23));
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a.start, DateTime(2026, 12, 7));
      expect(a.end, DateTime(2026, 12, 14));
      expect(a.previousStart, DateTime(2026, 11, 30));
      expect(InsightsQuery(InsightsPeriod.month, _now),
          isNot(InsightsQuery(InsightsPeriod.year, _now)));
      expect(InsightsQuery(InsightsPeriod.month, DateTime(2026, 1, 15)).previousStart,
          DateTime(2025, 12, 1));
    });

    test('expenses only; mirrors count as my share; ranked categories',
        () async {
      final food = await cat('Food');
      final fuel = await cat('Fuel');
      // Current week (Mon 7 – Thu 10 elapsed).
      await record(RecordType.expense, 3000, DateTime(2026, 12, 7, 9),
          categoryId: food);
      await record(RecordType.expense, 1000, DateTime(2026, 12, 8, 9),
          categoryId: fuel);
      await record(RecordType.expense, 1500, DateTime(2026, 12, 8, 20),
          categoryId: fuel);
      await record(RecordType.expense, 500, DateTime(2026, 12, 9)); // uncategorised
      // Never spending.
      await record(RecordType.income, 99999, DateTime(2026, 12, 8));
      await record(RecordType.loanGiven, 7777, DateTime(2026, 12, 8),
          counterparty: 'Ali');
      // Previous week: 2000 on Mon (within the first 4 days), 4000 on Sun.
      await record(RecordType.expense, 2000, DateTime(2026, 11, 30));
      await record(RecordType.expense, 4000, DateTime(2026, 12, 6));
      // Group mirror: my share is 200 of 1000, on Wednesday.
      final (gid, me, o) = await mkGroup('Flat', 'INR', ['A', 'B', 'C', 'D']);
      await groupExpense(gid, me, me,
          {me: 200, for (final id in o.values) id: 200},
          at: DateTime(2026, 12, 9, 12));

      final c = container();
      final i = await c
          .read(insightsProvider(InsightsQuery(InsightsPeriod.week, _now)).future);
      expect(i.totalMinor, 3000 + 1000 + 1500 + 500 + 200);
      expect(i.groupMirrorMinor, 200);
      expect(i.groupShare, closeTo(200 / 6200, 1e-9));
      expect(i.previousTotalMinor, 6000);
      expect(i.previousToDateMinor, 2000); // Sun 6 is past the 4-day cut
      expect(i.changeVsPrevious, closeTo((6200 - 2000) / 2000, 1e-9));
      expect(i.daysInPeriod, 7);
      expect(i.daysElapsed, 4);
      expect(i.avgPerDayMinor, 6200 ~/ 4);
      expect([for (final b in i.buckets) b.totalMinor],
          [3000, 2500, 700, 0, 0, 0, 0]);
      expect(i.biggestDay!.start, DateTime(2026, 12, 7));
      expect(i.biggestDay!.totalMinor, 3000);
      expect([for (final x in i.categories) (x.name, x.totalMinor)], [
        ('Food', 3000),
        ('Fuel', 2500),
        (null, 700), // 500 uncategorised + the mirror (no category match)
      ]);

      // A finished period compares against the whole previous one.
      final last = await c.read(insightsProvider(
              InsightsQuery(InsightsPeriod.week, DateTime(2026, 12, 1)))
          .future);
      expect(last.totalMinor, 6000);
      expect(last.daysElapsed, 7);
      expect(last.biggestDay!.start, DateTime(2026, 12, 6));
    });

    test('year buckets are monthly; a future period has no elapsed days',
        () async {
      await record(RecordType.expense, 100, DateTime(2026, 1, 31, 23));
      await record(RecordType.expense, 300, DateTime(2026, 12, 1));
      await record(RecordType.expense, 50, DateTime(2025, 6, 1));
      final c = container();
      final y = await c
          .read(insightsProvider(InsightsQuery(InsightsPeriod.year, _now)).future);
      expect(y.buckets.first.totalMinor, 100);
      expect(y.buckets.last.totalMinor, 300);
      expect(y.totalMinor, 400);
      expect(y.previousTotalMinor, 50);
      expect(y.daysInPeriod, 365);

      final next = await c.read(insightsProvider(
              InsightsQuery(InsightsPeriod.month, DateTime(2027, 2, 1)))
          .future);
      expect(next.daysElapsed, 0);
      expect(next.avgPerDayMinor, 0);
      expect(next.buckets, hasLength(28));
    });

    test('month so far: top three categories and the rest', () async {
      final ids = [for (final n in ['A', 'B', 'C', 'D', 'E']) await cat(n)];
      final amounts = [500, 400, 300, 200, 100];
      for (var k = 0; k < 5; k++) {
        await record(RecordType.expense, amounts[k], DateTime(2026, 12, 2),
            categoryId: ids[k]);
      }
      await record(RecordType.expense, 9999, DateTime(2026, 11, 30)); // last month
      final m = await container().read(monthSoFarProvider.future);
      expect(m.monthStart, DateTime(2026, 12, 1));
      expect(m.totalMinor, 1500);
      expect([for (final t in m.top) t.name], ['A', 'B', 'C']);
      expect(m.otherMinor, 300);
    });
  });

  group('up next', () {
    test('sorted by urgency; settled, forgiven, repaid and far loans excluded',
        () async {
      // Overdue lent loan, partly repaid.
      final overdue = await record(RecordType.loanGiven, 5000, DateTime(2026, 10, 1),
          counterparty: 'Ali', due: DateTime(2026, 12, 1));
      await db.addLoanPayment(
          loanId: overdue, amountMinor: 1000, paidAt: DateTime(2026, 11, 1));
      // Older overdue borrowed loan: sorts first.
      await record(RecordType.loanTaken, 800, DateTime(2026, 9, 1),
          counterparty: 'Sara', due: DateTime(2026, 11, 20));
      // Due soon (5 days).
      await record(RecordType.loanTaken, 2000, DateTime(2026, 11, 1),
          counterparty: 'Bilal', due: DateTime(2026, 12, 15));
      // Due today: due soon, not overdue.
      await record(RecordType.loanGiven, 300, DateTime(2026, 11, 1),
          counterparty: 'Zed', due: DateTime(2026, 12, 10));
      // Too far out, and no due date: not listed.
      await record(RecordType.loanGiven, 100, DateTime(2026, 11, 1),
          counterparty: 'Far', due: DateTime(2027, 1, 30));
      await record(RecordType.loanGiven, 100, DateTime(2026, 11, 1),
          counterparty: 'Undated');
      // Settled: returned flag.
      final settled = await record(RecordType.loanGiven, 900, DateTime(2026, 9, 1),
          counterparty: 'Settled', due: DateTime(2026, 10, 1));
      await db.markLoanReturned(settled, returned: true);
      // Forgiven: partly repaid, then marked returned early.
      final forgiven = await record(RecordType.loanGiven, 900, DateTime(2026, 9, 1),
          counterparty: 'Forgiven', due: DateTime(2026, 10, 1));
      await db.addLoanPayment(
          loanId: forgiven, amountMinor: 100, paidAt: DateTime(2026, 9, 5));
      await db.markLoanReturned(forgiven, returned: true);
      // Fully repaid (auto-settles).
      final repaid = await record(RecordType.loanTaken, 400, DateTime(2026, 9, 1),
          counterparty: 'Repaid', due: DateTime(2026, 10, 1));
      await db.addLoanPayment(
          loanId: repaid, amountMinor: 400, paidAt: DateTime(2026, 9, 5));

      // Groups: in INR, A owes me 300, B owes me 100; I owe nobody.
      final (gid, me, o) = await mkGroup('Flat', 'INR', ['A', 'B']);
      await groupExpense(gid, me, me, {me: 100, o['A']!: 300, o['B']!: 100});
      // Other currency: excluded from Up next.
      final (uid, ume, uo) = await mkGroup('Trip', 'USD', ['C']);
      await groupExpense(uid, ume, ume, {ume: 10, uo['C']!: 990});

      // Projects: unpaid, ending later; and one fully paid (excluded).
      await db.upsertProject(ProjectsCompanion.insert(
        id: const Value('p1'),
        name: 'Website',
        totalAmountMinor: 10000,
        startDate: DateTime(2026, 11, 1),
        endDate: Value(DateTime(2027, 3, 1)),
      ));
      await db.addProjectPayment(
          projectId: 'p1',
          projectName: 'Website',
          amountMinor: 4000,
          paidAt: DateTime(2026, 11, 5));
      await db.upsertProject(ProjectsCompanion.insert(
        id: const Value('p2'),
        name: 'Paid',
        totalAmountMinor: 100,
        startDate: DateTime(2026, 11, 1),
      ));
      await db.addProjectPayment(
          projectId: 'p2',
          projectName: 'Paid',
          amountMinor: 100,
          paidAt: DateTime(2026, 11, 5));

      final items = await settle(container(), upNextProvider);
      expect([for (final x in items) (x.kind, x.title, x.amountMinor)], [
        (UpNextKind.overdueLoan, 'Sara', 800),
        (UpNextKind.overdueLoan, 'Ali', 4000),
        (UpNextKind.loanDueSoon, 'Zed', 300),
        (UpNextKind.loanDueSoon, 'Bilal', 2000),
        (UpNextKind.groupOwesYou, 'A', 300),
        (UpNextKind.groupOwesYou, 'B', 100),
        (UpNextKind.projectMilestone, 'Website', 6000),
      ]);
      expect(items[0].direction, MoneyDirection.youOwe);
      expect(items[0].overdue, isTrue);
      expect(items[1].direction, MoneyDirection.toYou);
      expect(items[1].target.loanId, overdue);
      expect(items[1].target.personName, 'Ali');
      expect(items[2].overdue, isFalse);
      expect(items[4].target.groupId, gid);
      expect(items[4].target.personName, 'A');
      expect(items[4].dueAt, isNull);
      expect(items[6].target.projectId, 'p1');
      expect(items[6].dueAt, DateTime(2027, 3, 1));
    });
  });

  group('people', () {
    test('name match is case- and whitespace-insensitive and exact', () async {
      await record(RecordType.loanGiven, 5000, DateTime(2026, 11, 1),
          counterparty: '  ali  KHAN ');
      await record(RecordType.loanTaken, 1200, DateTime(2026, 11, 2),
          counterparty: 'Ali Khan');
      // Settled loan with the same person: not outstanding.
      final s = await record(RecordType.loanGiven, 700, DateTime(2026, 10, 1),
          counterparty: 'ali khan');
      await db.markLoanReturned(s, returned: true);
      // A different person whose name is a prefix.
      await record(RecordType.loanGiven, 999, DateTime(2026, 11, 1),
          counterparty: 'Ali');

      // INR group: Ali Khan owes me 300. USD group: owes me 50 (foreign).
      final (gid, me, o) = await mkGroup('Flat', 'INR', ['ALI KHAN', 'B']);
      await groupExpense(gid, me, me, {me: 100, o['ALI KHAN']!: 300, o['B']!: 100});
      final (uid, ume, uo) = await mkGroup('Trip', 'USD', ['Ali   Khan']);
      await groupExpense(uid, ume, ume, {ume: 50, uo['Ali   Khan']!: 50});
      // INR group where I owe Ali Khan 80.
      final (hid, hme, ho) = await mkGroup('House', 'INR', ['ali khan']);
      await groupExpense(hid, hme, ho['ali khan']!, {hme: 80, ho['ali khan']!: 20});

      final c = container();
      final p = await settle(c, personSummaryProvider(' Ali   khan'));
      expect(p.isKnown, isTrue);
      expect(p.key, 'ali khan');
      expect(p.displayName, 'Ali Khan'); // as on the newest loan, trimmed
      expect(p.loans, hasLength(2));
      expect(p.loansOwedToYouMinor, 5000);
      expect(p.loansYouOweMinor, 1200);
      expect({for (final g in p.groups) g.groupName: (g.netMinor, g.inAppCurrency)}, {
        'Flat': (300, true),
        'Trip': (50, false),
        'House': (-80, true),
      });
      expect(p.groupNetMinor, 220);
      expect(p.totalNetMinor, 5000 - 1200 + 220);

      final ali = await settle(c, personSummaryProvider('ALI'));
      expect(ali.loansOwedToYouMinor, 999);
      expect(ali.groups, isEmpty);

      final index = await settle(c, peopleIndexProvider);
      expect([for (final e in index) (e.key, e.netMinor)], [
        ('ali', 999),
        ('ali khan', 4020),
        ('b', 100),
      ]);
      // "Me" is never a person.
      expect(index.any((e) => e.key == 'me'), isFalse);
    });

    test('a left group drops out of person totals and the badge', () async {
      final (gid, me, o) = await mkGroup('Old', 'INR', ['Ali']);
      await groupExpense(gid, me, me, {me: 100, o['Ali']!: 100});
      await db.leaveGroup(gid);
      final c = container();
      final p = await settle(c, personSummaryProvider('ali'));
      expect(p.groups, isEmpty);
      expect(await settle(c, groupsBadgeCountProvider), 0);
    });
  });

  group('groups badge', () {
    test('counts unsettled groups in any currency, not settled ones', () async {
      final (a, ame, ao) = await mkGroup('INR owed', 'INR', ['X']);
      await groupExpense(a, ame, ame, {ame: 100, ao['X']!: 100});
      final (b, bme, bo) = await mkGroup('USD owe', 'USD', ['Y']);
      await groupExpense(b, bme, bo['Y']!, {bme: 100, bo['Y']!: 100});
      // Settled to zero.
      final (z, zme, zo) = await mkGroup('Even', 'INR', ['Q']);
      await groupExpense(z, zme, zme, {zme: 100, zo['Q']!: 100});
      await db.recordSettlement(
          groupId: z, fromMemberId: zo['Q']!, toMemberId: zme, amountMinor: 100);
      // No expenses at all.
      await mkGroup('Empty', 'INR', ['R']);
      expect(await settle(container(), groupsBadgeCountProvider), 2);
    });
  });

  group('activity filter', () {
    test('request is consumed once; keys compare by value', () {
      final c = container();
      expect(c.read(activityFilterProvider), isNull);
      final f = ActivityFilter(
          type: RecordsFilter.incomeOnly,
          categoryIds: ['b', 'a'],
          range: DateRangeFilter.month);
      c.read(activityFilterProvider.notifier).request(f);
      expect(
          c.read(activityFilterProvider),
          ActivityFilter(
              type: RecordsFilter.incomeOnly,
              categoryIds: ['a', 'b'],
              range: DateRangeFilter.month));
      expect(c.read(activityFilterProvider.notifier).consume(), f);
      expect(c.read(activityFilterProvider), isNull);
      expect(c.read(activityFilterProvider.notifier).consume(), isNull);

      final byCat = ActivityFilter.category('food');
      expect(byCat.type, RecordsFilter.expenseOnly);
      expect(byCat.categoryIds, ['food']);
      expect(byCat.range, isNull);
    });
  });
}
