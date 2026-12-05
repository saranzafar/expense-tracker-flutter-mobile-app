import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/sliding_segment.dart';
import '../../../core/widgets/tap_target.dart';
import '../../../data/onboarding_repo.dart';
import '../../../data/settings_repo.dart';
import '../../account/data/account_providers.dart';
import '../../account/data/account_repo.dart';
import '../../account/ui/sign_in_sheet.dart';
import '../../shared/category_glyph.dart';
import '../../shared/island/island.dart';
import '../../shared/pill_chip.dart';

/// First-run wizard, one screen, three steps: what the app is, your name and
/// currency, and (only when Groups is configured) an optional sign-in pitch.
///
/// Skipping never blocks: "Skip" and "Maybe later" both finish. Finishing
/// marks onboarding seen and lets the root gate in app.dart swap to the
/// shell. It must not push a HomeShell itself: the gate builds one too, and
/// two shells would both run backup and sync triggers (brief §7 #19).
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  int _step = 0;
  late final TextEditingController _name;
  bool _busy = false;
  bool _finishing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: ref.read(displayNameProvider));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _groupsOn => ref.read(supabaseEnabledProvider);
  int get _stepCount => _groupsOn ? 3 : 2;
  bool get _isLast => _step == _stepCount - 1;

  /// Name goes through the existing notifier, which writes the repo; main()
  /// already reads it back on launch (the three-place rule is satisfied).
  Future<void> _saveName() async {
    final name = _name.text.trim();
    if (name.isNotEmpty && name != ref.read(displayNameProvider)) {
      await ref.read(displayNameProvider.notifier).set(name);
    }
  }

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    await _saveName();
    await ref.read(onboardingRepoProvider).markSeen();
    // The gate watches this; with skipLoadingOnRefresh it keeps showing this
    // page until the new value lands, then swaps to the shell. No flash.
    ref.invalidate(onboardingSeenProvider);
  }

  Future<void> _next() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (_step == 1) await _saveName();
    if (!mounted) return;
    if (_isLast) return _finish();
    setState(() {
      _step++;
      _error = null;
    });
  }

  void _back() {
    if (_step == 0) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _step--;
      _error = null;
    });
  }

  void _signedIn() {
    ref
        .read(islandProvider.notifier)
        .showSaved('Signed in', subtitle: 'Groups unlocked');
    _finish();
  }

  Future<void> _google() async {
    final repo = ref.read(accountRepoProvider);
    if (repo == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await repo.signInWithGoogle();
      if (!mounted) return;
      if (ok) {
        AppHaptics.success();
        _signedIn();
      }
    } on AccountException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _email() async {
    final ok = await showSignInSheet(context);
    if (ok == true && mounted) _signedIn();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final groupsOn = ref.watch(supabaseEnabledProvider);

    final Widget body = switch (_step) {
      0 => _WelcomeStep(groupsOn: groupsOn),
      1 => _ProfileStep(controller: _name, onSubmitted: _next),
      _ => _GroupsStep(error: _error),
    };

    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        backgroundColor: p.canvas,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: AppSpacing.tapTarget,
                child: Row(
                  children: [
                    if (_step > 0)
                      TapTarget(
                        onTap: _back,
                        label: 'Back',
                        child: Icon(AppIcons.back,
                            size: AppIconSize.md, color: p.label),
                      ),
                    const Spacer(),
                    if (!_isLast)
                      TapTarget(
                        onTap: _finish,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xl),
                          child: Text('Skip',
                              style: AppTextStyles.button
                                  .copyWith(color: p.labelSecondary)),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: DirectionalSwitcher(
                  index: _step,
                  alignment: Alignment.topLeft,
                  child: SingleChildScrollView(
                    key: ValueKey('onboarding-step-$_step'),
                    padding: const EdgeInsets.fromLTRB(AppSpacing.xxl,
                        AppSpacing.xxl, AppSpacing.xxl, AppSpacing.xl),
                    child: body,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _StepDots(count: _stepCount, current: _step),
                    const SizedBox(height: AppSpacing.xl),
                    if (_step == 2) ...[
                      FilledButton(
                        onPressed: _busy ? null : _google,
                        child: const Text('Continue with Google'),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      OutlinedButton(
                        onPressed: _busy ? null : _email,
                        child: const Text('Use email instead'),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      TextButton(
                        onPressed: _busy ? null : _finish,
                        child: Text('Maybe later',
                            style: AppTextStyles.button
                                .copyWith(color: p.labelSecondary)),
                      ),
                    ] else
                      FilledButton(
                        onPressed: _next,
                        child: XSwitcher(
                          duration: AppMotion.fast,
                          child: Text(
                            _isLast ? 'Get started' : 'Continue',
                            key: ValueKey(_isLast),
                          ),
                        ),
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

// ── Steps ───────────────────────────────────────────────────────────────────

class _WelcomeStep extends StatelessWidget {
  const _WelcomeStep({required this.groupsOn});
  final bool groupsOn;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final rows = [
      const _Feature(
        icon: AppIcons.lockOutline,
        title: 'Everything stays on your phone',
        detail: 'No account needed. Works offline.',
      ),
      groupsOn
          ? const _Feature(
              icon: AppIcons.groupsOff,
              title: 'Split bills with friends',
              detail: 'One expense, many people, live balances.',
            )
          : const _Feature(
              icon: AppIcons.recordsOff,
              title: 'Income and spending',
              detail: 'Log a record in seconds. Your balance follows.',
            ),
      const _Feature(
        icon: AppIcons.loansOff,
        title: 'Loans & projects',
        detail: 'Know who owes what, and when.',
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Welcome to Xpense Tracker',
            style: AppTextStyles.sectionHeader.copyWith(color: p.labelSecondary)),
        const SizedBox(height: AppSpacing.sm),
        Semantics(
          header: true,
          child: Text('Your money,\nat a glance.',
              style: AppTextStyles.largeTitle.copyWith(color: p.label)),
        ),
        const SizedBox(height: AppSpacing.xxxl),
        for (var i = 0; i < rows.length; i++)
          FadeIn(
            delay: AppMotion.staggerDelay(i + 1),
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xl),
              child: rows[i],
            ),
          ),
      ],
    );
  }
}

class _Feature extends StatelessWidget {
  const _Feature({required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return MergeSemantics(
      child: Row(
        children: [
          CategoryGlyph(icon: icon, size: _kFeatureGlyph),
          const SizedBox(width: AppSpacing.cozy),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: AppTextStyles.rowTitle.copyWith(color: p.label)),
                const SizedBox(height: AppSpacing.xxs),
                Text(detail,
                    style: AppTextStyles.rowDetail
                        .copyWith(color: p.labelSecondary)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Feature glyphs read a step larger than a list row's 32dp tile.
const double _kFeatureGlyph = 40;

class _ProfileStep extends ConsumerWidget {
  const _ProfileStep({required this.controller, required this.onSubmitted});
  final TextEditingController controller;
  final VoidCallback onSubmitted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final currency = ref.watch(currencyProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('Make it yours.',
              style: AppTextStyles.largeTitle.copyWith(color: p.label)),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text('Both can be changed later in Settings.',
            style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary)),
        const SizedBox(height: AppSpacing.xxl),
        Text('Your name',
            style: AppTextStyles.sectionHeader.copyWith(color: p.labelSecondary)),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          controller: controller,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          maxLength: 40,
          onSubmitted: (_) => onSubmitted(),
          style: AppTextStyles.body.copyWith(color: p.label),
          decoration: const InputDecoration(
            hintText: 'What should we call you?',
            counterText: '',
          ),
        ),
        const SizedBox(height: AppSpacing.xxl),
        Text('Currency',
            style: AppTextStyles.sectionHeader.copyWith(color: p.labelSecondary)),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          // Each compact chip already sits in a 48dp tap box (~7dp above and
          // below its pill), so extra run spacing made the rows read as a
          // loose list instead of one grid.
          runSpacing: 0,
          children: [
            for (final c in kCurrencies)
              PillChip(
                label: '${c.code} · ${c.symbol}',
                selected: c.code == currency.code,
                size: PillSize.compact,
                onTap: () => ref.read(currencyProvider.notifier).set(c.code),
              ),
          ],
        ),
      ],
    );
  }
}

class _GroupsStep extends StatelessWidget {
  const _GroupsStep({required this.error});
  final String? error;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text('Split with friends?',
              style: AppTextStyles.largeTitle.copyWith(color: p.label)),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'Sign in to share expenses in Groups and see who owes what, live. '
          'Your own records stay on this phone either way.',
          style: AppTextStyles.body.copyWith(color: p.labelSecondary),
        ),
        const SizedBox(height: AppSpacing.xxl),
        const _Feature(
          icon: AppIcons.groupsOff,
          title: 'Groups are optional',
          detail: 'Everything else works without an account.',
        ),
        const SizedBox(height: AppSpacing.xl),
        const _Feature(
          icon: AppIcons.cloudOutline,
          title: 'Backup is separate',
          detail: 'Signing in never turns on Drive backup.',
        ),
        if (error != null) ...[
          const SizedBox(height: AppSpacing.xl),
          Semantics(
            liveRegion: true,
            child: Text(error!,
                style: AppTextStyles.rowDetail.copyWith(color: p.negative)),
          ),
        ],
      ],
    );
  }
}

/// Progress dots: the current one is a wider ink pill.
class _StepDots extends StatelessWidget {
  const _StepDots({required this.count, required this.current});
  final int count;
  final int current;

  static const double _dot = 6;
  static const double _active = 22;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      label: 'Step ${current + 1} of $count',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: AppMotion.resolve(context, AppMotion.med),
              curve: AppMotion.enter,
              margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              height: _dot,
              width: i == current ? _active : _dot,
              decoration: BoxDecoration(
                color: i == current ? p.label : p.labelTertiary,
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
            ),
        ],
      ),
    );
  }
}
