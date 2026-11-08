import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../shared/app_sheet.dart';
import '../data/account_providers.dart';
import '../data/account_repo.dart';
import 'code_boxes.dart';

const kResendSeconds = 60;

/// Opens the sign-in sheet. Resolves true once a session exists.
Future<bool?> showSignInSheet(BuildContext context) => AppSheet.show<bool>(
      context,
      builder: (_) => const SignInSheet(),
    );

enum _Step { choose, email, code }

class SignInSheet extends ConsumerStatefulWidget {
  const SignInSheet({super.key});

  @override
  ConsumerState<SignInSheet> createState() => _SignInSheetState();
}

class _SignInSheetState extends ConsumerState<SignInSheet> {
  final _email = TextEditingController();
  _Step _step = _Step.choose;
  String _code = '';
  bool _busy = false;
  String? _error;
  int _resendIn = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    super.dispose();
  }

  AccountRepo get _repo => ref.read(accountRepoProvider)!;

  /// Runs [body] with the busy flag and inline error handling. On failure the
  /// form state (email, typed code) is left untouched so a retry is one tap.
  Future<bool> _run(Future<void> Function() body) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await body();
      return true;
    } on AccountException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _google() async {
    var signedIn = false;
    final ok = await _run(() async => signedIn = await _repo.signInWithGoogle());
    if (ok && signedIn && mounted) {
      AppHaptics.success();
      Navigator.pop(context, true);
    }
  }

  Future<void> _sendCode() async {
    final ok = await _run(() => _repo.sendEmailCode(_email.text));
    if (!ok || !mounted) return;
    setState(() {
      _step = _Step.code;
      _code = '';
    });
    _startCountdown();
  }

  Future<void> _resend() async {
    final ok = await _run(() => _repo.sendEmailCode(_email.text));
    if (ok) _startCountdown();
  }

  Future<void> _verify() async {
    final ok = await _run(() => _repo.verifyEmailCode(_email.text, _code));
    if (ok && mounted) {
      AppHaptics.success();
      Navigator.pop(context, true);
    }
  }

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _resendIn = kResendSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn--);
      if (_resendIn <= 0) t.cancel();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xxl + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              switch (_step) {
                _Step.choose => 'Sign in',
                _Step.email => 'Continue with email',
                _Step.code => 'Enter the code',
              },
              style: AppTextStyles.headline.copyWith(color: context.ink),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              switch (_step) {
                _Step.choose =>
                  'An account is only needed for Groups. Everything else works without one.',
                _Step.email => "We'll email you a 6-digit code. No password.",
                _Step.code => 'Sent to ${AccountRepo.normalizeEmail(_email.text)}',
              },
              style: AppTextStyles.caption.copyWith(color: context.inkMuted),
            ),
            const SizedBox(height: AppSpacing.xl),
            ...switch (_step) {
              _Step.choose => _chooseStep(),
              _Step.email => _emailStep(),
              _Step.code => _codeStep(),
            },
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(AppIcons.error,
                        size: AppIconSize.sm,
                        color: context.palette.dangerContent),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(_error!,
                          style: AppTextStyles.caption.copyWith(
                              color: context.palette.dangerContent)),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _chooseStep() => [
        FilledButton.icon(
          onPressed: _busy ? null : _google,
          icon: const Icon(AppIcons.accountCircle),
          label: const Text('Continue with Google'),
        ),
        const SizedBox(height: AppSpacing.md),
        OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => setState(() {
                    _step = _Step.email;
                    _error = null;
                  }),
          icon: const Icon(AppIcons.mail),
          label: const Text('Continue with email'),
        ),
      ];

  List<Widget> _emailStep() => [
        TextField(
          controller: _email,
          autofocus: true,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.done,
          enabled: !_busy,
          decoration: const InputDecoration(hintText: 'you@example.com'),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) {
            if (AccountRepo.isValidEmail(_email.text)) _sendCode();
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _busy || !AccountRepo.isValidEmail(_email.text)
              ? null
              : _sendCode,
          child: const Text('Send code'),
        ),
        const SizedBox(height: AppSpacing.xs),
        _backButton(_Step.choose),
      ];

  List<Widget> _codeStep() => [
        CodeBoxes(
          enabled: !_busy,
          hasError: _error != null,
          onChanged: (v) => setState(() {
            _code = v;
            _error = null;
          }),
        ),
        const SizedBox(height: AppSpacing.lg),
        FilledButton(
          onPressed: _busy || _code.length != kCodeLength ? null : _verify,
          child: _busy
              ? const SizedBox.square(
                  dimension: AppIconSize.md,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Verify'),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Expanded(child: _backButton(_Step.email, label: 'Change email')),
            TextButton(
              onPressed: _busy || _resendIn > 0 ? null : _resend,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: Text(_resendIn > 0 ? 'Resend in ${_resendIn}s' : 'Resend code'),
            ),
          ],
        ),
      ];

  Widget _backButton(_Step to, {String label = 'Back'}) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: _busy
              ? null
              : () {
                  _timer?.cancel();
                  setState(() {
                    _step = to;
                    _error = null;
                  });
                },
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          child: Text(label),
        ),
      );
}
