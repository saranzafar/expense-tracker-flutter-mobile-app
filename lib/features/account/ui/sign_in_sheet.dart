import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../backup/data/backup_prefs.dart';
import '../../backup/ui/backup_page.dart';
import '../../shared/family_drawer.dart';
import '../../shared/island/island.dart';
import '../data/account_providers.dart';
import '../data/account_repo.dart';
import 'code_boxes.dart';

const kResendSeconds = 60;

/// Opens the sign-in drawer: method (Google first, then email) → email →
/// 6-digit code. Resolves true once a session exists, null when dismissed.
///
/// The island says "Signed in · Groups unlocked" the moment the session
/// exists, so it is the confirmation even when the drawer stays open. With
/// [offerBackup], and Drive backup not already on, the drawer then ends on a
/// secondary "Also back up to Drive?" step instead of closing: offered, never
/// done automatically, because Groups sign-in must not turn backup on.
Future<bool?> showSignInSheet(
  BuildContext context, {
  bool offerBackup = false,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final navigator = Navigator.of(context);
  final flow = SignInFlow(
    container.read(accountRepoProvider)!,
    offerBackup: offerBackup && !container.read(backupPrefsProvider).enabled,
    onSignedIn: () => container
        .read(islandProvider.notifier)
        .showSaved('Signed in', subtitle: 'Groups unlocked'),
  );
  final outcome = await showFamilyDrawer<SignInOutcome>(
    context,
    semanticsLabel: 'Sign in',
    steps: signInSteps(flow),
  );
  flow.stop();
  // A session can exist even when the drawer was dismissed from the backup
  // offer (✕, scrim, back): the sign-in itself already happened.
  if (!flow.signedIn) return null;
  if (outcome == SignInOutcome.setUpBackup) {
    unawaited(navigator.push(AppRoute.page<void>(const BackupPage())));
  }
  return true;
}

/// How the drawer closed after a successful sign-in.
enum SignInOutcome { signedIn, setUpBackup }

/// The drawer's steps, in order. Their indexes are the step numbers the flow
/// moves between.
enum SignInStep { method, email, code, backup }

/// The sign-in state shared by every step of the drawer: the email, the
/// typed code, the busy flag, the inline error and the resend countdown.
///
/// Lives for one drawer. It is never disposed: steps still listen to it while
/// the card animates out, and it holds no controllers, only values and a
/// timer that [stop] cancels.
@visibleForTesting
class SignInFlow extends ChangeNotifier {
  SignInFlow(this._repo, {this.offerBackup = false, this.onSignedIn});

  final AccountRepo _repo;
  final bool offerBackup;

  /// Runs once, when the session first exists: before the backup offer, so
  /// the island confirms the sign-in rather than the drawer.
  final VoidCallback? onSignedIn;

  String email = '';
  String code = '';
  bool busy = false;
  int resendIn = 0;
  bool signedIn = false;

  /// The error and the step it belongs to: going back a step must not show
  /// the code step's "wrong code" under the email field.
  String? _error;
  SignInStep? _errorStep;
  Timer? _timer;
  bool _stopped = false;

  String? errorFor(SignInStep step) => _errorStep == step ? _error : null;

  bool get emailValid => AccountRepo.isValidEmail(email);
  bool get codeComplete => code.length == kCodeLength;

  void _set(VoidCallback change) {
    if (_stopped) return;
    change();
    notifyListeners();
  }

  void setEmail(String v) => _set(() {
    email = v;
    if (_errorStep == SignInStep.email) _error = null;
  });

  void setCode(String v) => _set(() {
    code = v;
    if (_errorStep == SignInStep.code) _error = null;
  });

  /// Runs [body] with the busy flag and inline error handling. On failure the
  /// form state (email, typed code) is left untouched so a retry is one tap.
  Future<bool> _run(SignInStep step, Future<void> Function() body) async {
    _set(() {
      busy = true;
      _error = null;
    });
    try {
      await body();
      return true;
    } on AccountException catch (e) {
      _set(() {
        _error = e.message;
        _errorStep = step;
      });
      return false;
    } finally {
      _set(() => busy = false);
    }
  }

  Future<void> google(FamilyDrawerController<SignInOutcome> c) async {
    var ok = false;
    final ran = await _run(
      SignInStep.method,
      () async => ok = await _repo.signInWithGoogle(),
    );
    if (ran && ok) _succeeded(c);
  }

  Future<void> sendCode(FamilyDrawerController<SignInOutcome> c) async {
    if (busy || !emailValid) return;
    final ok = await _run(SignInStep.email, () => _repo.sendEmailCode(email));
    if (!ok || _stopped) return;
    _set(() => code = '');
    c.next(SignInStep.code.index);
    _startCountdown();
  }

  Future<void> resend() async {
    final ok = await _run(SignInStep.code, () => _repo.sendEmailCode(email));
    if (ok) _startCountdown();
  }

  Future<void> verify(FamilyDrawerController<SignInOutcome> c) async {
    if (busy || !codeComplete) return;
    final ok = await _run(
      SignInStep.code,
      () => _repo.verifyEmailCode(email, code),
    );
    if (ok) _succeeded(c);
  }

  void _succeeded(FamilyDrawerController<SignInOutcome> c) {
    if (_stopped) return;
    signedIn = true;
    _timer?.cancel();
    AppHaptics.success();
    onSignedIn?.call();
    if (offerBackup) {
      // No way back from here: the code is spent and the session exists.
      c.replace(SignInStep.backup.index);
    } else {
      c.close(SignInOutcome.signedIn);
    }
  }

  void _startCountdown() {
    _timer?.cancel();
    _set(() => resendIn = kResendSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_stopped) return t.cancel();
      _set(() => resendIn--);
      if (resendIn <= 0) t.cancel();
    });
  }

  /// The drawer is gone: no more state changes, no more ticks.
  void stop() {
    _stopped = true;
    _timer?.cancel();
  }
}

