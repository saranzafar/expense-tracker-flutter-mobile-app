import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/core/widgets/sliding_segment.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/features.dart';
import 'package:xpense_traker/data/people.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/up_next.dart';
import 'package:xpense_traker/features/account/data/account_providers.dart';
import 'package:xpense_traker/features/groups/data/group_providers.dart';
import 'package:xpense_traker/features/money/ui/money_page.dart';
import 'package:xpense_traker/features/settings/ui/features_section.dart';
import 'package:xpense_traker/features/shared/island/island.dart';
import 'package:xpense_traker/shell/home_shell.dart';

class _Fixed extends FeaturesNotifier {
  _Fixed(this.initial);
  final FeatureFlags initial;
  @override
  FeatureFlags build() => initial;
}

ProviderContainer _container(FeatureFlags f, {bool supabase = true}) {
  final c = ProviderContainer(overrides: [
    supabaseEnabledProvider.overrideWithValue(supabase),
    featuresProvider.overrideWith(() => _Fixed(f)),
  ]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('featureAvailabilityProvider over every combination', () {
    for (final supabase in [true, false]) {
      for (var bits = 0; bits < 32; bits++) {
        final flags = FeatureFlags(
          groups: bits & 1 != 0,
          split: bits & 2 != 0,
          loans: bits & 4 != 0,
          projects: bits & 8 != 0,
          insights: bits & 16 != 0,
        );
        test('supabase=$supabase bits=$bits', () {
          final a = _container(flags, supabase: supabase)
              .read(featureAvailabilityProvider);
          // Groups needs a build with accounts.
          expect(a.groups, flags.groups && supabase);
          // A dependent is never on without its parent.
          expect(a.split, flags.split && a.groups);
          if (!a.groups) {
            expect(a[AppFeature.split].blockedReason, kSplitNeedsGroups);
            expect(a.split, isFalse);
          } else {
            expect(a[AppFeature.split].blockedReason, isNull);
          }
          // Independent ones follow their own switch.
          expect(a.loans, flags.loans);
          expect(a.projects, flags.projects);
          expect(a.insights, flags.insights);
          expect(a.money, flags.loans || flags.projects);
        });
      }
    }
  });

  test('turning Groups off keeps the stored Split choice', () async {
    final c = ProviderContainer(overrides: [
      supabaseEnabledProvider.overrideWithValue(true),
    ]);
    addTearDown(c.dispose);
    expect(c.read(featureAvailabilityProvider).split, isTrue);
    await c.read(featuresProvider.notifier).set(AppFeature.groups, false);
    expect(c.read(featureAvailabilityProvider).split, isFalse);
    expect(c.read(featuresProvider).split, isTrue, reason: 'stored choice');
    await c.read(featuresProvider.notifier).set(AppFeature.groups, true);
    expect(c.read(featureAvailabilityProvider).split, isTrue);
  });

  test('flags persist, default on, and round-trip through backup JSON',
      () async {
    expect(await FeaturesRepo().read(), FeatureFlags.all);
    await FeaturesRepo().write(AppFeature.loans, false);
    await FeaturesRepo().write(AppFeature.insights, false);
    final read = await FeaturesRepo().read();
    expect(read.loans, isFalse);
    expect(read.insights, isFalse);
    expect(read.groups, isTrue);

    expect(FeatureFlags.fromJson(read.toJson()), read);
    // An older backup has no key (or junk): everything stays on.
    expect(FeatureFlags.fromJson(null), FeatureFlags.all);
    expect(FeatureFlags.fromJson({'loans': 'no'}), FeatureFlags.all);
    expect(FeatureFlags.fromJson({'loans': false}).loans, isFalse);
  });

  group('shell', () {
    test('hidden tabs are removed', () {
      final c = _container(const FeatureFlags(groups: false, loans: false));
      expect(c.read(shellTabsProvider),
          [ShellTab.home, ShellTab.records, ShellTab.money]);
      final d = _container(const FeatureFlags(loans: false, projects: false));
      expect(d.read(shellTabsProvider),
          [ShellTab.home, ShellTab.records, ShellTab.groups]);
    });

    test('the tab index follows its tab when the list shrinks', () {
      final c = ProviderContainer(overrides: [
        supabaseEnabledProvider.overrideWithValue(true),
      ]);
      addTearDown(c.dispose);
      c.listen(shellTabsProvider, (_, _) {});
      final nav = c.read(shellNavProvider.notifier);
      nav.goToTab(ShellTab.money);
      expect(c.read(shellNavProvider).current, 3);
      // Groups goes: Money slides from 3 to 2 and the user stays on it.
      c.read(featuresProvider.notifier).set(AppFeature.groups, false);
      expect(c.read(shellNavProvider).current, 2);
      expect(c.read(shellTabsProvider)[2], ShellTab.money);
    });

    test('hiding the tab you are on lands on Home with a valid index', () {
      final c = ProviderContainer(overrides: [
        supabaseEnabledProvider.overrideWithValue(true),
      ]);
      addTearDown(c.dispose);
      c.listen(shellTabsProvider, (_, _) {});
      final nav = c.read(shellNavProvider.notifier);
      nav.goToTab(ShellTab.money);
      c.read(featuresProvider.notifier).set(AppFeature.loans, false);
      expect(c.read(shellNavProvider).current, 3, reason: 'Projects keeps Money');
      c.read(featuresProvider.notifier).set(AppFeature.projects, false);
      final s = c.read(shellNavProvider);
      expect(s.current, 0);
      expect(s.history.every((i) => i < c.read(shellTabsProvider).length), isTrue);
      expect(s.history, isNot(contains(s.current)));
    });

    test('goToTab(loans) lands on the half that is left', () {
      final c = _container(const FeatureFlags(loans: false));
      c.read(shellNavProvider.notifier).goToTab(ShellTab.loans);
      expect(c.read(shellNavProvider).current, 3);
      final d = _container(const FeatureFlags(loans: false, projects: false));
      d.read(shellNavProvider.notifier).goToTab(ShellTab.loans);
      expect(d.read(shellNavProvider).current, 0);
    });

    test('tray: Split follows its toggle, Settle follows Groups', () {
      GroupRow g() => GroupRow(
            id: 'g1',
            name: 'g1',
            currency: 'PKR',
            joinCode: 'ABCDEFGHJ',
            simplifyDebts: false,
            createdBy: 'u1',
            updatedAt: DateTime(2026),
            deletedAt: null,
            myMemberId: 'm1',
          );
      ProviderContainer tray(FeatureFlags f) {
        final c = ProviderContainer(overrides: [
          supabaseEnabledProvider.overrideWithValue(true),
          isSignedInProvider.overrideWithValue(true),
          featuresProvider.overrideWith(() => _Fixed(f)),
          groupsProvider.overrideWith((ref) => Stream.value([g()])),
          writableGroupIdsProvider.overrideWith((ref) => Stream.value({'g1'})),
        ]);
        addTearDown(c.dispose);
        return c;
      }

      Future<({bool split, bool settle})> read(FeatureFlags f) async {
        final c = tray(f);
        c.listen(addTrayOptionsProvider, (_, _) {});
        await c.read(groupsProvider.future);
        await c.read(writableGroupIdsProvider.future);
        return c.read(addTrayOptionsProvider);
      }

      return Future(() async {
        expect(await read(FeatureFlags.all), (split: true, settle: true));
        expect(await read(const FeatureFlags(split: false)),
            (split: false, settle: true));
        expect(await read(const FeatureFlags(groups: false)),
            (split: false, settle: false));
      });
    });
  });

  test('Up next leaves out hidden features', () {
    final loan = RecordRow(
      id: 'l',
      amountMinor: 5000,
      type: RecordType.loanGiven,
      occurredAt: DateTime(2026, 10, 1),
      createdAt: DateTime(2026, 10, 1),
      counterparty: 'Ali',
      expectedReturnAt: DateTime(2026, 11, 1),
      returned: false,
    );
    final project = ProjectRow(
      id: 'p',
      name: 'Site',
      totalAmountMinor: 9000,
      startDate: DateTime(2026, 9, 1),
      createdAt: DateTime(2026, 9, 1),
    );
    List<UpNextKind> kinds({bool loans = true, bool projects = true}) => [
          for (final i in buildUpNext(
            ledger: PeopleLedger(
              loans: [LoanLedgerEntry(loan: loan, repaidMinor: 0)],
              groups: const [],
            ),
            projects: [project],
            receivedByProject: const {},
            appCurrencyCode: 'PKR',
            now: DateTime(2026, 12, 12),
            showLoans: loans,
            showProjects: projects,
          ))
            i.kind,
        ];
    expect(kinds(), [UpNextKind.overdueLoan, UpNextKind.projectMilestone]);
    expect(kinds(loans: false), [UpNextKind.projectMilestone]);
    expect(kinds(projects: false), [UpNextKind.overdueLoan]);
    expect(kinds(loans: false, projects: false), isEmpty);
  });

  test('hiding features never changes the balance', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.upsertRecord(RecordsCompanion.insert(
      amountMinor: 100000,
      type: RecordType.income,
      occurredAt: DateTime(2026, 12, 1),
    ));
    await db.upsertRecord(RecordsCompanion.insert(
      amountMinor: 30000,
      type: RecordType.loanGiven,
      occurredAt: DateTime(2026, 12, 2),
      counterparty: const Value('Ali'),
    ));
    final before = (await db.watchStats().first).availableBalance;
    final c = ProviderContainer(overrides: [
      supabaseEnabledProvider.overrideWithValue(true),
    ]);
    addTearDown(c.dispose);
    for (final f in AppFeature.values) {
      await c.read(featuresProvider.notifier).set(f, false);
    }
    expect((await db.watchStats().first).availableBalance, before);
    expect(before, 70000);
  });

  group('Money page', () {
    Future<void> pump(WidgetTester tester, FeatureFlags f) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          supabaseEnabledProvider.overrideWithValue(true),
          featuresProvider.overrideWith(() => _Fixed(f)),
        ],
        child: MaterialApp(theme: buildAppTheme(), home: const MoneyPage()),
      ));
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('both halves: segment shown', (tester) async {
      await pump(tester, FeatureFlags.all);
      expect(find.byType(SlidingSegment<MoneySegment>), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets('Loans hidden: Projects only, no segment', (tester) async {
      await pump(tester, const FeatureFlags(loans: false));
      expect(find.byType(SlidingSegment<MoneySegment>), findsNothing);
      expect(find.byTooltip('New project'), findsOneWidget);
      expect(find.byTooltip('Add loan'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets('Projects hidden: Loans only, no segment', (tester) async {
      await pump(tester, const FeatureFlags(projects: false));
      expect(find.byType(SlidingSegment<MoneySegment>), findsNothing);
      expect(find.byTooltip('Add loan'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });

  group('Settings → Features', () {
    Widget host(FeatureFlags f, ThemeMode mode, double scale) => ProviderScope(
          overrides: [
            supabaseEnabledProvider.overrideWithValue(true),
            isSignedInProvider.overrideWithValue(false),
            featuresProvider.overrideWith(() => _Fixed(f)),
          ],
          child: MaterialApp(
            theme: buildAppTheme(),
            darkTheme: buildDarkAppTheme(),
            themeMode: mode,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: IslandHost(child: child!),
            ),
            home: const Scaffold(body: SingleChildScrollView(child: FeaturesSection())),
          ),
        );

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('Split is disabled with its reason, $mode at 1.3x',
          (tester) async {
        final semantics = tester.ensureSemantics();
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(host(const FeatureFlags(groups: false), mode, 1.3));
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('Turn on Groups first'), findsOneWidget);
        final split = find.descendant(
            of: find.byKey(const ValueKey('feature-split')),
            matching: find.byType(Switch));
        expect(tester.widget<Switch>(split).onChanged, isNull);
        expect(tester.widget<Switch>(split).value, isFalse);
        expect(
          find.bySemanticsLabel(RegExp('Split, off. Turn on Groups first')),
          findsOneWidget,
        );
        // Loans is free to change.
        final loans = find.descendant(
            of: find.byKey(const ValueKey('feature-loans')),
            matching: find.byType(Switch));
        expect(tester.widget<Switch>(loans).onChanged, isNotNull);
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }

    testWidgets('toggling a switch updates the provider', (tester) async {
      await tester.pumpWidget(host(FeatureFlags.all, ThemeMode.light, 1));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.descendant(
          of: find.byKey(const ValueKey('feature-insights')),
          matching: find.byType(Switch)));
      await tester.pump(const Duration(milliseconds: 100));
      final c = ProviderScope.containerOf(tester.element(find.byType(FeaturesSection)));
      expect(c.read(featuresProvider).insights, isFalse);
      expect(c.read(featuresProvider).loans, isTrue);
      await tester.pump(const Duration(seconds: 6));
    });
  });
}
