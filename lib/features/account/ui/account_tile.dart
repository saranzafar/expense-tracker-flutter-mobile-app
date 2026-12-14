import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/icon_badge.dart';
import '../../backup/data/google_auth.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/app_list_row.dart';
import '../../shared/family_drawer.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/monogram_avatar.dart' show monogramInitials;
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
      return AppListRow(
        leading: const _Tile(AppIcons.personOff),
        title: 'Sign in',
        detail: 'Needed for Groups · optional',
        showChevron: true,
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
          // The rows sit inside the Settings section card, which sees this
          // tile as one child, so the tile draws its own separators.
          const GroupedDivider(),
        ],
        AppListRow(
          leading: const _Tile(AppIcons.add),
          title: 'Add account',
          onTap: busy ? null : _signIn,
        ),
      ],
    );
  }

  Future<void> _switchTo(_Entry e) async {
    final repo = ref.read(accountsRepoProvider);
    if (repo == null) return;
    final island = ref.read(islandProvider.notifier);
    AppHaptics.selection();
    setState(() => _switching = e.userId);
    try {
      await repo.switchTo(e.userId);
      island.showSaved('Switched to ${e.name}');
    } on AccountException catch (err) {
      AppHaptics.warning();
      island.showError(AppIcons.error, err.message);
    } finally {
      if (mounted) setState(() => _switching = null);
    }
  }

  Future<void> _forget(_Entry e) async {
    final island = ref.read(islandProvider.notifier);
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
      island.showError(AppIcons.error, err.message);
    }
  }

  /// The drawer shows the island and makes the Drive backup offer itself.
  Future<void> _signIn() => showSignInSheet(context, offerBackup: true);

  Future<void> _openSignedIn() => showFamilyDrawer<void>(
    context,
    semanticsLabel: 'Account',
    steps: [
      FamilyDrawerStep(
        title: 'Account',
        builder: (context, c) => _SignedInBody(onDone: () => c.close()),
      ),
    ],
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
    return Semantics(
      selected: entry.active,
      child: AppListRow(
        leading: _Monogram(name: entry.name),
        title: entry.name,
        detail: entry.needsReauth
            ? 'Sign in again'
            : (entry.email.isEmpty ? 'Signed in' : entry.email),
        // The words say it too; colour is never the only signal.
        detailColor: entry.needsReauth ? palette.negative : null,
        trailing: switching
            ? const SizedBox.square(
                dimension: AppIconSize.md,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : entry.active
            ? Icon(AppIcons.check, size: AppIconSize.md, color: palette.label)
            : null,
        onTap: onTap,
        onLongPress: onLongPress,
        semanticLabel: [
          entry.name,
          if (entry.name != entry.email && entry.email.isNotEmpty) entry.email,
          if (entry.active) 'current account',
          if (entry.needsReauth) 'sign in again',
        ].join(', '),
      ),
    );
  }
}

/// Neutral initials disc. Every person looks the same; initials identify.
///
/// Not `MonogramAvatar`: that one always carries a (hidden) selection check,
/// and here the active account's tick is the row's trailing icon.
class _Monogram extends StatelessWidget {
  const _Monogram({required this.name});
  final String name;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: AppIconSize.xl,
      height: AppIconSize.xl,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.palette.avatarFill,
        shape: BoxShape.circle,
      ),
      child: Text(
        monogramInitials(name),
        maxLines: 1,
        style: AppTextStyles.caption.copyWith(
          color: context.palette.label,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

/// The neutral leading tile of the "Sign in" and "Add account" rows.
class _Tile extends StatelessWidget {
  const _Tile(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IconBadge(icon, size: AppIconSize.xl, iconSize: AppIconSize.sm),
  );
}

/// The signed-in account: who Groups and Drive backup are signed in as, then
/// sign out and delete.
class _SignedInBody extends ConsumerStatefulWidget {
  const _SignedInBody({required this.onDone});
  final VoidCallback onDone;

  @override
  ConsumerState<_SignedInBody> createState() => _SignedInBodyState();
}

class _SignedInBodyState extends ConsumerState<_SignedInBody> {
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
      if (mounted) widget.onDone();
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
      if (mounted) widget.onDone();
    } on AccountException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final user = ref.watch(authSessionProvider).valueOrNull?.user;
    final backup = ref.watch(googleAuthProvider);
    final email = user?.email;
    // Two different Google accounts is allowed; show both rather than hide it.
    final backupDiffers = backup != null && backup.email != email;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GroupedSection(
          margin: EdgeInsets.zero,
          dividerIndent: AppSpacing.md,
          children: [
            AppListRow(title: 'Groups', detail: email ?? 'Signed in'),
            if (backup != null)
              AppListRow(
                title: 'Drive backup',
                detail: backupDiffers
                    ? '${backup.email} (different account)'
                    : backup.email,
              ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              style: AppTextStyles.caption.copyWith(color: p.negative),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        OutlinedButton(
          onPressed: _busy ? null : _signOut,
          child: const Text('Sign out of Groups'),
        ),
        const SizedBox(height: AppSpacing.xs),
        TextButton(
          onPressed: _busy ? null : _delete,
          style: TextButton.styleFrom(
            foregroundColor: p.negative,
            minimumSize: const Size.fromHeight(AppSpacing.tapTarget),
          ),
          child: const Text('Delete account'),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Signing out removes this account from the list on this '
          'device. Drive backup stays connected; manage it under Backup.',
          textAlign: TextAlign.center,
          style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
        ),
      ],
    );
  }
}
