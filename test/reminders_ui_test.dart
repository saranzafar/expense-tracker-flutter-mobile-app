import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/data/features.dart';
import 'package:xpense_traker/features/notifications/data/notification_providers.dart';
import 'package:xpense_traker/features/notifications/data/reminder_prefs.dart';
import 'package:xpense_traker/features/notifications/ui/reminder_prompt_card.dart';
import 'package:xpense_traker/features/notifications/ui/reminders_section.dart';

import 'reminders_test.dart' show FakeScheduler;

void main() {
  late FakeScheduler sched;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    sched = FakeScheduler();
  });

  Widget host(
    Widget child, {
    ThemeMode mode = ThemeMode.light,
    double scale = 1,
  }) => ProviderScope(
    overrides: [reminderSchedulerProvider.overrideWithValue(sched)],
    child: MaterialApp(
      theme: buildAppTheme(),
      darkTheme: buildDarkAppTheme(),
      themeMode: mode,
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: c!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );

  ProviderContainer containerOf(WidgetTester t, Type type) =>
      ProviderScope.containerOf(t.element(find.byType(type)));

  group('Home prompt card', () {
    testWidgets('Turn on asks permission once, enables 20:00 and retires', (
      t,
    ) async {
      await t.pumpWidget(host(const ReminderPromptCard()));
      expect(find.text('A gentle daily reminder?'), findsOneWidget);
      await t.tap(find.text('Turn on'));
      await t.pumpAndSettle();
      final p = containerOf(t, ReminderPromptCard).read(reminderPrefsProvider);
      expect(p.dailyEnabled, isTrue);
      expect(p.minutesOfDay, kDefaultReminderMinutes);
      expect(p.promptDismissed, isTrue);
      expect(find.text('A gentle daily reminder?'), findsNothing);
    });

    testWidgets(
      'a denied permission leaves reminders off and retires the card',
      (t) async {
        sched.grant = false;
        await t.pumpWidget(host(const ReminderPromptCard()));
        await t.tap(find.text('Turn on'));
        await t.pumpAndSettle();
        final p = containerOf(
          t,
          ReminderPromptCard,
        ).read(reminderPrefsProvider);
        expect(p.dailyEnabled, isFalse);
        expect(p.promptDismissed, isTrue);
        expect(find.text('A gentle daily reminder?'), findsNothing);
      },
    );

    testWidgets('Not now never prompts the OS', (t) async {
      sched.grant = false;
      await t.pumpWidget(host(const ReminderPromptCard()));
      await t.tap(find.text('Not now'));
      await t.pumpAndSettle();
      expect(sched.allowed, isTrue); // untouched: no permission request made
      final p = containerOf(t, ReminderPromptCard).read(reminderPrefsProvider);
      expect(p.dailyEnabled, isFalse);
      expect(p.promptDismissed, isTrue);
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('renders at 1.3x text in $mode without overflow', (t) async {
        t.view.physicalSize = const Size(1080, 2340);
        t.view.devicePixelRatio = 3;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          host(const ReminderPromptCard(), mode: mode, scale: 1.3),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        final buttons = t.getSize(find.widgetWithText(FilledButton, 'Turn on'));
        expect(buttons.height, greaterThanOrEqualTo(48));
      });
    }
  });

  group('Loans off', () {
    testWidgets('the Loan alerts row is hidden', (t) async {
      await t.pumpWidget(host(const RemindersSection()));
      expect(find.text('Loan alerts'), findsOneWidget);
      await containerOf(
        t,
        RemindersSection,
      ).read(featuresProvider.notifier).set(AppFeature.loans, false);
      await t.pumpAndSettle();
      expect(find.text('Loan alerts'), findsNothing);
      expect(find.text('Daily reminder'), findsOneWidget);
    });
  });

  group('Settings section', () {
    testWidgets(
      'daily toggle: denied stays off, granted turns on and shows time',
      (t) async {
        sched
          ..grant = false
          ..allowed = false;
        await t.pumpWidget(host(const RemindersSection()));
        await t.pumpAndSettle();
        expect(find.text('Reminder time'), findsNothing);

        await t.tap(find.text('Daily reminder'));
        await t.pumpAndSettle();
        final c = containerOf(t, RemindersSection);
        expect(c.read(reminderPrefsProvider).dailyEnabled, isFalse);

        sched.grant = true;
        await t.tap(find.text('Daily reminder'));
        await t.pumpAndSettle();
        expect(c.read(reminderPrefsProvider).dailyEnabled, isTrue);
        expect(find.text('Reminder time'), findsOneWidget);
        expect(find.textContaining('Every day at'), findsOneWidget);
      },
    );

    testWidgets('turning off never asks permission', (t) async {
      await t.pumpWidget(host(const RemindersSection()));
      final c = containerOf(t, RemindersSection);
      await c.read(reminderPrefsProvider.notifier).setDaily(true);
      await t.pumpAndSettle();
      sched.grant = false;
      await t.tap(find.text('Daily reminder'));
      await t.pumpAndSettle();
      expect(c.read(reminderPrefsProvider).dailyEnabled, isFalse);
    });

    testWidgets('balance widget toggle is off by default and persists', (
      t,
    ) async {
      await t.pumpWidget(host(const RemindersSection()));
      final c = containerOf(t, RemindersSection);
      expect(c.read(reminderPrefsProvider).widgetBalance, isFalse);
      await t.tap(find.text('Balance on widget'));
      await t.pumpAndSettle();
      expect(c.read(reminderPrefsProvider).widgetBalance, isTrue);
      expect((await ReminderPrefsRepo().read()).widgetBalance, isTrue);
    });

    testWidgets('blocked notifications explain themselves', (t) async {
      sched.allowed = false;
      await t.pumpWidget(host(const RemindersSection()));
      final c = containerOf(t, RemindersSection);
      await c.read(reminderPrefsProvider.notifier).setLoanAlerts(true);
      await t.pumpAndSettle();
      expect(
        find.textContaining('Allow them in system settings'),
        findsOneWidget,
      );
    });

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('lays out in $mode at 1.3x text', (t) async {
        t.view.physicalSize = const Size(1080, 2340);
        t.view.devicePixelRatio = 3;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          host(const RemindersSection(), mode: mode, scale: 1.3),
        );
        final c = containerOf(t, RemindersSection);
        await c.read(reminderPrefsProvider.notifier).setDaily(true);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });
    }
  });
}
