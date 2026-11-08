import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/motion.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../data/onboarding_repo.dart';
import '../../../shell/home_shell.dart';

class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _controller = PageController();
  int _page = 0;

  static const _pages = <_Slide>[
    _Slide(
      svg: 'assets/illustrations/welcome.svg',
      title: 'Welcome to Xpense Tracker',
      body: 'A calm, focused way to keep track of your money.',
    ),
    _Slide(
      svg: 'assets/illustrations/track.svg',
      title: 'Track expenses & income',
      body:
          'Log records in seconds. Your balance updates instantly — no clutter.',
    ),
    _Slide(
      svg: 'assets/illustrations/loans.svg',
      title: 'Track loans you give',
      body:
          'Lend money to a friend? Track it with an expected return date.',
    ),
  ];

  bool get _isLast => _page == _pages.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await ref.read(onboardingRepoProvider).markSeen();
    ref.invalidate(onboardingSeenProvider);
    if (!mounted) return;
    AppRoute.replace<void>(context, const HomeShell());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, 0),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Xpense Tracker',
                      style: AppTextStyles.title.copyWith(
                          fontWeight: FontWeight.w700, color: context.ink)),
                  TextButton(
                    onPressed: _finish,
                    child: Text('Skip',
                        style: AppTextStyles.body
                            .copyWith(color: context.inkMuted)),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => _SlideView(slide: _pages[i]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.xxl),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (int i = 0; i < _pages.length; i++)
                        AnimatedContainer(
                          duration: AppMotion.med,
                          curve: AppMotion.enter,
                          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                          height: 6,
                          width: i == _page ? 22 : 6,
                          decoration: BoxDecoration(
                            color: i == _page
                                ? context.palette.accent
                                : context.hairline,
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: context.palette.accent,
                        foregroundColor: context.palette.onAccent,
                      ),
                      onPressed: () {
                        if (_isLast) {
                          _finish();
                        } else {
                          _controller.nextPage(
                            duration: AppMotion.slow,
                            curve: AppMotion.enter,
                          );
                        }
                      },
                      child: XSwitcher(
                        duration: AppMotion.fast,
                        child: Text(
                          _isLast ? 'Get started' : 'Continue',
                          key: ValueKey(_isLast),
                        ),
                      ),
                    ),
                  ),
                  if (_isLast) ...[
                    const SizedBox(height: AppSpacing.snug),
                    Text(
                      'Optional: back up to Google Drive anytime in Settings.',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption
                          .copyWith(color: context.inkSubtle),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Slide {
  final String svg;
  final String title;
  final String body;
  const _Slide({required this.svg, required this.title, required this.body});
}

class _SlideView extends StatelessWidget {
  const _SlideView({required this.slide});
  final _Slide slide;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.jumbo, AppSpacing.xxl, AppSpacing.jumbo, AppSpacing.xxl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: Center(
              child: FadeIn(
                key: ValueKey('svg-${slide.svg}'),
                child: SvgPicture.asset(
                  slide.svg,
                  height: 240,
                  fit: BoxFit.contain,
                  theme: SvgTheme(currentColor: context.ink),
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xxl),
          FadeIn(
            key: ValueKey('title-${slide.title}'),
            delay: AppMotion.staggerDelay(1),
            child: Text(slide.title,
                style: AppTextStyles.headlineLg.copyWith(color: context.ink),
                textAlign: TextAlign.center),
          ),
          const SizedBox(height: AppSpacing.snug),
          FadeIn(
            key: ValueKey('body-${slide.body}'),
            delay: AppMotion.staggerDelay(2),
            child: Text(slide.body,
                style: AppTextStyles.body.copyWith(color: context.inkMuted),
                textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}
