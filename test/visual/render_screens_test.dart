// Renders every r4 screen (graphite + mint, category hues, tinted hero, island
// tones) to PNG for design QA.
//
// Not part of the normal suite: the "golden" tag is skipped by default in
// dart_test.yaml. Run it with
//
//   flutter test --run-skipped -t golden test/visual/render_screens_test.dart
//
// PNGs go to docs/superpowers/specs/2.1-notes/screens-palette. Override the
// directory with --dart-define=GOLDENS_DIR=/abs/path.
@Tags(['golden'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Session, User;
import 'package:xpense_traker/app.dart';
import 'package:xpense_traker/core/haptics.dart';
import 'package:xpense_traker/core/icons.dart';
import 'package:xpense_traker/core/routes.dart';
import 'package:xpense_traker/data/database.dart';
import 'package:xpense_traker/data/dev_seed.dart';
import 'package:xpense_traker/data/onboarding_repo.dart';
import 'package:xpense_traker/data/providers.dart';
import 'package:xpense_traker/data/settings_repo.dart';
import 'package:xpense_traker/features/account/data/account_providers.dart';
import 'package:xpense_traker/features/account/data/account_repo.dart';
import 'package:xpense_traker/features/account/ui/sign_in_sheet.dart';
import 'package:xpense_traker/features/backup/ui/backup_page.dart';
import 'package:xpense_traker/features/groups/data/group_providers.dart';
import 'package:xpense_traker/features/groups/ui/group_detail_page.dart';
import 'package:xpense_traker/features/insights/ui/insights_page.dart';
import 'package:xpense_traker/features/loans/ui/loan_detail_page.dart';
import 'package:xpense_traker/features/people/ui/person_page.dart';
import 'package:xpense_traker/features/projects/ui/project_detail_page.dart';
import 'package:xpense_traker/features/search/ui/global_search_page.dart';
import 'package:xpense_traker/features/shared/island/island.dart';
import 'package:xpense_traker/features/settings/ui/settings_page.dart';
import 'package:xpense_traker/shell/home_shell.dart';

const _outDir = String.fromEnvironment(
  'GOLDENS_DIR',
  // Relative to the project root, where `flutter test` runs.
  defaultValue: 'docs/superpowers/specs/2.1-notes/screens-palette',
);

const _logical = Size(390, 844);
const _dpr = 2.0;

final _shotKey = GlobalKey();

// ── Fonts ────────────────────────────────────────────────────────────────────

/// flutter_test renders every glyph as an Ahem box. Load the bundled fonts
/// (Inter, MaterialIcons, CupertinoIcons) from the test asset bundle, plus
/// Roboto from the SDK for any text that falls back to the platform default.
Future<void> _loadFonts() async {
  final manifest =
      json.decode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(entry['family'] as String);
    for (final f in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(f['asset'] as String));
    }
    await loader.load();
  }
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null) {
    final dir = Directory('$root/bin/cache/artifacts/material_fonts');
    if (dir.existsSync()) {
      final loader = FontLoader('Roboto');
      for (final f in dir.listSync().whereType<File>()) {
        final n = f.uri.pathSegments.last;
        if (n.startsWith('Roboto-') && n.endsWith('.ttf')) {
          loader.addFont(
            f.readAsBytes().then((b) => ByteData.sublistView(b)),
          );
        }
      }
      await loader.load();
    }
  }
}

// ── Data ─────────────────────────────────────────────────────────────────────

