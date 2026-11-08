import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/hero.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../../shell/home_shell.dart';
import '../../backup/ui/widgets/profile_chip.dart';
import '../../search/ui/global_search_page.dart';
import '../../search/ui/search_expand.dart';
import '../../search/ui/search_icon_button.dart';
import '../../records/ui/record_form_page.dart';
import '../../records/widgets/record_tile.dart';
import '../../shared/empty_state.dart';
import '../../../core/routes.dart';
import '../../shared/section_header.dart';
import 'home_chart_card.dart';
import 'widgets/groups_summary_card.dart';
import 'widgets/settings_moved_coach.dart';
import '../../../core/icons.dart';
import '../../../core/widgets/tap_target.dart';

/// The page itself watches nothing: every section below is its own
/// `ConsumerWidget` and subscribes only to what it renders, so a new record
/// rebuilds the cards that show it instead of the whole `ListView`.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: context.palette.accent,
          onRefresh: () async {
            ref.invalidate(dashboardStatsProvider);
            ref.invalidate(recentRecordsProvider);
            ref.invalidate(chartDataProvider);
            ref.invalidate(customChartDataProvider);
            await ref.read(dashboardStatsProvider.future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.lg, AppSpacing.xl, AppSpacing.navClearance),
            children: [
              const _Header(),
              const SettingsMovedCoach(),
              const SizedBox(height: AppSpacing.xl),
              FadeIn(
                delay: AppMotion.staggerDelay(1),
                child: const _BalanceSection(),
              ),
              const SizedBox(height: AppSpacing.lg),
              FadeIn(
                delay: AppMotion.staggerDelay(2),
                child: const _OutstandingSection(),
              ),
              const SizedBox(height: AppSpacing.lg),
              const GroupsSummaryCard(),
              FadeIn(
                delay: AppMotion.staggerDelay(3),
                child: const HomeChartCard(),
              ),
              const SizedBox(height: AppSpacing.xxl),
              const _RecentHeader(),
              const SizedBox(height: AppSpacing.sm),
              const _RecentSection(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Greeting + search + profile. Only the display name changes it.
class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(displayNameProvider);
    final greeting = name.isEmpty ? 'Hello there' : 'Hi, $name';

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              XSwitcher(
                duration: AppMotion.fast,
                child: Text(
                  greeting,
                  key: ValueKey(greeting),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style:
                      AppTextStyles.caption.copyWith(color: context.inkMuted),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text('Your money',
                  style: AppTextStyles.headline.copyWith(color: context.ink)),
            ],
          ),
        ),
        SearchIconButton(
          chip: true,
          onTap: (origin) => Navigator.of(context).push(
            SearchExpandRoute<void>(
              origin: origin,
              builder: (_) => const GlobalSearchPage(),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        const ProfileChip(),
      ],
    );
  }
}

class _BalanceSection extends ConsumerWidget {
  const _BalanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(dashboardStatsProvider);
    final currency = ref.watch(currencyProvider);
    final balanceHidden = ref.watch(balanceHiddenProvider);

    return XSwitcher(
      child: stats.when(
        loading: () =>
            const _BalanceCardSkeleton(key: ValueKey('balance-loading')),
        error: (e, _) =>
            Text('Error: $e', key: const ValueKey('balance-error')),
        data: (s) => _BalanceCard(
            key: const ValueKey('balance-data'),
            stats: s,
            currency: currency,
            hidden: balanceHidden,
            onToggle: () =>
                ref.read(balanceHiddenProvider.notifier).set(!balanceHidden)),
      ),
    );
  }
}

class _OutstandingSection extends ConsumerWidget {
  const _OutstandingSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(dashboardStatsProvider);
    final currency = ref.watch(currencyProvider);

    return XSwitcher(
      child: stats.maybeWhen(
        data: (s) => s.outstandingLoanCount + s.outstandingBorrowedCount == 0
            ? const SizedBox.shrink(key: ValueKey('out-empty'))
            : _OutstandingCard(
                key: const ValueKey('out-card'), stats: s, currency: currency),
        orElse: () => const SizedBox.shrink(key: ValueKey('out-none')),
      ),
    );
  }
}

/// "Recent activity" label. Needs only to know whether stats have loaded.
class _RecentHeader extends ConsumerWidget {
  const _RecentHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(dashboardStatsProvider.select((s) => s.hasValue));

    return SectionHeader(
      'Recent activity',
      trailing: loaded
          ? TapTarget(
              onTap: () => ref.read(shellNavProvider.notifier).goToTab(ShellTab.records),
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('See all',
                      style: AppTextStyles.caption
                          .copyWith(color: context.inkMuted)),
                  Icon(AppIcons.chevron,
                      size: AppIconSize.sm, color: context.inkSubtle),
                ],
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}

class _RecentSection extends ConsumerWidget {
  const _RecentSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentRecordsProvider);
    final currency = ref.watch(currencyProvider);

