import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/onboarding_repo.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/settings_repo.dart';
import 'package:xpense_traker/features/onboarding/ui/onboarding_page.dart';
import 'package:xpense_traker/features/search/data/search_providers.dart';
import 'package:xpense_traker/features/search/ui/global_search_page.dart';
import 'package:xpense_traker/features/settings/ui/settings_page.dart';

/// Settings, Onboarding and Search after the r3 rebuild (brief §6, §7 #14,
/// #19). Supabase is off in every test here, as in a build without the
/// dart-defines.
void main() {
  late AppDatabase db;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  // Not closed: close() awaits work queued inside the widget test's fake-async
  // zone and never returns once the test body has ended. An in-memory database
  // goes away with the test isolate.

  Widget host(
    Widget child, {
    ThemeMode mode = ThemeMode.light,
    double textScale = 1,
  }) => ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      appVersionProvider.overrideWith((_) async => '1.1.0'),
    ],
    child: MaterialApp(
      theme: buildAppTheme(),
      darkTheme: buildDarkAppTheme(),
      themeMode: mode,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: child,
    ),
  );

  /// A 360dp-wide phone, the narrowest the app is checked against.
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  /// Unmounts the tree and lets drift's stream-close timers fire, or the
  /// binding reports a pending timer after the test.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 10));
  }

  ProviderContainer containerOf(WidgetTester tester, Type type) =>
      ProviderScope.containerOf(tester.element(find.byType(type)));

  group('Settings', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('renders grouped sections in $mode at 1.3x text', (
        tester,
      ) async {
        phone(tester);
        await tester.pumpWidget(
          host(const SettingsPage(), mode: mode, textScale: 1.3),
        );
        await tester.pumpAndSettle();
        expect(find.text('Settings'), findsWidgets);
        expect(find.text('Appearance'), findsOneWidget);
        expect(find.text('Theme'), findsOneWidget);
        expect(find.text('Hide amounts'), findsOneWidget);
        // Accounts and Sign out need Groups configured.
        expect(find.text('Accounts'), findsNothing);
        expect(find.text('Sign out'), findsNothing);
        await tester.scrollUntilVisible(find.text('Developer'), 200);
        // Tests run in debug, so developer tools show; release strips them.
        expect(find.text('Developer'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await unmount(tester);
      });
    }

    testWidgets('theme is picked inline and hide amounts toggles', (
      tester,
    ) async {
      await tester.pumpWidget(host(const SettingsPage()));
      await tester.pumpAndSettle();
      final c = containerOf(tester, SettingsPage);

      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();
      expect(c.read(themeModeProvider), ThemeMode.dark);

      expect(c.read(balanceHiddenProvider), isFalse);
      await tester.tap(find.text('Hide amounts'));
      await tester.pumpAndSettle();
      expect(c.read(balanceHiddenProvider), isTrue);
      await unmount(tester);
    });

    testWidgets('currency opens in the inset drawer and closes on pick', (
      tester,
    ) async {
      phone(tester);
      await tester.pumpWidget(host(const SettingsPage(), textScale: 1.3));
      await tester.pumpAndSettle();
      final c = containerOf(tester, SettingsPage);

      await tester.tap(find.text('Currency'));
      await tester.pumpAndSettle();
      // The FamilyDrawer header: title plus the Close disc, no drag handle.
      expect(find.byTooltip('Close'), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(
        find.text('Display only. Your records stay the same.'),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('US Dollar'),
        100,
        scrollable: find
            .descendant(
              of: find.ancestor(
                of: find.text('Display only. Your records stay the same.'),
                matching: find.byType(SingleChildScrollView),
              ),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text('US Dollar'));
      await tester.pumpAndSettle();
      expect(c.read(currencyProvider).code, 'USD');
      expect(find.byTooltip('Close'), findsNothing);
      expect(tester.takeException(), isNull);
      await unmount(tester);
    });
  });

  group('Onboarding', () {
    testWidgets('two steps without Groups; name is saved; finishing marks '
        'seen without pushing a shell', (tester) async {
      phone(tester);
      await tester.pumpWidget(host(const OnboardingPage(), textScale: 1.3));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Xpense Tracker'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Saran');
      await tester.tap(find.text('USD · \$'));
      await tester.pumpAndSettle();
      // Last step without Groups: no sign-in pitch.
      expect(find.text('Get started'), findsOneWidget);
      expect(find.text('Skip'), findsNothing);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();

      final c = containerOf(tester, OnboardingPage);
      expect(c.read(displayNameProvider), 'Saran');
      expect(c.read(currencyProvider).code, 'USD');
      expect(await c.read(onboardingRepoProvider).isSeen(), isTrue);
      // The root gate swaps pages; onboarding itself never pushes (#19).
      expect(navigator.canPop(), isFalse);
      await unmount(tester);
    });

    testWidgets('Skip finishes from the first step', (tester) async {
      await tester.pumpWidget(host(const OnboardingPage()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      final c = containerOf(tester, OnboardingPage);
      expect(await c.read(onboardingRepoProvider).isSeen(), isTrue);
      await unmount(tester);
    });
  });

  group('Search', () {
    test('recent searches: newest first, deduped, capped', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(recentSearchesProvider.notifier);
      await n.add('rent');
      await n.add('zara');
      await n.add('rent');
      expect(c.read(recentSearchesProvider), ['rent', 'zara']);
      for (var i = 0; i < 10; i++) {
        await n.add('q$i');
      }
      expect(c.read(recentSearchesProvider), hasLength(kRecentSearchLimit));
      expect(c.read(recentSearchesProvider).first, 'q9');
      await n.clear();
      expect(c.read(recentSearchesProvider), isEmpty);
    });

    testWidgets('a quick filter alone searches, with count in the header', (
      tester,
    ) async {
      final now = DateTime.now();
      Future<void> add(int minor, DateTime at, String desc) => db
          .into(db.records)
          .insert(
            RecordsCompanion.insert(
              amountMinor: minor,
              type: RecordType.expense,
              occurredAt: at,
              description: Value(desc),
            ),
          );
      await add(120000, now, 'Dinner at Monal');
      await add(340000, now.subtract(const Duration(days: 2)), 'Team dinner');
      await add(50000, now.subtract(const Duration(days: 40)), 'Old lunch');

      await tester.pumpWidget(host(const GlobalSearchPage()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Last week'));
      await tester.pumpAndSettle();
      expect(find.text('Expenses · 2'), findsOneWidget);
      expect(find.textContaining('Old lunch'), findsNothing);
      await unmount(tester);
    });
  });
}
