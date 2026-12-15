import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/sliding_segment.dart';
import '../../../data/dev_seed.dart';
import '../../../data/onboarding_repo.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../about/ui/about_page.dart';
import '../../account/data/account_providers.dart';
import '../../account/data/account_repo.dart';
import '../../account/ui/account_tile.dart';
import '../../backup/data/backup_prefs.dart';
import '../../backup/data/google_auth.dart';
import '../../backup/ui/backup_page.dart';
import '../../groups/data/group_providers.dart';
import '../../cat/ui/cat_settings_section.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/family_drawer.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/monogram_avatar.dart';
import '../../notifications/ui/reminders_section.dart';
import '../../diagnostics/data/diagnostics_prefs.dart';
import '../../../data/recycle_bin.dart';
import 'categories_page.dart';
import 'features_section.dart';
import 'recycle_bin_page.dart';

/// Settings, pushed from the avatar on Home's header.
///
/// An inset grouped list (brief §6): profile card, Appearance (theme inline),
/// Money, Accounts, Backup, About, then Sign out / Delete account on their
/// own. Developer tools exist only in debug builds.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  static const _gap = SizedBox(height: AppSpacing.xxl);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsOn = ref.watch(supabaseEnabledProvider);
    final signedIn = groupsOn && ref.watch(isSignedInProvider);

    return LargeTitleScaffold(
      title: 'Settings',
      backLabel: 'Home',
      bottomPadding: AppSpacing.xxxl,
      slivers: [
        SliverList.list(
          children: [
            const _ProfileCard(),
            _gap,
            const _AppearanceSection(),
            _gap,
            const CatCompanionSection(),
            _gap,
            const _MoneySection(),
            _gap,
            const RemindersSection(),
            _gap,
            const FeaturesSection(),
            if (groupsOn) ...[
              _gap,
              // The account feature owns the rows (remembered accounts, switch,
              // "+ Add account"); Settings only frames them.
              const GroupedSection(
                header: 'Accounts',
                dividerIndent: 0,
                children: [AccountTile()],
              ),
            ],
            _gap,
            const _BackupSection(),
            _gap,
            const _AboutSection(),
            if (signedIn) ...[_gap, const _SessionSection()],
            if (kDebugMode) ...[_gap, const _DeveloperSection()],
          ],
        ),
      ],
    );
  }
}

// ── Profile ─────────────────────────────────────────────────────────────────

/// Monogram, name (tap to edit), the account email, and one status line:
/// whether Groups is synced and when Backup last ran.
class _ProfileCard extends ConsumerWidget {
  const _ProfileCard();

