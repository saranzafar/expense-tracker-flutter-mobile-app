import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xpense_traker/core/icons.dart';
import 'package:xpense_traker/core/theme.dart';
import 'package:xpense_traker/core/widgets/icon_badge.dart';
import 'package:xpense_traker/features/shared/app_list_row.dart';
import 'package:xpense_traker/features/shared/category_glyph.dart';
import 'package:xpense_traker/features/shared/empty_state.dart';
import 'package:xpense_traker/features/shared/grouped_section.dart';
import 'package:xpense_traker/features/shared/large_title_scaffold.dart';
import 'package:xpense_traker/features/shared/loading.dart';
import 'package:xpense_traker/features/shared/monogram_avatar.dart';
import 'package:xpense_traker/features/shared/pill_chip.dart';
import 'package:xpense_traker/features/shared/section_header.dart';
import 'package:xpense_traker/features/shared/stat_tile.dart';
import 'package:xpense_traker/features/shared/timeline_step.dart';
import 'package:xpense_traker/features/shared/totals_strip.dart';

/// Locks the r3 layout kit (build brief §4): the large-title collapse, both
/// themes, 1.3x text scale and 48dp targets.

Widget _app(Widget home, {bool dark = false, double textScale = 1}) =>
    MaterialApp(
      theme: buildAppTheme(),
      darkTheme: buildDarkAppTheme(),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: home,
    );