/// The demo set (6 months of records, loans both ways, 3 projects) plus a
/// loan to Ali with an instalment, a part-repaid loan to Zara, and two groups
/// seeded as if pulled from the server (no queued ops, so nothing reads as
/// "syncing").
Future<void> _seed(AppDatabase db) async {
  await DevSeed.load(db);
  final now = DateTime.now();
  DateTime ago(int days, [int hour = 13]) =>
      DateTime(now.year, now.month, now.day, hour)
          .subtract(Duration(days: days));

  final zara = await (db.select(db.records)
        ..where((r) => r.counterparty.equals('Zara Khan')))
      .getSingle();
  await db.addLoanPayment(
    loanId: zara.id,
    amountMinor: 1200000,
    note: 'First instalment',
    paidAt: ago(9),
  );
  final ali = await db.into(db.records).insertReturning(
        RecordsCompanion.insert(
          amountMinor: 1500000,
          type: RecordType.loanGiven,
          occurredAt: ago(40),
          description: const Value('Car service advance'),
          counterparty: const Value('Ali'),
          expectedReturnAt: Value(ago(-3)),
        ),
      );
  await db.addLoanPayment(
    loanId: ali.id,
    amountMinor: 500000,
    paidAt: ago(12),
  );

  Future<void> group(
    String id,
    String name,
    List<(String id, String name, String? userId, String role)> members,
  ) async {
    await db.upsertGroupFromServer(
      GroupsCompanion(
        id: Value(id),
        name: Value(name),
        currency: const Value('PKR'),
        joinCode: const Value('FLT4B7KQ2'),
        createdBy: const Value('u-me'),
        updatedAt: Value(now),
      ),
    );
    for (final (mid, mname, uid, role) in members) {
      await db.upsertMemberFromServer(
        GroupMembersCompanion(
          id: Value(mid),
          groupId: Value(id),
          userId: Value(uid),
          displayName: Value(mname),
          role: Value(role),
          updatedAt: Value(now),
        ),
      );
    }
    await db.setMyMemberId(id, members.first.$1);
  }

  await group('g1', 'Flat 4B', [
    ('m1', 'Saran', 'u-me', 'owner'),
    ('m2', 'Ali', 'u-ali', 'member'),
    ('m3', 'Sara', 'u-sara', 'member'),
    ('m4', 'Hamza', null, 'member'),
  ]);
  await group('g2', 'Hunza trip', [
    ('t1', 'Saran', 'u-me', 'member'),
    ('t2', 'Bilal', 'u-bilal', 'owner'),
    ('t3', 'Zara', 'u-zara', 'member'),
  ]);

  Future<void> expense(
    String id,
    String groupId,
    String me,
    String paidBy,
    int total,
    String what,
    String category,
    DateTime at,
    List<String> among,
  ) {
    final each = total ~/ among.length;
    final shares = {for (final m in among) m: each};
    shares[among.first] = total - each * (among.length - 1);
    return db.applyGroupExpense(
      GroupExpensesCompanion.insert(
        id: id,
        groupId: groupId,
        paidByMemberId: paidBy,
        amountMinor: total,
        description: Value(what),
        categoryName: Value(category),
        occurredAt: at,
        splitMode: 'equal',
        createdByMemberId: paidBy,
        updatedByMemberId: paidBy,
        updatedAt: Value(at),
      ),
      shares,
      myMemberId: me,
      appCurrencyCode: 'PKR',
    );
  }

  const flat = ['m1', 'm2', 'm3', 'm4'];
  await expense('e1', 'g1', 'm1', 'm1', 480000, 'Dinner at Monal', 'Dining',
      ago(1, 21), flat);
  await expense('e2', 'g1', 'm1', 'm2', 360000, 'Weekly groceries',
      'Groceries', ago(3, 18), flat);
  await expense('e3', 'g1', 'm1', 'm1', 400000, 'Internet bill', 'Utilities',
      ago(6, 10), flat);
  await expense('e4', 'g1', 'm1', 'm3', 640000, 'Electricity', 'Utilities',
      ago(11, 9), flat);
  await db.upsertSettlementFromServer(
    SettlementsCompanion.insert(
      id: 's1',
      groupId: 'g1',
      fromMemberId: 'm4',
      toMemberId: 'm1',
      amountMinor: 50000,
      occurredAt: ago(2, 20),
    ),
  );
  await expense('e5', 'g2', 't1', 't2', 900000, 'Guest house', 'Travel',
      ago(8, 12), ['t1', 't2', 't3']);
  await expense('e6', 'g2', 't1', 't1', 240000, 'Fuel', 'Transport',
      ago(7, 15), ['t1', 't2', 't3']);
}

// ── Fakes and host ───────────────────────────────────────────────────────────

/// Only the calls the sign-in drawer makes before the code step.
class _FakeAccountRepo implements AccountRepo {
  @override
  Future<bool> signInWithGoogle({
    bool alsoDrive = false,
    void Function(String email, String? displayName)? onDriveConnected,
  }) async =>
      false;

  @override
  Future<void> sendEmailCode(String email) async {}

  @override
  Future<void> verifyEmailCode(String email, String code) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Mode extends ThemeModeNotifier {
  _Mode(this.mode);
  final ThemeMode mode;
  @override
  ThemeMode build() => mode;
}

class _Name extends DisplayNameNotifier {
  @override
  String build() => 'Saran';
}

enum _Variant {
  light('light', ThemeMode.light, 1),
  dark('dark', ThemeMode.dark, 1),
  lightLarge('light-1.3x', ThemeMode.light, 1.3);

