import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/icons.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../backup/data/backup_prefs.dart';
import '../../backup/data/google_auth.dart';
import '../../backup/ui/backup_page.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/app_sheet.dart';
import '../data/account_providers.dart';
import '../data/account_repo.dart';
import 'sign_in_sheet.dart';

/// Settings row for the Groups account. Renders nothing when Supabase isn't
/// configured, so builds without the dart-defines look exactly as before.
class AccountTile extends ConsumerWidget {
  const AccountTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(supabaseEnabledProvider)) return const SizedBox.shrink();
    final session = ref.watch(authSessionProvider).valueOrNull;
    final user = session?.user;
    final signedIn = user != null;

    return InkWell(
      onTap: () => signedIn ? _openSignedIn(context) : _signIn(context, ref),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.cozy),
          child: Row(
            children: [
              Icon(signedIn ? AppIcons.person : AppIcons.personOff,
                  size: AppIconSize.md, color: context.ink),
              const SizedBox(width: AppSpacing.cozy),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(signedIn ? 'Account' : 'Sign in',
                        style: AppTextStyles.body.copyWith(
                            color: context.ink, fontWeight: FontWeight.w600)),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      signedIn
                          ? (user.email ?? 'Signed in')
                          : 'Needed for Groups · optional',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.caption
                          .copyWith(color: context.inkMuted),
                    ),
                  ],
                ),
              ),
              Icon(AppIcons.chevron, color: context.inkSubtle),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _signIn(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final ok = await showSignInSheet(context);
    if (ok != true) return;
    // Offered, never done automatically: Groups sign-in must not turn backup on.
    if (!ref.read(backupPrefsProvider).enabled) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: const Text('Signed in. Also back up to Drive?'),
          // Flutter keeps a snackbar with an action on screen until dismissed
          // unless told otherwise; this is a passing offer, not a decision.
          persist: false,
          action: SnackBarAction(
            label: 'Set up',
            onPressed: () => navigator.push(
              AppRoute.page<void>(const BackupPage()),
            ),
          ),
        ));
    }
  }

  Future<void> _openSignedIn(BuildContext context) => AppSheet.show(
        context,
        scrollable: false,
        builder: (_) => const _SignedInSheet(),
      );
}

class _SignedInSheet extends ConsumerStatefulWidget {
  const _SignedInSheet();

  @override
  ConsumerState<_SignedInSheet> createState() => _SignedInSheetState();
}

class _SignedInSheetState extends ConsumerState<_SignedInSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _signOut() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Supabase only. Drive backup stays connected.
      await ref.read(accountRepoProvider)!.signOut();
      if (mounted) Navigator.pop(context);
    } on AccountException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await confirmDestructive(
      context,
      title: 'Delete account?',
      message: 'This removes your Groups account from the server. You will '
          'show as "Former member" in your groups and other members keep '
          'their balances. Your records, loans, projects and Drive backup on '
          'this device are not touched.',
      confirmLabel: 'Delete account',
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(accountRepoProvider)!.deleteAccount();
      if (mounted) Navigator.pop(context);
    } on AccountException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authSessionProvider).valueOrNull?.user;
    final backup = ref.watch(googleAuthProvider);
    final email = user?.email;
    // Two different Google accounts is allowed; show both rather than hide it.
    final backupDiffers = backup != null && backup.email != email;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Account',
                style: AppTextStyles.headline.copyWith(color: context.ink)),
            const SizedBox(height: AppSpacing.md),
            _Line(label: 'Groups', value: email ?? 'Signed in'),
            if (backup != null)
              _Line(
                  label: 'Drive backup',
                  value: backupDiffers
                      ? '${backup.email} (different account)'
                      : backup.email),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(_error!,
                  style: AppTextStyles.caption
                      .copyWith(color: context.palette.dangerContent)),
            ],
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton(
              onPressed: _busy ? null : _signOut,
              child: const Text('Sign out of Groups'),
            ),
            TextButton(
              onPressed: _busy ? null : _delete,
              child: Text('Delete account',
                  style: TextStyle(color: context.palette.dangerContent)),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text('Drive backup stays connected. Manage it under Backup.',
                textAlign: TextAlign.center,
                style:
                    AppTextStyles.caption.copyWith(color: context.inkMuted)),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.tight),
        child: Row(
          children: [
            SizedBox(
              width: _kLabelWidth,
              child: Text(label,
                  style:
                      AppTextStyles.caption.copyWith(color: context.inkMuted)),
            ),
            Expanded(
              child: Text(value,
                  style: AppTextStyles.body.copyWith(color: context.ink)),
            ),
          ],
        ),
      );
}

/// Fixed label column in the account sheet, so values line up.
const double _kLabelWidth = 104;