  Future<void> _editName(BuildContext context, WidgetRef ref) async {
    final name = await promptForText(
      context,
      title: 'Your name',
      initial: ref.read(displayNameProvider),
      hint: 'Shown on Home and to your groups',
    );
    if (name == null) return;
    await ref.read(displayNameProvider.notifier).set(name.trim());
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final name = ref.watch(displayNameProvider);
    final groupsOn = ref.watch(supabaseEnabledProvider);
    final user = groupsOn
        ? ref.watch(authSessionProvider).valueOrNull?.user
        : null;
    final google = ref.watch(googleAuthProvider);
    final prefs = ref.watch(backupPrefsProvider);
    final pending = user == null
        ? 0
        : ref.watch(myPendingOpsCountProvider).valueOrNull ?? 0;

    final email = user?.email ?? google?.email;
    final provider = user?.appMetadata['provider'] as String?;
    final emailLine = [
      if (email != null && email.isNotEmpty) email,
      if (provider == 'google') 'Google',
    ].join(' · ');

    final status = [
      if (user != null)
        pending > 0
            ? '$pending ${pending == 1 ? 'change' : 'changes'} waiting to sync'
            : '✓ Groups synced',
      _backupStatus(prefs, connected: google != null),
    ].join(' · ');

    final shownName = name.isEmpty ? 'Add your name' : name;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Semantics(
        button: true,
        label: name.isEmpty ? 'Add your name' : 'Edit name, $name',
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => _editName(context, ref),
            borderRadius: BorderRadius.circular(kGroupedRadius),
            child: Ink(
              decoration: groupedCardDecoration(p),
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Row(
                children: [
                  MonogramAvatar(
                    name: name.isEmpty ? (email ?? '?') : name,
                    size: _kProfileAvatar,
                    semanticLabel: '',
                  ),
                  const SizedBox(width: AppSpacing.cozy),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                shownName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.title.copyWith(
                                  color: name.isEmpty
                                      ? p.labelSecondary
                                      : p.label,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.tight),
                            Icon(
                              AppIcons.edit,
                              size: AppIconSize.xs,
                              color: p.labelSecondary,
                            ),
                          ],
                        ),
                        if (emailLine.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            emailLine,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.rowDetail.copyWith(
                              color: p.labelSecondary,
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.caption.copyWith(
                            color: p.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The profile monogram is larger than a row's 32dp avatar.
const double _kProfileAvatar = 56;

String _backupStatus(BackupPrefs prefs, {required bool connected}) {
  if (!prefs.enabled) return 'Backup off';
  // On, but Drive is not linked on this phone: Home shows the Reconnect card,
  // so say the same thing here instead of "off".
  if (!connected) return 'Backup paused';
  final last = prefs.lastBackupAt;
  return last == null ? 'Not backed up yet' : 'Backup ${_relative(last)}';
}

String _relative(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes}m ago';
  if (d.inHours < 24) return '${d.inHours}h ago';
  if (d.inDays < 30) return '${d.inDays}d ago';
  return '${(d.inDays / 30).floor()}mo ago';
}

// ── Appearance ──────────────────────────────────────────────────────────────

class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);
    final hidden = ref.watch(balanceHiddenProvider);
    final p = context.palette;
    return GroupedSection(
      header: 'Appearance',
      children: [
        const _ThemeRow(),
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.money),
          title: 'Currency',
          trailing: Text(
            currency.code,
            style: AppTextStyles.rowTitle.copyWith(
              color: p.labelSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          showChevron: true,
          onTap: () => _openCurrencySheet(context, ref, currency),
        ),
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.hidden),
          title: 'Hide amounts',
          detail: 'Mask balances and totals',
          trailing: Switch(
            value: hidden,
            onChanged: (v) {
              AppHaptics.selection();
              ref.read(balanceHiddenProvider.notifier).set(v);
            },
          ),
          onTap: () {
            AppHaptics.selection();
            ref.read(balanceHiddenProvider.notifier).set(!hidden);
          },
        ),
      ],
    );
  }
}

/// Theme picked inline: Light · Dark · Auto. No sheet for a three-way choice.
class _ThemeRow extends ConsumerWidget {
  const _ThemeRow();

  static const _options = [
    SegmentOption(ThemeMode.light, 'Light'),
    SegmentOption(ThemeMode.dark, 'Dark'),
    SegmentOption(ThemeMode.system, 'Auto'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final mode = ref.watch(themeModeProvider);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppListRow.minHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          children: [
            const CategoryGlyph(icon: AppIcons.brightness6),
            const SizedBox(width: AppSpacing.snug),
            Text(
              'Theme',
              style: AppTextStyles.rowTitle.copyWith(color: p.label),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: _kThemeSegmentWidth,
                  ),
                  child: SlidingSegment<ThemeMode>(
                    options: _options,
                    selected: mode,
                    onChanged: (m) =>
                        ref.read(themeModeProvider.notifier).set(m),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Wide enough for "Light · Dark · Auto" at 1.3× text without crowding the
/// row title.
const double _kThemeSegmentWidth = 210;

Future<void> _openCurrencySheet(
  BuildContext context,
  WidgetRef ref,
  CurrencyOption current,
) async {
  await showFamilyDrawer<void>(
    context,
    semanticsLabel: 'Currency',
    steps: [
      FamilyDrawerStep<void>(
        title: 'Currency',
        // The drawer scrolls its body and keeps it above the gesture bar, so
        // the list needs no height cap of its own.
        builder: (ctx, drawer) {
          final p = ctx.palette;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Display only. Your records stay the same.',
                style: AppTextStyles.rowDetail.copyWith(
                  color: p.labelSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              for (var n = 0; n < kCurrencies.length; n++) ...[
                if (n > 0) const GroupedDivider(),
                _currencyRow(ctx, ref, drawer, kCurrencies[n], current),
              ],
            ],
          );
        },
      ),
    ],
  );
}

Widget _currencyRow(
  BuildContext ctx,
  WidgetRef ref,
  FamilyDrawerController<void> drawer,
  CurrencyOption c,
  CurrencyOption current,
) {
  final selected = c.code == current.code;
  return AppListRow(
    leading: _SymbolTile(c.symbol),
    title: c.code,
    detail: c.name,
    trailing: selected
        ? Icon(AppIcons.check, size: AppIconSize.md, color: ctx.palette.label)
        : null,
    semanticLabel: [
      '${c.code}, ${c.name}',
      if (selected) 'selected',
    ].join(', '),
    onTap: () async {
      AppHaptics.selection();
      await ref.read(currencyProvider.notifier).set(c.code);
      drawer.close();
    },
  );
}

/// The currency symbol on the neutral glyph tile, in place of a flag emoji
/// (no emoji as icons).
class _SymbolTile extends StatelessWidget {
  const _SymbolTile(this.symbol);
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: CategoryGlyph.defaultSize,
      height: CategoryGlyph.defaultSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(AppRadii.chip),
      ),
      child: Text(
        symbol,
        maxLines: 1,
        overflow: TextOverflow.clip,
        textScaler: TextScaler.noScaling,
        style: AppTextStyles.caption.copyWith(
          color: p.label,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// ── Money ───────────────────────────────────────────────────────────────────

class _MoneySection extends ConsumerWidget {
  const _MoneySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(
      categoriesProvider.select((c) => c.valueOrNull?.length ?? 0),
    );
    final binCount = ref.watch(trashCountProvider).valueOrNull ?? 0;
    return GroupedSection(
      header: 'Money',
      children: [
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.category),
          title: 'Categories',
          detail: count == 0
              ? 'Add your first category'
              : '$count ${count == 1 ? 'category' : 'categories'}',
          showChevron: true,
          onTap: () => AppRoute.push<void>(context, const CategoriesPage()),
        ),
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.delete),
          title: 'Recycle bin',
          detail: binCount == 0
              ? 'Deleted items wait here for 30 days'
              : '$binCount ${binCount == 1 ? 'item' : 'items'} · kept 30 days',
          showChevron: true,
          onTap: () => AppRoute.push<void>(context, const RecycleBinPage()),
        ),
      ],
    );
  }
}

// ── Backup ──────────────────────────────────────────────────────────────────

/// One row: the switch turns auto-backup on and off once Drive is connected;
/// before that, it (and the row) open the Backup page to connect.
class _BackupSection extends ConsumerWidget {
  const _BackupSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final google = ref.watch(googleAuthProvider);
    final prefs = ref.watch(backupPrefsProvider);
    final status = ref.watch(driveStatusProvider);
    final connected = google != null && status == DriveStatus.connected;
    final on = connected && prefs.enabled;
    final last = prefs.lastBackupAt;

