import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../../../core/haptics.dart';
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
import '../data/accounts_repo.dart';
import 'sign_in_sheet.dart';

/// One row in the Accounts list: a remembered account, or the live session
/// before the store has caught up with it.
class _Entry {
  const _Entry({
    required this.userId,
    required this.name,
    required this.email,
    required this.active,
    required this.needsReauth,
  });
  final String userId;
  final String name;
  final String email;
  final bool active;
  final bool needsReauth;
}

/// The Accounts block in Settings: every account remembered on this device,
/// the active one ticked, tap another to switch, then "+ Add account".
/// Signed out with nothing remembered, it is the single "Sign in" row it
/// always was. Renders nothing when Supabase isn't configured.
class AccountTile extends ConsumerStatefulWidget {
  const AccountTile({super.key});

  @override
  ConsumerState<AccountTile> createState() => _AccountTileState();
}

class _AccountTileState extends ConsumerState<AccountTile> {
  /// The account a switch is in flight to; its row shows progress and every
  /// row ignores taps until it settles.
  String? _switching;

  List<_Entry> _entries(AccountsState s, User? user) {
    final out = [
      for (final a in s.accounts)
        _Entry(
          userId: a.userId,
          name: a.displayName.isEmpty ? a.email : a.displayName,
          email: a.email,
          active: a.userId == user?.id,
          needsReauth: a.needsReauth && a.userId != user?.id,
        ),
    ];
    if (user != null && !out.any((e) => e.userId == user.id)) {
      final email = user.email ?? '';
      out.insert(
        0,
        _Entry(
          userId: user.id,
          name: email.contains('@') ? email.split('@').first : 'Account',
          email: email,
          active: true,
          needsReauth: false,
        ),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(supabaseEnabledProvider)) return const SizedBox.shrink();
    final user = ref.watch(authSessionProvider).valueOrNull?.user;
    final remembered =
        ref.watch(rememberedAccountsProvider).valueOrNull ??
        AccountsState.empty;
    final entries = _entries(remembered, user);

    if (entries.isEmpty) {
      return _ActionRow(
        icon: AppIcons.personOff,
        title: 'Sign in',
        subtitle: 'Needed for Groups · optional',
        onTap: _signIn,
      );
    }

    final busy = _switching != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final e in entries) ...[
          _AccountRow(
            entry: e,
            switching: _switching == e.userId,
            onTap: busy
                ? null
                : () {
                    if (e.active) {
                      _openSignedIn();
                    } else if (e.needsReauth) {
                      _signIn();
                    } else {
                      _switchTo(e);
                    }
                  },
            onLongPress: busy || e.active ? null : () => _forget(e),
          ),
          Divider(
            height: 1,
            indent: AppIconSize.xl + AppSpacing.lg + AppSpacing.cozy,
            color: context.hairline,
          ),
        ],
        _ActionRow(
          icon: AppIcons.add,
          title: 'Add account',
          onTap: busy ? null : _signIn,
        ),
      ],
    );
  }

  Future<void> _switchTo(_Entry e) async {
    final repo = ref.read(accountsRepoProvider);
    if (repo == null) return;
    final messenger = ScaffoldMessenger.of(context);
    AppHaptics.selection();
    setState(() => _switching = e.userId);
    try {
      await repo.switchTo(e.userId);
      // TODO(island): IslandController "Switched to ${e.name}".
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Switched to ${e.name}')));
    } on AccountException catch (err) {
      AppHaptics.warning();
      // TODO(island): info state with the error text.
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(err.message)));
    } finally {
      if (mounted) setState(() => _switching = null);
    }
  }

  Future<void> _forget(_Entry e) async {
    final ok = await confirmDestructive(
      context,
      title: 'Remove ${e.email.isEmpty ? e.name : e.email}?',
      message:
          'This forgets the account on this device. Nothing is deleted '
          'on the server; you can sign in to it again at any time.',
      confirmLabel: 'Remove',
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(accountsRepoProvider)?.forget(e.userId);
    } on AccountException catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.message)));
    }
  }

  Future<void> _signIn() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final ok = await showSignInSheet(context);
    if (ok != true) return;
    // TODO(island): IslandController "Signed in · Groups unlocked".
    // Offered, never done automatically: Groups sign-in must not turn backup on.
    if (!ref.read(backupPrefsProvider).enabled) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Signed in. Also back up to Drive?'),
            // Flutter keeps a snackbar with an action on screen until dismissed
            // unless told otherwise; this is a passing offer, not a decision.
            persist: false,
            action: SnackBarAction(
              label: 'Set up',
              onPressed: () =>
                  navigator.push(AppRoute.page<void>(const BackupPage())),
            ),
          ),
        );
    }
  }

  Future<void> _openSignedIn() => AppSheet.show(
    context,
    scrollable: false,
    builder: (_) => const _SignedInSheet(),
  );
}