/// The four steps of the sign-in drawer, driven by [flow].
@visibleForTesting
List<FamilyDrawerStep<SignInOutcome>> signInSteps(SignInFlow flow) {
  Widget watch(Widget Function(BuildContext) build) => ListenableBuilder(
    listenable: flow,
    builder: (context, _) => build(context),
  );

  return [
    FamilyDrawerStep(
      title: 'Sign in for Groups',
      builder: (context, c) => watch(
        (context) => _Body(
          lead:
              'Your personal ledger stays on this phone. An account is '
              'only needed for Groups.',
          error: flow.errorFor(SignInStep.method),
          children: [
            FilledButton.icon(
              onPressed: flow.busy ? null : () => flow.google(c),
              icon: flow.busy
                  ? const _Spinner()
                  : const Icon(AppIcons.accountCircle),
              label: const Text('Continue with Google'),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              onPressed: flow.busy
                  ? null
                  : () => c.next(SignInStep.email.index),
              icon: const Icon(AppIcons.mail),
              label: const Text('Use email'),
            ),
          ],
        ),
      ),
    ),
    FamilyDrawerStep(
      title: 'Continue with email',
      builder: (context, c) => watch(
        (context) => _Body(
          lead: "We'll email you a 6-digit code. No password.",
          error: flow.errorFor(SignInStep.email),
          children: [
            _EmailField(flow: flow, onSubmitted: () => flow.sendCode(c)),
          ],
        ),
      ),
      actions: (context, c) => watch(
        (context) => FilledButton(
          style: _onRaised(context),
          onPressed: flow.busy || !flow.emailValid
              ? null
              : () => flow.sendCode(c),
          child: flow.busy ? const _Spinner() : const Text('Send code'),
        ),
      ),
    ),
    FamilyDrawerStep(
      title: 'Enter the code',
      builder: (context, c) => watch((context) {
        final error = flow.errorFor(SignInStep.code);
        return _Body(
          lead: 'Sent to ${AccountRepo.normalizeEmail(flow.email)}',
          error: error,
          children: [
            CodeBoxes(
              enabled: !flow.busy,
              hasError: error != null,
              onChanged: flow.setCode,
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TextButton(
                  onPressed: flow.busy ? null : c.back,
                  style: TextButton.styleFrom(
                    minimumSize: const Size.square(AppSpacing.tapTarget),
                  ),
                  child: const Text('Change email'),
                ),
                TextButton(
                  onPressed: flow.busy || flow.resendIn > 0
                      ? null
                      : flow.resend,
                  style: TextButton.styleFrom(
                    minimumSize: const Size.square(AppSpacing.tapTarget),
                  ),
                  child: Text(
                    flow.resendIn > 0
                        ? 'Resend in ${flow.resendIn}s'
                        : 'Resend code',
                  ),
                ),
              ],
            ),
          ],
        );
      }),
      actions: (context, c) => watch(
        (context) => FilledButton(
          style: _onRaised(context),
          onPressed: flow.busy || !flow.codeComplete
              ? null
              : () => flow.verify(c),
          child: flow.busy ? const _Spinner() : const Text('Verify'),
        ),
      ),
    ),
    FamilyDrawerStep(
      title: 'Also back up to Drive?',
      builder: (context, c) => const _Body(
        lead: 'Optional. Drive backup is separate from Groups.',
        children: [
          _Note(
            'It stays off until you turn it on, and keeps a copy of your '
            'records in your own Google Drive.',
          ),
        ],
      ),
      actions: (context, c) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton(
            onPressed: () => c.close(SignInOutcome.setUpBackup),
            child: const Text('Set up backup'),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(
            onPressed: () => c.close(SignInOutcome.signedIn),
            child: const Text('Not now'),
          ),
        ],
      ),
    ),
  ];
}