    void open() => AppRoute.push<void>(context, const BackupPage());

    final detail = status == DriveStatus.needsReconnect
        ? 'Google Drive · reconnect needed'
        : !connected
        ? 'Google Drive · not connected'
        : !prefs.enabled
        ? 'Auto-backup off'
        : last == null
        ? 'Not backed up yet'
        : 'Last backup ${_relative(last)}';

    return GroupedSection(
      header: 'Backup',
      children: [
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.cloud),
          title: 'Google Drive backup',
          detail: detail,
          trailing: Switch(
            value: on,
            onChanged: (v) {
              if (!connected) return open();
              AppHaptics.selection();
              ref.read(backupPrefsProvider.notifier).setEnabled(v);
            },
          ),
          onTap: open,
        ),
      ],
    );
  }
}

// ── About ───────────────────────────────────────────────────────────────────

class _AboutSection extends ConsumerWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final version = ref
        .watch(appVersionProvider)
        .maybeWhen(data: (v) => 'v$v', orElse: () => '…');
    final reports = ref.watch(errorReportsProvider);
    return GroupedSection(
      header: 'About',
      footer:
          'Errors and warnings, with the app version and phone model. No amounts, names or emails. Deleted from this phone once sent, or after 7 days.',
      children: [
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.infoOutline),
          title: 'Send error reports',
          trailing: Switch(
            value: reports,
            onChanged: (v) {
              AppHaptics.selection();
              ref.read(errorReportsProvider.notifier).set(v);
            },
          ),
          onTap: () {
            AppHaptics.selection();
            ref.read(errorReportsProvider.notifier).set(!reports);
          },
        ),
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.infoOutline),
          title: 'About Xpense',
          detail: 'Author, links and source code',
          showChevron: true,
          onTap: () => AppRoute.push<void>(context, const AboutPage()),
        ),
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.code),
          title: 'Version',
          trailing: Text(
            version,
            style: AppTextStyles.rowTitle.copyWith(
              color: p.labelSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Sign out / Delete account ───────────────────────────────────────────────

/// Its own section, last before developer tools, so neither action sits
/// next to an everyday control. Signing out only touches Groups: Drive
/// backup and every local record stay.
class _SessionSection extends ConsumerStatefulWidget {
  const _SessionSection();

  @override
  ConsumerState<_SessionSection> createState() => _SessionSectionState();
}

class _SessionSectionState extends ConsumerState<_SessionSection> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() body, String done) async {
    final island = ref.read(islandProvider.notifier);
    setState(() => _busy = true);
    try {
      await body();
      AppHaptics.success();
      island.showNeutral(AppIcons.personOff, done);
    } on AccountException catch (e) {
      AppHaptics.warning();
      if (mounted) {
        // An error that needs reading stays a dialog (brief §4).
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Something went wrong'),
            content: Text(e.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Supabase only; Drive backup stays connected. Signing out also forgets
  /// this account on the device; other remembered accounts stay.
  Future<void> _signOut() => _run(() async {
    final repo = ref.read(accountRepoProvider)!;
    final accounts = ref.read(accountsRepoProvider);
    if (accounts == null) {
      await repo.signOut();
    } else {
      await accounts.signOutCurrent(repo.signOut);
    }
  }, 'Signed out of Groups');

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
    await _run(() async {
      final repo = ref.read(accountRepoProvider)!;
      final accounts = ref.read(accountsRepoProvider);
      if (accounts == null) {
        await repo.deleteAccount();
      } else {
        // A deleted account can't be switched back to: forget it too.
        await accounts.signOutCurrent(repo.deleteAccount);
      }
    }, 'Account deleted');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return GroupedSection(
      footer:
          'Signing out keeps your records and Drive backup on this '
          'device.',
      dividerIndent: AppSpacing.lg,
      children: [
        _TextActionRow(
          label: 'Sign out',
          color: p.label,
          onTap: _busy ? null : _signOut,
        ),
        _TextActionRow(
          label: 'Delete account',
          color: p.negative,
          onTap: _busy ? null : _delete,
        ),
      ],
    );
  }
}

class _TextActionRow extends StatelessWidget {
  const _TextActionRow({
    required this.label,
    required this.color,
    required this.onTap,
  });
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppListRow.minHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                label,
                style: AppTextStyles.rowTitle.copyWith(
                  color: onTap == null ? p.labelTertiary : color,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Developer (debug builds only) ───────────────────────────────────────────

class _DeveloperSection extends ConsumerWidget {
  const _DeveloperSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GroupedSection(
      header: 'Developer',
      footer: 'Debug builds only.',
      children: [
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.science),
          title: 'Load demo data',
          detail: '~6 months of records, loans and projects',
          onTap: () => _loadDemoData(context, ref),
        ),
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.deleteSweep),
          title: 'Clear all data',
          detail: 'Every record, loan, project and category',
          onTap: () => _clearAllData(context, ref),
        ),
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.refresh),
          title: 'Reset onboarding',
          detail: 'Show the intro again next launch',
          onTap: () async {
            await ref.read(onboardingRepoProvider).reset();
            ref.invalidate(onboardingSeenProvider);
            ref
                .read(islandProvider.notifier)
                .showInfo(AppIcons.refresh, 'Onboarding reset');
          },
        ),
      ],
    );
  }
}