  const _Variant(this.suffix, this.mode, this.textScale);
  final String suffix;
  final ThemeMode mode;
  final double textScale;
}

/// A signed-in session for the account rows. Never sent anywhere: there is
/// no Supabase client.
final _session = Session(
  accessToken: 'test',
  tokenType: 'bearer',
  user: const User(
    id: 'u-me',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    email: 'saran@example.com',
    createdAt: '2026-01-01T00:00:00Z',
  ),
);

/// The real app ([XpenseApp], island and all), signed in, with Supabase
/// "enabled" but no client: every sync path is a no-op.
Widget _app(AppDatabase db, _Variant v, {required bool onboarded}) =>
    RepaintBoundary(
      key: _shotKey,
      child: ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          connectivityProvider.overrideWith((ref) => const Stream.empty()),
          appVersionProvider.overrideWith((_) async => '1.1.0'),
          themeModeProvider.overrideWith(() => _Mode(v.mode)),
          displayNameProvider.overrideWith(_Name.new),
          onboardingSeenProvider.overrideWith((_) async => onboarded),
          supabaseEnabledProvider.overrideWithValue(true),
          supabaseClientProvider.overrideWithValue(null),
          authSessionProvider.overrideWith((ref) => Stream.value(_session)),
          isSignedInProvider.overrideWithValue(true),
          currentUserIdProvider.overrideWithValue('u-me'),
          accountRepoProvider.overrideWithValue(_FakeAccountRepo()),
          groupRealtimeProvider.overrideWith((ref, id) {}),
        ],
        child: const XpenseApp(),
      ),
    );

// ── Driving ──────────────────────────────────────────────────────────────────

/// pumpAndSettle never returns while a skeleton pulses; step the clock
/// instead so streams emit and entrance animations finish.
Future<void> _settle(WidgetTester t, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

NavigatorState get _nav => rootNavigatorKey.currentState!;

ProviderContainer _container(WidgetTester t) =>
    ProviderScope.containerOf(t.element(find.byType(XpenseApp)));

Future<void> _push(WidgetTester t, Widget page) async {
  // ignore: discarded_futures
  _nav.push(AppRoute.page<void>(page));
  await _settle(t);
}

Future<void> _tab(WidgetTester t, ShellTab tab) async {
  _container(t).read(shellNavProvider.notifier).goToTab(tab);
  await _settle(t);
}

Future<void> _tapText(WidgetTester t, String text) async {
  final f = find.text(text);
  expect(f, findsWidgets, reason: 'no "$text" on screen');
  await t.tap(f.last, warnIfMissed: false);
  await _settle(t);
}

Future<void> _tapLabel(WidgetTester t, String label) async {
  await t.tap(find.bySemanticsLabel(label).last, warnIfMissed: false);
  await _settle(t);
}

Future<RecordRow> _loanOf(WidgetTester t, String who) async {
  final db = _container(t).read(databaseProvider);
  return (db.select(db.records)..where((r) => r.counterparty.equals(who)))
      .getSingle();
}

Future<ProjectRow> _project(WidgetTester t, String name) async {
  final db = _container(t).read(databaseProvider);
  return (db.select(db.projects)..where((p) => p.name.equals(name)))
      .getSingle();
}

/// Step 1 of the add drawer, filled in: Rs 4,800 on Dining.
Future<void> _addDinner(WidgetTester t) async {
  await _tapLabel(t, 'Add');
  await _tapText(t, 'Expense');
  for (final key in ['4', '8', '0', '0']) {
    await t.tap(find.text(key).last, warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 60));
  }
  await _tapText(t, 'Dining');
}

Future<void> _openGroup(WidgetTester t) =>
    _push(t, const GroupDetailPage(groupId: 'g1'));

class _Screen {
  const _Screen(this.id, this.drive, {this.onboarded = true});
  final String id;
  final Future<void> Function(WidgetTester t) drive;
  final bool onboarded;
}