/// One step's body: a short lead line, the controls, and the inline error.
class _Body extends StatelessWidget {
  const _Body({required this.lead, required this.children, this.error});

  final String lead;
  final List<Widget> children;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          lead,
          style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
        ),
        const SizedBox(height: AppSpacing.lg),
        ...children,
        if (error != null) ...[
          const SizedBox(height: AppSpacing.md),
          Semantics(
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(AppIcons.error, size: AppIconSize.sm, color: p.negative),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    error!,
                    style: AppTextStyles.caption.copyWith(color: p.negative),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: AppTextStyles.body.copyWith(color: context.palette.label),
  );
}

/// Progress inside a button, sized like its icon.
class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: AppIconSize.sm,
    child: CircularProgressIndicator(strokeWidth: 2),
  );
}

/// The email field. Owns its controller, so the controller is disposed only
/// when the field leaves the tree, after the drawer's exit animation, and
/// not when the drawer's future completes (see CLAUDE.md on the
/// `_dependents` crash).
class _EmailField extends StatefulWidget {
  const _EmailField({required this.flow, required this.onSubmitted});
  final SignInFlow flow;
  final VoidCallback onSubmitted;

  @override
  State<_EmailField> createState() => _EmailFieldState();
}

class _EmailFieldState extends State<_EmailField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.flow.email,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    autofocus: true,
    keyboardType: TextInputType.emailAddress,
    autofillHints: const [AutofillHints.email],
    textInputAction: TextInputAction.done,
    enabled: !widget.flow.busy,
    decoration: const InputDecoration(hintText: 'you@example.com'),
    onChanged: widget.flow.setEmail,
    onSubmitted: (_) => widget.onSubmitted(),
  );
}

/// The theme's disabled fill is p.fill, which on the raised drawer in dark is
/// ~1.05:1 and makes a disabled primary button all but vanish. One step
/// stronger keeps its shape visible while it waits for valid input.
ButtonStyle _onRaised(BuildContext context) =>
    FilledButton.styleFrom(disabledBackgroundColor: context.palette.avatarFill);