/// Replaces everything in the database with the demo set from [DevSeed] so
/// there is realistic data to build and test against.
Future<void> _loadDemoData(BuildContext context, WidgetRef ref) async {
  final ok = await confirmDestructive(
    context,
    title: 'Load demo data?',
    message:
        'This replaces all existing records, loans, projects and '
        'categories with ~6 months of sample data.',
    confirmLabel: 'Load',
  );
  if (!ok || !context.mounted) return;
  final island = ref.read(islandProvider.notifier);
  island.showInfo(AppIcons.science, 'Seeding demo data');
  try {
    final summary = await DevSeed.load(ref.read(databaseProvider));
    island.showSaved('Demo data loaded', subtitle: summary);
  } catch (e) {
    island.showError(AppIcons.errorOutline, 'Seeding failed: $e');
  }
}

/// Empties every table.
Future<void> _clearAllData(BuildContext context, WidgetRef ref) async {
  final ok = await confirmDestructive(
    context,
    title: 'Clear all data?',
    message:
        'Every record, loan, project and category will be deleted. '
        'This cannot be undone.',
    confirmLabel: 'Clear',
  );
  if (!ok || !context.mounted) return;
  final island = ref.read(islandProvider.notifier);
  try {
    await DevSeed.clear(ref.read(databaseProvider));
    island.showNeutral(AppIcons.deleteSweep, 'All data cleared');
  } catch (e) {
    island.showError(AppIcons.errorOutline, 'Clear failed: $e');
  }
}