/// A remembered account: monogram, name, email (or "Sign in again"), and a
/// tick on the active one.
class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.entry,
    required this.switching,
    required this.onTap,
    required this.onLongPress,
  });
  final _Entry entry;
  final bool switching;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final detail = entry.needsReauth
        ? 'Sign in again'
        : (entry.email.isEmpty ? 'Signed in' : entry.email);
    return Semantics(
      button: true,
      selected: entry.active,
      label: [
        entry.name,
        if (entry.name != entry.email && entry.email.isNotEmpty) entry.email,
        if (entry.active) 'current account',
        if (entry.needsReauth) 'sign in again',
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpacing.tapTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.snug,
            ),
            child: Row(
              children: [
                _Monogram(name: entry.name),
                const SizedBox(width: AppSpacing.cozy),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.rowTitle.copyWith(
                          color: palette.label,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.rowDetail.copyWith(
                          color: entry.needsReauth
                              ? palette.negative
                              : palette.labelSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                if (switching)
                  const SizedBox.square(
                    dimension: AppIconSize.md,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else if (entry.active)
                  Icon(
                    AppIcons.check,
                    size: AppIconSize.md,
                    color: palette.label,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Neutral initials disc. Every person looks the same; initials identify.
class _Monogram extends StatelessWidget {
  const _Monogram({required this.name});
  final String name;

  static String initials(String name) {
    final parts = name
        .split(RegExp(r'[\s._@-]+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    final first = parts.first.characters.first;
    final second = parts.length > 1 ? parts[1].characters.first : '';
    return (first + second).toUpperCase();
  }

  @override
  Widget build(BuildContext context) => Container(
    width: AppIconSize.xl,
    height: AppIconSize.xl,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: context.palette.avatarFill,
      shape: BoxShape.circle,
    ),
    child: Text(
      initials(name),
      maxLines: 1,
      style: AppTextStyles.caption.copyWith(
        color: context.palette.label,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

/// "Sign in" (nothing remembered) and "+ Add account".
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpacing.tapTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.cozy,
        ),
        child: Row(
          children: [
            SizedBox(
              width: AppIconSize.xl,
              child: Icon(
                icon,
                size: AppIconSize.md,
                color: context.palette.label,
              ),
            ),
            const SizedBox(width: AppSpacing.cozy),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTextStyles.rowTitle.copyWith(
                      color: context.palette.label,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.rowDetail.copyWith(
                        color: context.palette.labelSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (subtitle != null)
              Icon(AppIcons.chevron, color: context.inkSubtle),
          ],
        ),
      ),
    ),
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
      // Supabase only. Drive backup stays connected. Signing out also
      // forgets this account on the device; other remembered accounts stay.
      final repo = ref.read(accountRepoProvider)!;
      final accounts = ref.read(accountsRepoProvider);
      if (accounts == null) {
        await repo.signOut();
      } else {
        await accounts.signOutCurrent(repo.signOut);
      }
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
      message:
          'This removes your Groups account from the server. You will '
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
      final repo = ref.read(accountRepoProvider)!;
      final accounts = ref.read(accountsRepoProvider);
      if (accounts == null) {
        await repo.deleteAccount();
      } else {
        // A deleted account can't be switched back to: forget it too.
        await accounts.signOutCurrent(repo.deleteAccount);
      }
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
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          0,
          AppSpacing.xl,
          AppSpacing.xxl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Account',
              style: AppTextStyles.headline.copyWith(color: context.ink),
            ),
            const SizedBox(height: AppSpacing.md),
            _Line(label: 'Groups', value: email ?? 'Signed in'),
            if (backup != null)
              _Line(
                label: 'Drive backup',
                value: backupDiffers
                    ? '${backup.email} (different account)'
                    : backup.email,
              ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _error!,
                style: AppTextStyles.caption.copyWith(
                  color: context.palette.negative,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton(
              onPressed: _busy ? null : _signOut,
              child: const Text('Sign out of Groups'),
            ),
            TextButton(
              onPressed: _busy ? null : _delete,
              child: Text(
                'Delete account',
                style: TextStyle(color: context.palette.negative),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Signing out removes this account from the list on this '
              'device. Drive backup stays connected; manage it under Backup.',
              textAlign: TextAlign.center,
              style: AppTextStyles.caption.copyWith(color: context.inkMuted),
            ),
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
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(color: context.inkMuted),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: AppTextStyles.body.copyWith(color: context.ink),
          ),
        ),
      ],
    ),
  );
}

/// Fixed label column in the account sheet, so values line up.
const double _kLabelWidth = 104;
