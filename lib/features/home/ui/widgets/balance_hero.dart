import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/currency.dart';
import '../../../../core/formatters.dart';
import '../../../../core/haptics.dart';
import '../../../../core/icons.dart';
import '../../../../core/motion.dart';
import '../../../../core/theme.dart';
import '../../../../core/widgets/rolling_money.dart' show kHiddenAmountMask;
import '../../../../data/providers.dart';
import '../../../../data/screen_common.dart';
import '../../../../data/settings_repo.dart';
import '../../../cat/data/cat_emotions.dart' show CatPerchKind;
import '../../../cat/data/cat_world.dart' show CatPlacement;
import '../../../cat/ui/cat_perch.dart';
import '../../../shared/family_drawer.dart';
import '../../../shared/grouped_section.dart';
import '../../../shared/large_title_scaffold.dart';
import '../../../shared/loading.dart';
import '../../../shared/money.dart';
import '../../data/home_providers.dart';

/// "Available balance": the one hero number on Home. Tap opens the
/// breakdown drawer that explains how it is made.
class BalanceHero extends ConsumerWidget {
  const BalanceHero({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final balance = ref.watch(
      dashboardStatsProvider.select((s) => s.valueOrNull?.availableBalance),
    );
    final hasError = ref.watch(
      dashboardStatsProvider.select((s) => s.hasError),
    );
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);

    if (balance == null) {
      return Container(
        height: _skeletonHeight,
        decoration: groupedCardDecoration(p),
        alignment: Alignment.center,
        child: hasError
            ? Text(
                "Couldn't load your balance",
                style: AppTextStyles.rowDetail.copyWith(
                  color: p.labelSecondary,
                ),
              )
            : const DelayedVisible(
                child: SkeletonBox(
                  width: _skeletonBar,
                  height: AppSpacing.xxxl,
                ),
              ),
      );
    }

    return Semantics(
      button: true,
      hint: 'Shows how the balance is worked out',
      child: PressScale(
        scale: AppMotion.pressCard,
        onTap: () => showBalanceBreakdown(context),
        child: CatPerch(
          kind: CatPerchKind.top,
          placement: CatPlacement.topEdge,
          child: Container(
            decoration: groupedCardDecoration(p).copyWith(color: p.heroTint),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.xs,
                    AppSpacing.xs,
                    0,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: CatPerch.keepOut(
                            child: Text(
                              'Available balance',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.rowDetail.copyWith(
                                color: p.labelSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Controls: the cat never sits on a tappable thing.
                      CatPerch.keepOut(
                        child: CircleIconButton(
                          icon: hidden ? AppIcons.hidden : AppIcons.visible,
                          tooltip: hidden ? 'Show amounts' : 'Hide amounts',
                          onPressed: () {
                            AppHaptics.selection();
                            ref
                                .read(balanceHiddenProvider.notifier)
                                .set(!hidden);
                          },
                        ),
                      ),
                      CatPerch.keepOut(child: _Chip(text: currency.code)),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    // The gutter beside the digits is the cat's favourite seat.
                    child: CatPerch(
                      kind: CatPerchKind.balance,
                      placement: CatPlacement.rightOf,
                      child: AppRollingMoney(
                        minor: balance,
                        style: AppTextStyles.heroMoney,
                        semanticsPrefix: 'Available balance',
                      ),
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppSpacing.lg,
                    AppSpacing.sm,
                    AppSpacing.lg,
                    0,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _WeekChip(),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                const GroupedDivider(indent: 0),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.snug,
                  ),
                  child: Row(
                    children: [
                      // Two lines, not an ellipsis: at large text scales the
                      // caption wraps instead of running into "Updated…".
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: CatPerch.keepOut(
                            child: Text(
                              'Cash after loans & groups',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.caption.copyWith(
                                color: p.labelSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      const CatPerch.keepOut(child: _UpdatedAt()),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const double _skeletonHeight = 176;
  static const double _skeletonBar = 180;
}

/// "Updated just now": when the dashboard numbers last changed. Ticks once a
/// minute so "just now" turns into "5m ago" without anything else rebuilding.
class _UpdatedAt extends ConsumerStatefulWidget {
  const _UpdatedAt();

  @override
  ConsumerState<_UpdatedAt> createState() => _UpdatedAtState();
}

class _UpdatedAtState extends ConsumerState<_UpdatedAt> {
  late DateTime _at = ref.read(clockProvider)();
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(dashboardStatsProvider, (_, next) {
      if (next.hasValue) setState(() => _at = ref.read(clockProvider)());
    });
    final ago = timeAgo(_at, now: ref.read(clockProvider)());
    return Text(
      'Updated $ago',
      maxLines: 1,
      style: AppTextStyles.caption.copyWith(
        color: context.palette.labelSecondary,
      ),
    );
  }
}

/// "▲ 12,400 this week". Up is money in (positive); down is ordinary
/// spending, so it stays ink. Hidden with no movement.
class _WeekChip extends ConsumerWidget {
  const _WeekChip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final delta = ref.watch(weekCashFlowProvider).valueOrNull ?? 0;
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    if (delta == 0) return const SizedBox.shrink();
    final up = delta > 0;
    final amount = hidden
        ? kHiddenAmountMask
        : formatMoney(delta.abs(), currency);
    return Semantics(
      label:
          '${up ? 'Up' : 'Down'} ${hidden ? 'hidden amount' : amount} this week',
      excludeSemantics: true,
      child: _Chip(
        text: '${up ? '▲' : '▼'} $amount this week',
        color: up ? p.positive : p.label,
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.text, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(AppRadii.pill),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: AppTextStyles.caption.copyWith(
          color: color ?? p.label,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// The breakdown drawer: every term of `availableBalance` with its sign,
/// and why each one is there.
Future<void> showBalanceBreakdown(BuildContext context) {
  AppHaptics.light();
  return showFamilyDrawer<void>(
    context,
    semanticsLabel: 'Balance breakdown',
    steps: [
      FamilyDrawerStep<void>(
        title: 'Available balance',
        builder: (context, _) => const _Breakdown(),
      ),
    ],
  );
}

class _Breakdown extends ConsumerWidget {
  const _Breakdown();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final s = ref.watch(dashboardStatsProvider).valueOrNull;
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    if (s == null) return const SkeletonRows(rows: 4);

    String signed(int minor, {required bool plus}) {
      if (hidden) return kHiddenAmountMask;
      return '${plus ? '+' : '−'} ${formatMoney(minor.abs(), currency)}';
    }

    Widget line(String label, String detail, String amount, {Color? color}) =>
        MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: AppTextStyles.rowTitle.copyWith(color: p.label),
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        detail,
                        style: AppTextStyles.rowDetail.copyWith(
                          color: p.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Text(
                  amount,
                  style: AppTextStyles.amount.copyWith(color: color ?? p.label),
                ),
              ],
            ),
          ),
        );

    final groups = s.groupOwedToYou != 0 || s.groupYouOwe != 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        line(
          'Income',
          'Everything you have received',
          signed(s.incomeMinor, plus: true),
          color: p.positive,
        ),
        line(
          'Expenses',
          'Everything you have spent',
          signed(s.expenseMinor, plus: false),
        ),
        line(
          'Lent, still owed',
          'Left your pocket; counts again when repaid',
          signed(s.outstandingLoanMinor, plus: false),
        ),
        line(
          'Borrowed, still owed',
          'In your pocket, though you owe it',
          signed(s.outstandingBorrowedMinor, plus: true),
        ),
        if (groups) ...[
          line(
            'Groups, owed to you',
            'You fronted it for others',
            signed(s.groupOwedToYou, plus: false),
          ),
          line(
            'Groups, you owe',
            'Others paid your share',
            signed(s.groupYouOwe, plus: true),
          ),
        ],
        const Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: GroupedDivider(indent: 0),
        ),
        MergeSemantics(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Available',
                    style: AppTextStyles.title.copyWith(color: p.label),
                  ),
                ),
                Text(
                  hidden
                      ? kHiddenAmountMask
                      : (s.availableBalance < 0 ? '− ' : '') +
                            formatMoney(s.availableBalance.abs(), currency),
                  style: AppTextStyles.title.copyWith(color: p.label),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Cash you can spend right now. Loan repayments move the loan lines, '
          'not income. Groups only count in ${currency.code}.',
          style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
        ),
        const SizedBox(height: AppSpacing.sm),
      ],
    );
  }
}
