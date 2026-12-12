import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/date_range.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/filters.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/features/groups/data/group_feed_filter.dart';

/// Key classes: every field is in == and hashCode, and a list field is
/// compared element-wise in canonical order (see category_filter_test).
void main() {
  final now = DateTime(2026, 12, 10, 12);

  group('key classes', () {
    ActivityFilters activity({
      Set<String> cats = const {'a', 'b'},
      int? min,
      int? max,
      RecordSort sort = RecordSort.newest,
      RecordsFilter types = RecordsFilter.all,
    }) => ActivityFilters(
      types: types,
      range: DateRangeFilter.month,
      categoryIds: cats,
      minAmountMinor: min,
      maxAmountMinor: max,
      sort: sort,
    );

    test(
      'ActivityFilters: equal when built separately, in any category order',
      () {
        final a = activity(cats: {'b', 'a'});
        final b = activity(cats: {'a', 'b'});
        expect(a, equals(b));
        expect(a.hashCode, b.hashCode);
      },
    );

    test('ActivityFilters: every field changes equality', () {
      final base = activity();
      for (final other in [
        activity(cats: {'a'}),
        activity(min: 1),
        activity(max: 1),
        activity(sort: RecordSort.dueDate),
        activity(types: RecordsFilter.everything),
      ]) {
        expect(base, isNot(equals(other)));
      }
    });

    test('LoansFilter: every field changes equality and hashCode', () {
      const base = LoansFilter();
      const same = LoansFilter();
      expect(base, equals(same));
      expect(base.hashCode, same.hashCode);
      for (final other in [
        const LoansFilter(direction: LoanTypeFilter.lent),
        const LoansFilter(status: LoanStatusFilter.overdue),
        const LoansFilter(person: 'ali'),
        const LoansFilter(range: DateRangeFilter.month),
        const LoansFilter(minAmountMinor: 1),
        const LoansFilter(maxAmountMinor: 1),
      ]) {
        expect(base, isNot(equals(other)));
      }
    });

    test('ProjectsFilter: category order does not leak into the key', () {
      final a = ProjectsFilter(categoryIds: {'x', 'y'});
      final b = ProjectsFilter(categoryIds: {'y', 'x'});
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(ProjectsFilter(unpaidOnly: true), isNot(equals(ProjectsFilter())));
      expect(
        ProjectsFilter(status: ProjectStatusFilter.completed),
        isNot(equals(ProjectsFilter())),
      );
      expect(
        ProjectsFilter(range: DateRangeFilter.year),
        isNot(equals(ProjectsFilter())),
      );
    });

    test('GroupsFilter and GroupFeedFilter: every field counts', () {
      expect(const GroupsFilter(query: 'a'), isNot(equals(GroupsFilter.none)));
      expect(
        const GroupsFilter(status: GroupStatusFilter.iOwe),
        isNot(equals(GroupsFilter.none)),
      );
      expect(
        const GroupsFilter(query: 'a').hashCode,
        const GroupsFilter(query: 'a').hashCode,
      );
      const base = GroupFeedFilter();
      for (final other in [
        const GroupFeedFilter(memberId: 'm'),
        const GroupFeedFilter(kind: GroupFeedKind.settlements),
        const GroupFeedFilter(range: DateRangeFilter.week),
        const GroupFeedFilter(minAmountMinor: 1),
        const GroupFeedFilter(maxAmountMinor: 1),
      ]) {
        expect(base, isNot(equals(other)));
      }
    });

    test('the SQL query keys include the new amount fields', () {
      RecordsQuery rq(int? min, int? max) => RecordsQuery(
        type: RecordsFilter.all,
        range: DateRangeFilter.all,
        minAmountMinor: min,
        maxAmountMinor: max,
      );
      expect(rq(1, 2), equals(rq(1, 2)));
      expect(rq(1, 2).hashCode, rq(1, 2).hashCode);
      expect(rq(1, 2), isNot(equals(rq(1, 3))));
      expect(rq(1, 2), isNot(equals(rq(null, 2))));

      RecordsTotalsQuery tq(int? min, int? max) => RecordsTotalsQuery(
        type: RecordsFilter.all,
        range: DateRangeFilter.all,
        minAmountMinor: min,
        maxAmountMinor: max,
      );
      expect(tq(1, 2), equals(tq(1, 2)));
      expect(tq(1, 2), isNot(equals(tq(2, 2))));
      expect(tq(1, 2), isNot(equals(tq(1, null))));

      LoansQuery lq(int? min, int? max) => LoansQuery(
        returned: false,
        type: LoanTypeFilter.all,
        range: DateRangeFilter.all,
        minAmountMinor: min,
        maxAmountMinor: max,
      );
      expect(lq(1, 2), equals(lq(1, 2)));
      expect(lq(1, 2).hashCode, lq(1, 2).hashCode);
      expect(lq(1, 2), isNot(equals(lq(1, 3))));
    });

    test('activeCount counts an amount range once and ignores defaults', () {
      final base = activity(cats: {});
      expect(base.activeCountVs(base), 0);
      expect(activity(cats: {}, min: 1, max: 5).activeCountVs(base), 1);
      expect(
        activity(
          cats: {'a'},
          min: 1,
          sort: RecordSort.oldest,
        ).activeCountVs(base),
        3,
      );
      expect(const LoansFilter().activeCount, 0);
      expect(
        const LoansFilter(
          direction: LoanTypeFilter.lent,
          status: LoanStatusFilter.open,
          person: 'ali',
          minAmountMinor: 1,
          maxAmountMinor: 9,
        ).activeCount,
        4,
      );
      expect(ProjectsFilter.none.activeCount, 0);
      expect(
        ProjectsFilter(unpaidOnly: true, categoryIds: {'a'}).activeCount,
        2,
      );
      expect(GroupsFilter.none.activeCount, 0);
      expect(const GroupsFilter(query: 'x').activeCount, 1);
    });
  });

  group('SQL: amount range and new sorts (in-memory db)', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> rec(
      String id,
      int amount, {
      RecordType type = RecordType.expense,
      DateTime? at,
      DateTime? due,
      bool returned = false,
    }) => db
        .into(db.records)
        .insert(
          RecordsCompanion.insert(
            id: Value(id),
            amountMinor: amount,
            type: type,
            occurredAt: at ?? DateTime(2026, 12, 1),
            expectedReturnAt: Value(due),
            returned: Value(returned),
          ),
        );

    Future<List<String>> ids({
      int? min,
      int? max,
      RecordSort sort = RecordSort.newest,
    }) async => [
      for (final r
          in await db
              .watchRecords(
                minAmountMinor: min,
                maxAmountMinor: max,
                sort: sort,
              )
              .first)
        r.id,
    ];

    test('min and max are inclusive and combine', () async {
      await rec('a', 100);
      await rec('b', 500);
      await rec('c', 900);
      expect((await ids(min: 500)).toSet(), {'b', 'c'});
      expect((await ids(max: 500)).toSet(), {'a', 'b'});
      expect(await ids(min: 500, max: 500), ['b']);
      expect(await ids(min: 600, max: 700), isEmpty);
    });

    test('smallest first', () async {
      await rec('a', 300);
      await rec('b', 100);
      await rec('c', 200);
      expect(await ids(sort: RecordSort.smallest), ['b', 'c', 'a']);
    });

    test(
      'due date: open dated loans first by due date, the rest newest first',
      () async {
        await rec('plain-new', 10, at: DateTime(2026, 12, 9));
        await rec(
          'later',
          10,
          type: RecordType.loanGiven,
          at: DateTime(2026, 11, 1),
          due: DateTime(2027, 1, 5),
        );
        await rec(
          'overdue',
          10,
          type: RecordType.loanTaken,
          at: DateTime(2026, 10, 1),
          due: DateTime(2026, 11, 20),
        );
        await rec(
          'settled-dated',
          10,
          type: RecordType.loanGiven,
          at: DateTime(2026, 12, 5),
          due: DateTime(2026, 11, 1),
          returned: true,
        );
        await rec('plain-old', 10, at: DateTime(2026, 8, 1));
        expect(await ids(sort: RecordSort.dueDate), [
          'overdue',
          'later',
          'plain-new',
          'settled-dated',
          'plain-old',
        ]);
      },
    );

    test('Activity stays chronological by default', () async {
      await rec('old', 1, at: DateTime(2026, 1, 1));
      await rec('new', 1, at: DateTime(2026, 6, 1));
      expect(await ids(), ['new', 'old']);
    });
  });

  group('splitLoans', () {
    RecordRow loan(
      String id,
      RecordType type, {
      String? who,
      DateTime? due,
      int amount = 1000,
      bool returned = false,
      DateTime? at,
    }) => RecordRow(
      id: id,
      amountMinor: amount,
      type: type,
      description: null,
      occurredAt: at ?? DateTime(2026, 11, 1),
      createdAt: at ?? DateTime(2026, 11, 1),
      counterparty: who,
      expectedReturnAt: due,
      returned: returned,
      returnedAt: null,
      categoryId: null,
      projectPaymentId: null,
      groupExpenseId: null,
    );

    final rows = [
      loan('l-undated', RecordType.loanGiven, who: 'Ali'),
      loan(
        'l-soon',
        RecordType.loanGiven,
        who: 'Sara',
        due: DateTime(2026, 12, 20),
      ),
      loan(
        'l-over',
        RecordType.loanGiven,
        who: ' ali  ',
        due: DateTime(2026, 12, 1),
      ),
      loan(
        'b-over',
        RecordType.loanTaken,
        who: 'Ali',
        due: DateTime(2026, 12, 9),
      ),
      loan('l-full', RecordType.loanGiven, who: 'Omar', amount: 500),
    ];
    final settled = [
      loan('l-done', RecordType.loanGiven, who: 'Ali', returned: true),
    ];
    final repaid = {'l-full': 500};

    LoansSplit split(LoansFilter f) => splitLoans(
      openRows: rows,
      settledRows: settled,
      repaid: repaid,
      filter: f,
      now: now,
    );
    List<String> ids(List<RecordRow> r) => [for (final x in r) x.id];

    test('default: due ordering within each direction, settled last', () {
      final s = split(LoansFilter.none);
      expect(ids(s.owed), ['l-over', 'l-soon', 'l-undated']);
      expect(ids(s.owe), ['b-over']);
      // A fully repaid loan with no settled mark reads as settled.
      expect(ids(s.settled), ['l-done', 'l-full']);
    });

    test(
      'status open hides settled, overdue keeps only overdue open loans',
      () {
        final open = split(const LoansFilter(status: LoanStatusFilter.open));
        expect(open.settled, isEmpty);
        expect(open.total, 4);
        final over = split(const LoansFilter(status: LoanStatusFilter.overdue));
        expect(ids(over.owed), ['l-over']);
        expect(ids(over.owe), ['b-over']);
        expect(over.settled, isEmpty);
      },
    );

    test('status settled shows only settled loans', () {
      final s = split(const LoansFilter(status: LoanStatusFilter.settled));
      expect(s.owed, isEmpty);
      expect(s.owe, isEmpty);
      expect(ids(s.settled), ['l-done', 'l-full']);
    });

    test('person matches by personKey: case and spacing do not matter', () {
      final s = split(const LoansFilter(person: 'ali'));
      expect(ids(s.owed), ['l-over', 'l-undated']);
      expect(ids(s.owe), ['b-over']);
      expect(ids(s.settled), ['l-done']);
    });

    test('summary equals what the lists hold', () {
      final s = split(LoansFilter.none);
      final sum = summarizeLoans(s, repaid, now);
      expect(sum.count, 6);
      expect(sum.owedOutstandingMinor, 3000);
      expect(sum.oweOutstandingMinor, 1000);
      expect(sum.overdueCount, 2);
      expect(sum.settledCount, 2);
    });
  });

  group('projects and groups filters', () {
    ProjectRow project(
      String id, {
      int total = 1000,
      DateTime? start,
      DateTime? end,
      DateTime? done,
      String? cat,
    }) => ProjectRow(
      id: id,
      name: id,
      description: null,
      categoryId: cat,
      totalAmountMinor: total,
      startDate: start ?? DateTime(2026, 6, 1),
      endDate: end,
      completedAt: done,
      createdAt: DateTime(2026, 1, 1),
    );

    final projects = [
      project('ongoing-unpaid', cat: 'web'),
      project('ongoing-paid', cat: 'web'),
      project('delivered-unpaid', done: DateTime(2026, 11, 1), cat: 'app'),
      project('old', start: DateTime(2024, 1, 1), cat: 'app'),
    ];
    final received = {'ongoing-paid': 1000, 'old': 200};
    List<String> ids(List<ProjectRow> p) => [for (final x in p) x.id];

    test('status, unpaid, category and date each narrow the list', () {
      List<ProjectRow> run(ProjectsFilter f) =>
          applyProjectsFilter(projects, received, f, now);
      expect(run(ProjectsFilter.none).length, 4);
      expect(ids(run(ProjectsFilter(status: ProjectStatusFilter.completed))), [
        'delivered-unpaid',
      ]);
      expect(
        run(ProjectsFilter(status: ProjectStatusFilter.ongoing)).length,
        3,
      );
      expect(ids(run(ProjectsFilter(unpaidOnly: true))), [
        'ongoing-unpaid',
        'delivered-unpaid',
        'old',
      ]);
      expect(ids(run(ProjectsFilter(categoryIds: {'app'}))), [
        'delivered-unpaid',
        'old',
      ]);
      expect(
        ids(run(ProjectsFilter(range: DateRangeFilter.calendarYear(2026)))),
        ['ongoing-unpaid', 'ongoing-paid', 'delivered-unpaid'],
      );
    });

    test('ongoing order: overdue, due within 14 days, later, undated', () {
      final list = [
        project('undated'),
        project('later', end: DateTime(2027, 3, 1)),
        project('soon', end: DateTime(2026, 12, 24)),
        project('overdue', end: DateTime(2026, 12, 9)),
        project('day15', end: DateTime(2026, 12, 25)),
      ];
      expect(ids(orderOngoingProjects(list, now)), [
        'overdue',
        'soon',
        'day15',
        'later',
        'undated',
      ]);
    });

    test('project summary', () {
      final s = summarizeProjects(projects, received);
      expect(s.count, 4);
      expect(s.billedMinor, 4000);
      expect(s.receivedMinor, 1200);
      expect(s.outstandingMinor, 4000 - 1000 - 200 - 0 - 0 + 0);
    });

    GroupRow group(String id, String name) => GroupRow(
      id: id,
      name: name,
      currency: 'PKR',
      simplifyDebts: true,
      updatedAt: DateTime(2026),
    );

    test('groups: search and status', () {
      final gs = [
        group('1', 'Flat 4B'),
        group('2', 'Trip'),
        group('3', 'Office'),
      ];
      final pos = {'1': 500, '2': -200};
      List<String> run(GroupsFilter f) => [
        for (final g in applyGroupsFilter(gs, pos, f)) g.id,
      ];
      expect(run(GroupsFilter.none), ['1', '2', '3']);
      expect(run(const GroupsFilter(status: GroupStatusFilter.owesMe)), ['1']);
      expect(run(const GroupsFilter(status: GroupStatusFilter.iOwe)), ['2']);
      expect(run(const GroupsFilter(status: GroupStatusFilter.settled)), ['3']);
      expect(run(const GroupsFilter(query: 'flat')), ['1']);
      expect(
        run(const GroupsFilter(query: 'o', status: GroupStatusFilter.settled)),
        ['3'],
      );
    });
  });
}
