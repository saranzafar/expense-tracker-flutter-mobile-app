import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../data/providers.dart';
import '../../../data/screen_common.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/app_list_row.dart';
import '../../shared/app_sheet.dart';
import '../../shared/category_glyph.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/monogram_avatar.dart';
import '../data/backup_local.dart';
import '../data/backup_prefs.dart';
import '../data/backup_repo.dart';
import '../data/drive_client.dart';
import '../data/google_auth.dart';

/// Backup: Google Drive (connect, status, automatic settings, manual back up
/// and restore) and a portable file (export, share, import). Drive is opt-in
/// and nothing here talks to Google until the user taps (CLAUDE.md § Backup).
/// The file section needs no account at all.
///
/// The display name used to be edited here; it now lives on the Settings
/// profile card, which is where people look for it.
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  bool _busy = false;

  IslandController get _island => ref.read(islandProvider.notifier);

  @override
  Widget build(BuildContext context) {
    final account = ref.watch(googleAuthProvider);
    final status = ref.watch(driveStatusProvider);
    final prefs = ref.watch(backupPrefsProvider);
    const gap = SizedBox(height: AppSpacing.xxl);

    return LargeTitleScaffold(
      title: 'Backup',
      backLabel: 'Settings',
      bottomPadding: AppSpacing.xxxl,
      slivers: [
        SliverList.list(children: [
          // The first section here opens with a header label, which would
          // otherwise sit tight under the large title; Settings opens with a
          // card and reads further down.
          const SizedBox(height: AppSpacing.md),
          _AccountSection(
            account: account,
            status: status,
            busy: _busy,
            onConnect: _onConnect,
            onSignOut: _onSignOut,
          ),
          if (account != null) ...[
            gap,
            _StatusSection(
              prefs: prefs,
              busy: _busy,
              onRestore: _onRestoreManual,
            ),
            gap,
            _AutomaticSection(prefs: prefs),
            gap,
            _Actions(
              busy: _busy,
              onBackup: _onBackup,
              onRestore: _onRestoreManual,
            ),
          ],
          gap,
          _FileSection(
            busy: _busy,
            onExport: _onExport,
            onShare: _onShare,
            onImport: _onImport,
          ),
          gap,
          const _AboutSection(),
        ]),
      ],
    );
  }

  Future<void> _onConnect() async {
    setState(() => _busy = true);
    try {
      // One tap. With the account already remembered (signed in with Google, or
      // reconnecting) this is Google's consent only; otherwise it asks which
      // account first. Drive is only on once it succeeds, so a cancel changes
      // nothing and the app stays offline-first.
      final GoogleLink? link;
      try {
        link = await ref.read(googleAuthProvider.notifier).connect();
      } on GoogleSignInFailure catch (e) {
        // Usually a configuration problem worth reading in full: a dialog,
        // not a passing island message.
        if (mounted) await _showError('Couldn’t connect Google Drive', e.message);
        return;
      }
      if (link == null) return;
      _island.showSaved('Google Drive connected', subtitle: link.email);
      // After successful sign-in, see if there's a backup AND local DB is
      // empty → offer restore.
      await _maybeOfferRestore();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _maybeOfferRestore() async {
    final prefs = ref.read(backupPrefsProvider);
    if (prefs.pendingRestoreChecked) return;
    final db = ref.read(databaseProvider);
    final isEmpty = await db.isEmpty();
    if (!isEmpty) {
      await ref.read(backupPrefsProvider.notifier).markPendingRestoreChecked();
      return;
    }
    final info = await ref.read(backupRepoProvider).findLatest();
    if (!mounted) return;
    if (info == null) {
      await ref.read(backupPrefsProvider.notifier).markPendingRestoreChecked();
      return;
    }
    final restore = await _showRestoreSheet(info);
    await ref.read(backupPrefsProvider.notifier).markPendingRestoreChecked();
    if (restore == _RestorePick.latest && mounted) {
      await _runRestore();
    }
  }

  Future<void> _onSignOut() async {
    setState(() => _busy = true);
    try {
      await ref.read(googleAuthProvider.notifier).disconnect();
      _island.showWarning(AppIcons.cloudOff, 'Google Drive disconnected');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onBackup() async {
    setState(() => _busy = true);
    try {
      final r = await ref.read(backupRepoProvider).backupNow();
      if (!mounted) return;
      if (r.outcome == BackupOutcome.success) {
        AppHaptics.success();
        _island.showSaved('Backed up', subtitle: 'Google Drive');
      } else {
        _island.showError(AppIcons.errorOutline, _backupMessage(r));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onRestoreManual() async {
    final all = await ref.read(backupRepoProvider).findAll();
    if (!mounted) return;
    final info = all?.best;
    if (all == null || info == null) {
      _island.showWarning(AppIcons.cloudOff, 'No backup found in your Drive');
      return;
    }
    final pick = await _showRestoreSheet(info, previous: all.previous);
    if (pick == _RestorePick.latest) await _runRestore();
    if (pick == _RestorePick.previous) await _runRestore(previous: true);
  }

  Future<void> _runRestore({bool previous = false}) async {
    setState(() => _busy = true);
    try {
      final r = await ref
          .read(backupRepoProvider)
          .restoreFromDrive(previous: previous);
      if (!mounted) return;
      _showRestoreResult(r, from: 'Google Drive');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showRestoreResult(RestoreResult r, {required String from}) {
    if (r.outcome == RestoreOutcome.success) {
      AppHaptics.success();
      _island.showSaved('Restored', subtitle: 'From $from');
    } else if (r.outcome == RestoreOutcome.readerTooOld ||
        r.outcome == RestoreOutcome.invalidFile) {
      // Worth reading in full, and nothing changed: a dialog, not a toast.
      _showError('Nothing was changed', _restoreMessage(r));
    } else {
      _island.showError(AppIcons.errorOutline, _restoreMessage(r));
    }
  }

  // ── Backup file: export, share, import ────────────────────────────────────

  Future<void> _onExport() async {
    setState(() => _busy = true);
    try {
      final now = ref.read(clockProvider)();
      final bytes = await ref.read(backupRepoProvider).exportBytes();
      final saved = await saveExportToDevice(bytes, exportFileName(now));
      if (!mounted || saved == null) return;
      AppHaptics.success();
      _island.showSaved('Backup file saved');
    } catch (e) {
      if (mounted) {
        await _showError('Couldn’t save the file', 'Try again, or use Share.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onShare() async {
    setState(() => _busy = true);
    try {
      final now = ref.read(clockProvider)();
      final bytes = await ref.read(backupRepoProvider).exportBytes();
      await shareExport(bytes, exportFileName(now));
    } catch (e) {
      if (mounted) await _showError('Couldn’t share the file', 'Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onImport() async {
    setState(() => _busy = true);
    try {
      final bytes = await pickBackupFile();
      if (!mounted || bytes == null) return;
      final ok = await confirmDestructive(
        context,
        title: 'Replace the data on this phone?',
        message: 'Everything here is replaced by what is in the file. A copy '
            'of the current data is kept first.',
        confirmLabel: 'Restore',
      );
      if (!ok || !mounted) return;
      final r = await ref.read(backupRepoProvider).importBytes(bytes);
      if (!mounted) return;
      _showRestoreResult(r, from: 'file');
    } catch (e) {
      if (mounted) await _showError('Couldn’t open the file', 'Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showError(String title, String message) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );

  Future<_RestorePick?> _showRestoreSheet(
    RemoteBackupInfo info, {
    RemoteBackupInfo? previous,
  }) {
    return AppSheet.show<_RestorePick>(
      context,
      scrollable: true,
      builder: (ctx) => _RestoreSheet(info: info, previous: previous),
    );
  }

  String _backupMessage(BackupResult r) {
    switch (r.outcome) {
      case BackupOutcome.success:
        return 'Backed up';
      case BackupOutcome.notSignedIn:
        return 'Connect Google Drive first';
      case BackupOutcome.networkError:
        return 'No internet. Backup paused';
      case BackupOutcome.alreadyRunning:
        return 'Backup already in progress';
      case BackupOutcome.quotaExceeded:
        return 'Drive storage full';
      case BackupOutcome.remoteNewer:
        return 'Cloud has newer data. Restore instead';
      case BackupOutcome.unknownError:
        return 'Backup failed. ${r.message ?? ''}'.trim();
    }
  }

  String _restoreMessage(RestoreResult r) {
    switch (r.outcome) {
      case RestoreOutcome.success:
        return 'Restored';
      case RestoreOutcome.notSignedIn:
        return 'Connect Google Drive first';
      case RestoreOutcome.notFound:
        return 'No backup found in your Drive';
      case RestoreOutcome.readerTooOld:
      case RestoreOutcome.invalidFile:
        return r.message ?? 'This file could not be used';
      case RestoreOutcome.networkError:
        return 'No internet';
      case RestoreOutcome.unknownError:
        return 'Restore failed. ${r.message ?? ''}'.trim();
    }
  }
}

// ── Sections ────────────────────────────────────────────────────────────────

class _AccountSection extends StatelessWidget {
  const _AccountSection({
    required this.account,
    required this.status,
    required this.busy,
    required this.onConnect,
    required this.onSignOut,
  });
  final GoogleLink? account;
  final DriveStatus status;
  final bool busy;
  final VoidCallback onConnect;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final a = account;
    if (a == null || status == DriveStatus.needsReconnect) {
      // Never connected, or connected before and Google no longer vouches for
      // it (access revoked, or a pre-2.1 backup that never stored the account).
      // Either way one tap, never a launch prompt.
      final reconnect = status == DriveStatus.needsReconnect;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GroupedSection(
            header: 'Google Drive',
            children: [
              AppListRow(
                leading: CategoryGlyph(
                  icon: reconnect ? AppIcons.syncProblem : AppIcons.cloudOff,
                ),
                title: reconnect ? 'Reconnect Google Drive' : 'Not connected',
                detail: reconnect
                    ? (a?.email ?? 'Google needs you to confirm access again')
                    : 'Back up privately to your own Drive',
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: FilledButton(
              onPressed: busy ? null : onConnect,
              child: Text(reconnect ? 'Reconnect' : 'Connect Google Drive'),
            ),
          ),
        ],
      );
    }
    final name = a.displayName ?? 'Google account';
    return GroupedSection(
      header: 'Google Drive',
      children: [
        AppListRow(
          leading: MonogramAvatar(name: name, semanticLabel: ''),
          title: 'Connected as',
          detail: a.email,
          trailing: TextButton(
            onPressed: busy ? null : onSignOut,
            child: Text('Disconnect',
                style: AppTextStyles.button.copyWith(color: p.label)),
          ),
        ),
      ],
    );
  }
}

/// The backup file: works with no account and no network.
class _FileSection extends StatelessWidget {
  const _FileSection({
    required this.busy,
    required this.onExport,
    required this.onShare,
    required this.onImport,
  });
  final bool busy;
  final VoidCallback onExport;
  final VoidCallback onShare;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    return GroupedSection(
      header: 'Backup file',
      footer: 'One file with everything in it. It opens in any version of the '
          'app, so it is the way to move to another phone or keep a copy of '
          'your own.',
      children: [
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.fileExport),
          title: 'Export to a file',
          detail: 'Save it to this phone or a folder you pick',
          showChevron: true,
          onTap: busy ? null : onExport,
        ),
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.share),
          title: 'Share backup',
          detail: 'Send it to Drive, email or a chat',
          showChevron: true,
          onTap: busy ? null : onShare,
        ),
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.fileImport),
          title: 'Restore from a file',
          detail: 'A backup file from any version',
          showChevron: true,
          onTap: busy ? null : onImport,
        ),
      ],
    );
  }
}

class _StatusSection extends StatelessWidget {
  const _StatusSection({
    required this.prefs,
    required this.busy,
    required this.onRestore,
  });
  final BackupPrefs prefs;
  final bool busy;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final last = prefs.lastBackupAt;
    final title = busy
        ? 'Working…'
        : last == null
            ? 'Never backed up yet'
            : 'Last backup ${_relativeTime(last)}';
    final icon = busy
        ? AppIcons.cloudSync
        : last == null
            ? AppIcons.cloudOff
            : AppIcons.cloudDone;
    // Conflict (cloud newer) takes priority over a generic failure message.
    final conflict = !busy && prefs.remoteNewer;
    final failed = !busy && !conflict && prefs.lastError != null;

    return GroupedSection(
      header: 'Status',
      footer: failed ? prefs.lastError : null,
      children: [
        AppListRow(
          leading: XSwitcher(
            duration: AppMotion.fast,
            child: CategoryGlyph(key: ValueKey(icon.codePoint), icon: icon),
          ),
          title: title,
          detail: failed ? 'The last automatic backup failed' : null,
          detailColor: failed ? p.negative : null,
        ),
        if (conflict)
          AppListRow(
            leading: const CategoryGlyph(icon: AppIcons.cloudDownload),
            title: 'Drive has newer data',
            detail: 'Auto-backup is paused. Restore to sync up.',
            showChevron: true,
            onTap: onRestore,
          ),
      ],
    );
  }
}

String _relativeTime(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  if (d.inDays < 30) return '${d.inDays}d ago';
  return '${(d.inDays / 30).floor()}mo ago';
}

class _AutomaticSection extends ConsumerWidget {
  const _AutomaticSection({required this.prefs});
  final BackupPrefs prefs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(backupPrefsProvider.notifier);
    return GroupedSection(
      header: 'Automatic',
      children: [
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.cloudSync),
          title: 'Auto-backup',
          detail: 'Once a day on app launch',
          trailing: Switch(
            value: prefs.enabled,
            onChanged: (v) {
              AppHaptics.selection();
              notifier.setEnabled(v);
            },
          ),
          onTap: () {
            AppHaptics.selection();
            notifier.setEnabled(!prefs.enabled);
          },
        ),
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.sync),
          title: 'Wi-Fi only',
          detail: 'Skip auto-backup on mobile data',
          trailing: Switch(
            value: prefs.wifiOnly,
            onChanged: prefs.enabled
                ? (v) {
                    AppHaptics.selection();
                    notifier.setWifiOnly(v);
                  }
                : null,
          ),
          onTap: prefs.enabled
              ? () {
                  AppHaptics.selection();
                  notifier.setWifiOnly(!prefs.wifiOnly);
                }
              : null,
        ),
      ],
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.busy,
    required this.onBackup,
    required this.onRestore,
  });
  final bool busy;
  final VoidCallback onBackup;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Row(
        children: [
          Expanded(
            child: FilledButton(
              onPressed: busy ? null : onBackup,
              child: busy
                  ? SizedBox.square(
                      dimension: AppSpacing.lg,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: p.labelTertiary))
                  : const Text('Back up now'),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: OutlinedButton(
              onPressed: busy ? null : onRestore,
              child: const Text('Restore'),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutSection extends StatelessWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context) {
    return GroupedSection(
      header: 'About backup',
      footer: 'Backups go to a private app folder in your Google Drive. Only '
          'this app can read them. They don’t appear in Drive and don’t '
          'count toward visible storage.',
      children: [
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.lockOutline),
          title: 'How the app folder works',
          detail: 'developers.google.com',
          trailing: Icon(AppIcons.openExternal,
              size: AppIconSize.sm, color: context.palette.labelTertiary),
          onTap: () => launchUrl(
              Uri.parse('https://developers.google.com/drive/api/guides/appdata'),
              mode: LaunchMode.externalApplication),
        ),
      ],
    );
  }
}

/// What the restore sheet resolved to: the newest copy, or the one before it.
enum _RestorePick { latest, previous }

class _RestoreSheet extends StatelessWidget {
  const _RestoreSheet({required this.info, this.previous});
  final RemoteBackupInfo info;
  final RemoteBackupInfo? previous;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final meta = info.metadata;
    final when = meta != null
        ? '${_relativeTime(meta.createdAt)} · ${meta.recordCount} records · v${meta.appVersion}'
        : _relativeTime(info.modifiedAt);    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: CategoryGlyph(icon: AppIcons.cloudDone, size: _kSheetGlyph),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('We found a backup',
                style: AppTextStyles.title.copyWith(color: p.label)),
            const SizedBox(height: AppSpacing.tight),
            Text(when,
                style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary)),
            const SizedBox(height: AppSpacing.xxs),
            Text('${(info.sizeBytes / 1024).toStringAsFixed(1)} KB',
                style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary)),
            const SizedBox(height: AppSpacing.xl),
            Text(
              'Restoring replaces the data currently on this device.',
              style: AppTextStyles.body.copyWith(color: p.label),
            ),
            const SizedBox(height: AppSpacing.xl),
            FilledButton(
              onPressed: () => Navigator.pop(context, _RestorePick.latest),
              child: const Text('Restore'),
            ),
            if (previous != null) ...[
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton(
                onPressed: () =>
                    Navigator.pop(context, _RestorePick.previous),
                child: Text(
                    'Use the previous one · ${_relativeTime(previous!.madeAt)}'),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Not now'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The restore sheet's lead glyph, a step up from a row tile.
const double _kSheetGlyph = 48;