    return XSwitcher(
      child: recent.when(
        loading: () => const Padding(
          key: ValueKey('recent-loading'),
          padding: EdgeInsets.symmetric(vertical: AppSpacing.xxxl),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (e, _) => Text('$e', key: const ValueKey('recent-error')),
        data: (items) {
          if (items.isEmpty) {
            return EmptyState(
              key: const ValueKey('recent-empty'),
              illustration: 'assets/illustrations/track.svg',
              boxed: true,
              compact: true,
              title: 'Nothing tracked yet',
              message: 'Log an expense or income to get started.',
              actionLabel: 'Add first record',
              onAction: () => AppRoute.push(
                  context, const RecordFormPage(type: RecordType.expense),
                  modal: true),
            );
          }
          return HeroScope(
            name: 'home',
            child: Column(
              key: const ValueKey('recent-list'),
              children: [
                for (final r in items)
                  FadeIn(
                    key: ValueKey(r.id),
                    child: RecordTile(record: r, currency: currency),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    super.key,
    required this.stats,
    required this.currency,
    required this.hidden,
    required this.onToggle,
  });
  final DashboardStats stats;
  final CurrencyOption currency;
  final bool hidden;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // The hero is a dark surface in BOTH themes — inverted black in light,
    // and a raised step of the ramp in dark. Every foreground derives from
    // `onHero`, so nothing here assumes a particular background.
    final cardBg = p.heroSurface;
    final foreground = p.onHero;
    final muted = foreground.withValues(alpha: 0.60);
    final subtle = foreground.withValues(alpha: 0.40);
    final hairline = foreground.withValues(alpha: 0.12);
    // Neutral: only the balance figure itself carries the accent.
    final valueColor = foreground;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.hero),
        boxShadow: context.softShadow,
      ),
      child: ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.hero),
      child: Container(
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(AppRadii.hero),
        ),
        child: Stack(
          children: [
            // Faint top sheen so the hero reads like a premium surface.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      // Softer in dark: the ramp surface is already lifted,
                      // so a full-strength sheen reads as a smear.
                      foreground.withValues(alpha: p.isDark ? 0.03 : 0.05),
                      foreground.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                    painter: _BalanceDecorPainter(
                        accent: context.palette.accent)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.xxl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        height: 5,
                        width: 5,
                        decoration: BoxDecoration(
                          color: context.palette.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text('AVAILABLE BALANCE',
                          style:
                              AppTextStyles.overline.copyWith(color: muted)),
                      const Spacer(),
                      TapTarget(
                        onTap: onToggle,
                        label: hidden ? 'Show balance' : 'Hide balance',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.tight, vertical: AppSpacing.xs),
                          child: Icon(
                            hidden
                                ? AppIcons.hidden
                                : AppIcons.visible,
                            color: muted,
                            size: AppIconSize.dense,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
                        decoration: BoxDecoration(
                          color: p.accentSoftOn(p.heroSurface),
                          borderRadius: BorderRadius.circular(AppRadii.pill),
                        ),
                        child: Text(currency.code,
                            style: AppTextStyles.caption.copyWith(
                                color: foreground,
                                fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  XSwitcher(
                    child: hidden
                        ? Text(
                            '••••••',
                            key: const ValueKey('bal-hidden'),
                            style: AppTextStyles.heroAmount.copyWith(color: context.palette.accent),
                          )
                        : AnimatedMoney(
                            key: const ValueKey('bal-shown'),
                            minor: stats.availableBalance,
                            currency: currency,
                            style: AppTextStyles.heroAmount.copyWith(color: context.palette.accent),
                          ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  Container(height: 1, color: hairline),
                  const SizedBox(height: AppSpacing.lg),
                  Row(
                    children: [
                      Expanded(
                        child: _MiniStat(
                          label: 'Income (mo)',
                          minor: stats.monthIncomeMinor,
                          currency: currency,
                          icon: AppIcons.income,
                          valueColor: valueColor,
                          mutedColor: muted,
                          subtleColor: subtle,
                          accentDot: true,
                          hidden: hidden,
                        ),
                      ),
                      Container(width: 1, height: 36, color: hairline),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: AppSpacing.md),
                          child: _MiniStat(
                            label: 'Expense (mo)',
                            minor: stats.monthExpenseMinor,
                            currency: currency,
                            icon: AppIcons.expense,
                            valueColor: valueColor,
                            mutedColor: muted,
                            subtleColor: subtle,
                            hidden: hidden,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.minor,
    required this.currency,
    required this.icon,
    required this.valueColor,
    required this.mutedColor,
    required this.subtleColor,
    this.accentDot = false,
    this.hidden = false,
  });
  final String label;
  final int minor;
  final CurrencyOption currency;
  final IconData icon;
  final Color valueColor;
  final Color mutedColor;
  final Color subtleColor;
  final bool accentDot;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Icon(icon,
              size: AppIconSize.xs,
              color: accentDot ? context.palette.accent : subtleColor),
          const SizedBox(width: AppSpacing.xs),
          Text(label,
              style: AppTextStyles.caption.copyWith(color: mutedColor)),
        ]),
        const SizedBox(height: AppSpacing.xs),
        XSwitcher(
          child: hidden
              ? Text('•••',
                  key: const ValueKey('mini-hidden'),
                  style: AppTextStyles.title
                      .copyWith(color: valueColor, fontWeight: FontWeight.w700))
              : AnimatedMoney(
                  key: const ValueKey('mini-shown'),
                  minor: minor,
                  currency: currency,
                  style: AppTextStyles.title
                      .copyWith(color: valueColor, fontWeight: FontWeight.w700),
                ),
        ),
      ],
    );
  }
}

class _BalanceDecorPainter extends CustomPainter {
  /// The accent is injected rather than read from context — a painter has no
  /// BuildContext, and this keeps it theme-agnostic.
  const _BalanceDecorPainter({required this.accent});

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    const base = 0.35;
    const bright = 0.70;
    const scanAlpha = 0.08;
    const arcAlpha = 0.15;

    final stroke = Paint()
      ..color = accent.withValues(alpha: base)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;

    canvas.drawLine(
      Offset(size.width - 36, 14),
      Offset(size.width - 8, 42),
      stroke,
    );
    canvas.drawLine(
      Offset(size.width - 22, 12),
      Offset(size.width - 12, 22),
      stroke..color = accent.withValues(alpha: bright),
    );

    final scan = Paint()
      ..color = accent.withValues(alpha: scanAlpha)
      ..strokeWidth = 1;
    const scanY1 = 78.0;
    const scanY2 = 108.0;
    canvas.drawLine(const Offset(0, scanY1), Offset(size.width, scanY1), scan);
    canvas.drawLine(const Offset(0, scanY2), Offset(size.width, scanY2), scan);

    final arc = Paint()
      ..color = accent.withValues(alpha: arcAlpha)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(Offset(-30, size.height + 20), 70, arc);
  }

  @override
  bool shouldRepaint(covariant _BalanceDecorPainter old) =>
      old.accent != accent;
}

class _BalanceCardSkeleton extends StatelessWidget {
  const _BalanceCardSkeleton({super.key});
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 200,
      decoration: BoxDecoration(
        color: context.palette.heroSurface,
        borderRadius: BorderRadius.circular(AppRadii.panel),
      ),
      child: Center(
          child: CircularProgressIndicator(color: context.palette.accent)),
    );
  }
}

class _OutstandingCard extends ConsumerWidget {
  const _OutstandingCard(
      {super.key, required this.stats, required this.currency});
  final DashboardStats stats;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PressScale(
      onTap: () => ref.read(shellNavProvider.notifier).goToTab(ShellTab.loans),
      child: Container(
        decoration: BoxDecoration(
          color: context.palette.accentSoft,
          borderRadius: BorderRadius.circular(AppRadii.card),
        ),
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          children: [
            Container(
              height: 40,
              width: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius: BorderRadius.circular(AppRadii.chip),
              ),
              child: Icon(AppIcons.loans,
                  color: context.ink, size: AppIconSize.md),
            ),
          const SizedBox(width: AppSpacing.cozy),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (stats.outstandingLoanCount > 0) ...[
                  Text(
                      'Lent · ${stats.outstandingLoanCount}',
                      style: AppTextStyles.caption
                          .copyWith(color: context.inkMuted)),
                  const SizedBox(height: AppSpacing.xxs),
                  AnimatedMoney(
                    minor: stats.outstandingLoanMinor,
                    currency: currency,
                    style: AppTextStyles.title.copyWith(
                        fontWeight: FontWeight.w700, color: context.ink),
                  ),
                ],
                if (stats.outstandingLoanCount > 0 &&
                    stats.outstandingBorrowedCount > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    child: Container(
                        height: 1,
                        color: context.palette.accent.withValues(alpha: 0.18)),
                  ),
                if (stats.outstandingBorrowedCount > 0) ...[
                  Text(
                      'Borrowed · ${stats.outstandingBorrowedCount}',
                      style: AppTextStyles.caption
                          .copyWith(color: context.inkMuted)),
                  const SizedBox(height: AppSpacing.xxs),
                  AnimatedMoney(
                    minor: stats.outstandingBorrowedMinor,
                    currency: currency,
                    style: AppTextStyles.title.copyWith(
                        fontWeight: FontWeight.w700, color: context.ink),
                  ),
                ],
              ],
            ),
          ),
          Icon(AppIcons.chevron, color: context.inkSubtle),
        ],
      ),
      ),
    );
  }
}