/// A page exercising every component in the kit.
Widget _showcase({int extraRows = 20}) => LargeTitleScaffold(
      title: 'Activity',
      compactTitle: 'Compact',
      subtitle: const Text('Fri 5 Dec · All synced'),
      showBack: true,
      backLabel: 'Home',
      onBack: () {},
      onRefresh: () async {},
      actions: [
        CircleIconButton(
            icon: AppIcons.search, tooltip: 'Search', onPressed: () {}),
        CircleIconButton(
          tooltip: 'Settings',
          onPressed: () {},
          child: const MonogramAvatar(
              name: 'Saran Zafar', size: 36, semanticLabel: ''),
        ),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: GroupedSection(
            header: 'Today',
            headerTrailing: TextButton(
                onPressed: () {}, child: const Text('See all')),
            footer: 'Cash after loans and groups',
            children: [
              AppListRow(
                leading: const CategoryGlyph(name: 'Dining'),
                title: 'Dinner at a restaurant with a very long name indeed',
                detail: 'Dining · 8:40 pm · split with Flat 4B and others',
                amount: '−Rs 4,800',
                amountDetail: 'your share',
                showChevron: true,
                onTap: () {},
              ),
              AppListRow(
                leading: const MonogramAvatar(name: 'Zara Khan', selected: true),
                title: 'Zara Khan',
                detail: 'overdue 10 days',
                amount: 'Rs 18,000',
                amountDetail: 'of 30,000',
                onTap: () {},
              ),
              const AppListRow(
                leading: IconBadge(AppIcons.wallet, size: 32, tinted: true),
                title: 'Not tappable',
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: StatTile(
                    label: 'Owed to you',
                    value: 'Rs 93,000',
                    note: '2 people',
                    onTap: () {},
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                const Expanded(
                  child: StatTile(
                    label: 'You owe',
                    value: 'Rs 117,000',
                    note: '3 overdue',
                  ),
                ),
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(
          child: SummaryBoard(
            left: BoardStat(
                icon: AppIcons.income,
                color: Colors.green,
                label: 'In',
                value: 'Rs 120,000'),
            middle: BoardStat(
                icon: AppIcons.expense,
                color: Colors.black,
                label: 'Out',
                value: 'Rs 80,000'),
            rightLabel: 'Net',
            rightValue: 'Rs 40,000',
            rightColor: Colors.black,
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Wrap(
              spacing: AppSpacing.sm,
              children: [
                PillChip(label: 'All', selected: true, onTap: () {}),
                PillChip(
                    label: 'Food',
                    selected: false,
                    size: PillSize.compact,
                    onTap: () {}),
                AddPillChip(onTap: () {}),
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Column(children: [
              SectionHeader('Timeline'),
              TimelineStep(stepNumber: 1, child: Text('Advance')),
              TimelineStep(isLast: true, child: Text('Final payment')),
            ]),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: EmptyState(
              icon: AppIcons.noResults,
              title: 'Nothing in December',
              message: 'Records outside the range are hidden.',
              actionLabel: 'Show all time',
              onAction: () {},
              secondaryLabel: 'Change range',
              onSecondary: () {},
              boxed: true,
              compact: true,
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SkeletonRows(rows: 2)),
        SliverGroupedSection(
          itemCount: extraRows,
          itemBuilder: (_, i) => AppListRow(
            leading: const CategoryGlyph(name: 'Groceries'),
            title: 'Row $i',
            amount: 'Rs $i',
            onTap: () {},
          ),
        ),
      ],
    );

/// The skeleton pulses forever, so pumpAndSettle never settles; two seconds
/// of frames covers every entrance and scroll fling here.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

double _opacityOf(WidgetTester tester, String text) => tester
    .widget<FadeTransition>(find
        .ancestor(
            of: find.text(text, skipOffstage: false),
            matching: find.byType(FadeTransition, skipOffstage: false))
        .first)
    .opacity
    .value;

void main() {
  void phone(WidgetTester tester, {double height = 760}) {
    tester.view.physicalSize = Size(360 * 3, height * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('large title collapses into the bar on scroll', (tester) async {
    phone(tester);
    await tester.pumpWidget(_app(_showcase()));
    await _settle(tester);

    expect(_opacityOf(tester, 'Activity'), 1);
    expect(_opacityOf(tester, 'Compact'), 0);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -150));
    await _settle(tester);

    expect(_opacityOf(tester, 'Activity'), 0);
    expect(_opacityOf(tester, 'Compact'), 1);

    // And back.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 600));
    await _settle(tester);
    expect(_opacityOf(tester, 'Activity'), 1);
    expect(_opacityOf(tester, 'Compact'), 0);
  });

  testWidgets('content starts below the glass bar and scrolls under it',
      (tester) async {
    phone(tester);
    await tester.pumpWidget(_app(_showcase()));
    await _settle(tester);

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.extendBodyBehindAppBar, isTrue);
    // Top inset lives in the scroll padding: at rest the large title clears
    // the toolbar; the scroll view itself starts at the top of the screen.
    expect(tester.getTopLeft(find.byType(CustomScrollView)).dy, 0);
    expect(tester.getTopLeft(find.text('Activity')).dy,
        greaterThanOrEqualTo(kToolbarHeight));
  });

  for (final dark in [false, true]) {
    testWidgets('builds without errors in ${dark ? 'dark' : 'light'}',
        (tester) async {
      phone(tester);
      await tester.pumpWidget(_app(_showcase(), dark: dark));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Activity'), findsOneWidget);

      // Every part of the page, scrolled through.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
      await _settle(tester);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no overflow at 1.3x text scale', (tester) async {
    phone(tester);
    for (final dark in [false, true]) {
      await tester.pumpWidget(_app(_showcase(), dark: dark, textScale: 1.3));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -1200));
      await _settle(tester);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('tap targets are at least 48dp and labelled', (tester) async {
    // Tall enough that every control is on screen at once.
    phone(tester, height: 2600);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(_showcase(extraRows: 2)));
    await _settle(tester);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('selected avatar exposes selection, not colour alone',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_app(const Scaffold(
      body: Center(child: MonogramAvatar(name: 'Ali Raza', selected: true)),
    )));
    await _settle(tester);
    expect(find.text('AR'), findsOneWidget);
    expect(
      tester.getSemantics(find.byType(MonogramAvatar)),
      matchesSemantics(label: 'Ali Raza', isSelected: true, hasSelectedState: true),
    );
    handle.dispose();
  });

  test('monogram initials', () {
    expect(monogramInitials('Zara Khan'), 'ZK');
    expect(monogramInitials('ali'), 'A');
    expect(monogramInitials('  '), '?');
    expect(monogramInitials('demo.saran@example.com'), 'D');
    expect(monogramInitials('Muhammad Ali Raza'), 'MR');
  });

  testWidgets('a circle button is pressable through semantics', (tester) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(_app(LargeTitleScaffold(
      title: 'Home',
      actions: [
        CircleIconButton(
          tooltip: 'Settings and account',
          onPressed: () => taps++,
          child: const MonogramAvatar(
              name: 'Saran Zafar', size: 36, semanticLabel: ''),
        ),
      ],
      slivers: const [],
    )));
    tester.semantics.tap(find.semantics.byLabel('Settings and account'));
    await tester.pump();
    expect(taps, 1);
    handle.dispose();
  });

  testWidgets('the back label is not cut short at 1.3x', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(
      LargeTitleScaffold(
        title: 'Backup',
        showBack: true,
        // The test font draws every glyph 1em wide, so "Home" at 1.3x is
        // already wider than the old fixed 112dp slot.
        backLabel: 'Home',
        onBack: () {},
        slivers: const [],
      ),
      textScale: 1.3,
    ));
    final paragraph =
        tester.renderObject<RenderParagraph>(find.text('Home'));
    expect(paragraph.didExceedMaxLines, isFalse);
  });

  testWidgets('a sliver grouped section clips its end rows to the card',
      (tester) async {
    await tester.pumpWidget(_app(Scaffold(
      body: CustomScrollView(slivers: [
        SliverGroupedSection(
          itemCount: 3,
          itemBuilder: (_, i) => ColoredBox(
              color: const Color(0xFF000000), child: Text('row $i')),
        ),
      ]),
    )));
    Finder clip(String t) =>
        find.ancestor(of: find.text(t), matching: find.byType(ClipRRect));
    expect(clip('row 0'), findsOneWidget);
    expect(clip('row 1'), findsNothing);
    expect(clip('row 2'), findsOneWidget);
  });
}