final _screens = <_Screen>[
  _Screen('home', (t) async {}),
  _Screen('insights', (t) => _push(t, const InsightsPage())),
  _Screen('activity', (t) => _tab(t, ShellTab.records)),
  _Screen('activity-filter', (t) async {
    await _tab(t, ShellTab.records);
    await t.tap(find.bySemanticsLabel(RegExp('^Date range:')).first);
    await _settle(t);
  }),
  _Screen('add', _addDinner),
  _Screen('add-split', (t) async {
    await _addDinner(t);
    await _tapText(t, 'Split…');
  }),
  _Screen('groups', (t) => _tab(t, ShellTab.groups)),
  _Screen('group-activity', _openGroup),
  _Screen('group-balances', (t) async {
    await _openGroup(t);
    await _tapText(t, 'Balances');
  }),
  _Screen('group-members', (t) async {
    await _openGroup(t);
    await _tapText(t, 'Members');
  }),
  _Screen('expense-drawer', (t) async {
    await _openGroup(t);
    await _tapText(t, 'Dinner at Monal');
  }),
  _Screen('settle-amount', (t) async {
    await _openGroup(t);
    await _tapText(t, 'Settle up');
    final pays = find.textContaining(' pays ');
    expect(pays, findsWidgets);
    await t.tap(pays.first, warnIfMissed: false);
    await _settle(t);
  }),
  _Screen('person', (t) => _push(t, const PersonPage(name: 'Ali'))),
  _Screen('money-loans', (t) => _tab(t, ShellTab.loans)),
  _Screen('money-projects', (t) => _tab(t, ShellTab.projects)),
  _Screen('loan-detail', (t) async {
    final loan = await _loanOf(t, 'Zara Khan');
    await _push(t, LoanDetailPage(initialLoan: loan));
  }),
  _Screen('project-detail', (t) async {
    final p = await _project(t, 'Clinic Booking Portal');
    await _push(t, ProjectDetailPage(initialProject: p));
  }),
  _Screen('search', (t) async {
    await _push(t, const GlobalSearchPage());
    await t.enterText(find.byType(TextField).first, 'grocery');
    await _settle(t);
  }),
  _Screen('settings', (t) => _push(t, const SettingsPage())),
  _Screen('signin-code', (t) async {
    await _push(t, const SettingsPage());
    // ignore: discarded_futures
    showSignInSheet(t.element(find.byType(SettingsPage)));
    await _settle(t);
    await _tapText(t, 'Use email');
    await t.enterText(find.byType(TextField).last, 'saran@example.com');
    await _settle(t, 2);
    await _tapText(t, 'Send code');
  }),
  _Screen('onboarding-1', (t) async {}, onboarded: false),
  _Screen('onboarding-2', (t) async {
    await _tapText(t, 'Continue');
  }, onboarded: false),
  _Screen('onboarding-3', (t) async {
    await _tapText(t, 'Continue');
    await _tapText(t, 'Continue');
  }, onboarded: false),
  _Screen('backup', (t) => _push(t, const BackupPage())),
  // r4: the island in each tone, over Home. Each message outlives the 1.2s
  // settle that follows (saved holds at least 2.4s; offline is ambient).
  _Screen('island-saved', (t) async {
    _container(t).read(islandProvider.notifier).showSaved('Saved',
        subtitle: 'Rs 1,200 Food');
  }),
  _Screen('island-income', (t) async {
    _container(t).read(islandProvider.notifier).showSaved('Saved',
        subtitle: 'Rs 85,000 Salary',
        tone: IslandTone.income,
        icon: AppIcons.income);
  }),
  _Screen('island-info', (t) async {
    _container(t)
        .read(islandProvider.notifier)
        .showInfo(AppIcons.copy, 'Code copied');
  }),
  _Screen('island-offline', (t) async {
    _container(t).read(islandProvider.notifier).setOffline(3);
  }),
  _Screen('island-error', (t) async {
    _container(t).read(islandProvider.notifier).setProblem(2);
  }),
  _Screen('island-undo', (t) async {
    _container(t)
        .read(islandProvider.notifier)
        .showUndo('Record deleted', () {});
  }),
];

Future<String> _capture(WidgetTester t, String name) async {
  final boundary =
      t.renderObject<RenderRepaintBoundary>(find.byKey(_shotKey));
  final path = '$_outDir/$name.png';
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _dpr);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File(path).writeAsBytes(bytes!.buffer.asUint8List());
  });
  return path;
}

void main() {
  setUpAll(() async {
    // One in-memory database per test, never two at once.
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await _loadFonts();
    Directory(_outDir).createSync(recursive: true);
  });

  setUp(() {
    AppHaptics.enabled = false;
  });
  tearDown(() => AppHaptics.enabled = true);

  for (final screen in _screens) {
    for (final v in _Variant.values) {
      testWidgets('${screen.id} · ${v.suffix}', (t) async {
        SharedPreferences.setMockInitialValues({
          if (screen.onboarded) 'onboarding_seen_v1': true,
          if (screen.onboarded) 'settings_moved_coach_seen_v1': true,
        });
        t.view.physicalSize = _logical * _dpr;
        t.view.devicePixelRatio = _dpr;
        t.platformDispatcher.textScaleFactorTestValue = v.textScale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        // HomeShell asks for connectivity directly on mount.
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/connectivity'),
          (call) async => ['wifi'],
        );

        final db = AppDatabase.forTesting(NativeDatabase.memory());
        await _seed(db);

        await t.pumpWidget(_app(db, v, onboarded: screen.onboarded));
        await _settle(t);
        await screen.drive(t);
        await _settle(t);
        expect(t.takeException(), isNull);
        // Real elevation shadows for the capture, not the test binding's
        // hairline stand-ins. Restored before the binding's invariant check.
        debugDisableShadows = false;
        try {
          await t.pump();
          await _capture(t, '${screen.id}-${v.suffix}');
        } finally {
          debugDisableShadows = true;
        }

        // Unmount and run out the island, debounce and countdown timers.
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(minutes: 3));
      });
    }
  }
}
