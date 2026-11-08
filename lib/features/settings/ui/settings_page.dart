import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/motion.dart';
import '../../../core/glass.dart';
import '../../../core/theme.dart';
import '../../../data/dev_seed.dart';
import '../../../data/onboarding_repo.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../about/ui/about_page.dart';
import '../../account/data/account_providers.dart';
import '../../account/ui/account_tile.dart';
import '../../backup/ui/backup_page.dart';
import 'categories_page.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/app_sheet.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    final currency = ref.watch(currencyProvider);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        disabled: glassDisabled(context),
        appBar: AppBar(title: const Text('Settings')),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: ListView(
          // Status bar inset *plus* the toolbar: rows still scroll under the
          // glass bar, but at rest the first one clears it.
          padding: EdgeInsets.fromLTRB(
              AppSpacing.xl, MediaQuery.paddingOf(context).top + kToolbarHeight + AppSpacing.sm, AppSpacing.xl,
              AppSpacing.navClearance),
          children: [
            _Section(title: 'Appearance', children: [
              _Tile(
                icon: AppIcons.brightness6,
                title: 'Theme',
                subtitle: _themeLabel(mode),
                onTap: () => _openThemeSheet(context, ref, mode),
              ),
            ]),
            const SizedBox(height: AppSpacing.lg),
            _Section(title: 'Money', children: [
              _Tile(
                icon: AppIcons.money,
                title: 'Currency',
                subtitle: '${currency.code} · ${currency.symbol}',
                trailing: Text(currency.flag,
                    style: AppTextStyles.emoji),
                onTap: () => _openCurrencySheet(context, ref, currency),
              ),
              _Tile(
                icon: AppIcons.category,
                title: 'Categories',
                subtitle: 'Add, rename or delete categories',
                onTap: () =>
                    AppRoute.push<void>(context, const CategoriesPage()),
              ),
            ]),
            const SizedBox(height: AppSpacing.lg),
            _Section(title: 'Sync', children: [
              // Guarded here too so the section doesn't draw a divider above
              // an empty slot when Supabase isn't configured.
              if (ref.watch(supabaseEnabledProvider)) const AccountTile(),
              _Tile(
                icon: AppIcons.cloud,
                title: 'Backup',
                subtitle: 'Google Drive · optional',
                onTap: () => AppRoute.push<void>(context, const BackupPage()),
              ),
            ]),
            const SizedBox(height: AppSpacing.lg),
            _Section(title: 'About', children: [
              _Tile(
                icon: AppIcons.personOff,
                title: 'About',
                subtitle: 'Author · links · source',
                onTap: () => AppRoute.push<void>(context, const AboutPage()),
              ),
              _Tile(
                  icon: AppIcons.infoOutline,
                  title: 'App version',
                  subtitle: ref.watch(appVersionProvider).maybeWhen(
                        data: (v) => 'v$v',
                        orElse: () => '…',
                      )),
            ]),
            const SizedBox(height: AppSpacing.lg),
            _Section(title: 'Developer', children: [
              if (kDebugMode)
                _Tile(
                  icon: AppIcons.science,
                  title: 'Load demo data',
                  subtitle: '~6 months of sample records, loans and projects',
                  onTap: () => _loadDemoData(context, ref),
                ),
              if (kDebugMode)
                _Tile(
                  icon: AppIcons.deleteSweep,
                  title: 'Clear all data',
                  subtitle: 'Wipe every record, loan, project and category',
                  onTap: () => _clearAllData(context, ref),
                ),
              _Tile(
                icon: AppIcons.refresh,
                title: 'Reset onboarding',
                subtitle: 'Show intro screens again next launch',
                onTap: () async {
                  await ref.read(onboardingRepoProvider).reset();
                  ref.invalidate(onboardingSeenProvider);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Onboarding reset')),
                    );
                  }
                },
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

/// Debug-only. Replaces everything in the database with the demo set from
/// [DevSeed] so there is realistic data to build and test against.
Future<void> _loadDemoData(BuildContext context, WidgetRef ref) async {
  final ok = await confirmDestructive(
    context,
    title: 'Load demo data?',
    message: 'This replaces all existing records, loans, projects and '
        'categories with ~6 months of sample data.',
    confirmLabel: 'Load',
  );
  if (!ok || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(
    const SnackBar(content: Text('Seeding demo data…')),
  );
  try {
    final summary = await DevSeed.load(ref.read(databaseProvider));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Demo data loaded — $summary')));
  } catch (e) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Seeding failed: $e')));
  }
}

/// Debug-only. Empties every table.
Future<void> _clearAllData(BuildContext context, WidgetRef ref) async {
  final ok = await confirmDestructive(
    context,
    title: 'Clear all data?',
    message: 'Every record, loan, project and category will be deleted. '
        'This cannot be undone.',
    confirmLabel: 'Clear',
  );
  if (!ok || !context.mounted) return;

  final messenger = ScaffoldMessenger.of(context);
  try {
    await DevSeed.clear(ref.read(databaseProvider));
    messenger.showSnackBar(const SnackBar(content: Text('All data cleared')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Clear failed: $e')));
  }
}

String _themeLabel(ThemeMode m) {
  switch (m) {
    case ThemeMode.light:
      return 'Light';
    case ThemeMode.dark:
      return 'Dark';
    case ThemeMode.system:
      return 'Follow system';
  }
}

Future<void> _openThemeSheet(
    BuildContext context, WidgetRef ref, ThemeMode current) async {
  await AppSheet.show(
    context,
    scrollable: false,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Theme',
                style: AppTextStyles.headline.copyWith(color: ctx.ink)),
            const SizedBox(height: AppSpacing.lg),
            for (int i = 0;
                i < const [
                  ThemeMode.light,
                  ThemeMode.dark,
                  ThemeMode.system,
                ].length;
                i++) ...[
              FadeIn(
                delay: AppMotion.staggerDelay(i),
                child: _ChoiceTile(
                  icon: [
                    AppIcons.lightMode,
                    AppIcons.darkMode,
                    AppIcons.brightnessAuto,
                  ][i],
                  title: _themeLabel([
                    ThemeMode.light,
                    ThemeMode.dark,
                    ThemeMode.system,
                  ][i]),
                  selected: [
                        ThemeMode.light,
                        ThemeMode.dark,
                        ThemeMode.system,
                      ][i] ==
                      current,
                  onTap: () async {
                    await ref.read(themeModeProvider.notifier).set([
                      ThemeMode.light,
                      ThemeMode.dark,
                      ThemeMode.system,
                    ][i]);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
          ],
        ),
      ),
    ),
  );
}

Future<void> _openCurrencySheet(
    BuildContext context, WidgetRef ref, CurrencyOption current) async {
  await AppSheet.show(
    context,
    scrollable: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Currency',
                style: AppTextStyles.headline.copyWith(color: ctx.ink)),
            const SizedBox(height: AppSpacing.xs),
            Text('Display-only — your records stay the same.',
                style: AppTextStyles.caption
                    .copyWith(color: ctx.inkMuted)),
            const SizedBox(height: AppSpacing.lg),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.55,
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: kCurrencies.length,
                separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
                itemBuilder: (_, i) {
                  final c = kCurrencies[i];
                  return FadeIn(
                    delay: AppMotion.staggerDelay(i),
                    child: _ChoiceTile(
                      leadingText: c.flag,
                      title: '${c.code} · ${c.name}',
                      subtitle: c.symbol,
                      selected: c.code == current.code,
                      onTap: () async {
                        await ref
                            .read(currencyProvider.notifier)
                            .set(c.code);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.xs, AppSpacing.sm, AppSpacing.xs, AppSpacing.sm),
          child: Text(title,
              style: AppTextStyles.caption.copyWith(color: context.inkMuted)),
        ),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: context.hairline),
            borderRadius: BorderRadius.circular(AppRadii.card),
          ),
          child: Column(
            children: [
              for (int i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(height: 1, color: context.hairline),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.trailing,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.cozy),
        child: Row(
          children: [
            Icon(icon, size: AppIconSize.md, color: context.ink),
            const SizedBox(width: AppSpacing.cozy),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: AppTextStyles.body.copyWith(
                          color: context.ink, fontWeight: FontWeight.w600)),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(subtitle,
                      style: AppTextStyles.caption
                          .copyWith(color: context.inkMuted)),
                ],
              ),
            ),
            ?trailing,
            if (trailing == null && onTap != null)
              Icon(AppIcons.chevron, color: context.inkSubtle),
          ],
        ),
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    this.icon,
    this.leadingText,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });
  final IconData? icon;
  final String? leadingText;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.tile),
      child: AnimatedContainer(
        duration: AppMotion.fast,
        curve: AppMotion.enter,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.cozy, vertical: AppSpacing.md),
        decoration: BoxDecoration(
          border: Border.all(
              color: selected ? context.palette.accent : context.hairline,
              width: selected ? 1.5 : 1),
          borderRadius: BorderRadius.circular(AppRadii.tile),
          color: selected ? context.palette.accentSoft : Colors.transparent,
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: AppIconSize.md, color: context.ink),
              const SizedBox(width: AppSpacing.md),
            ] else if (leadingText != null) ...[
              Text(leadingText!, style: AppTextStyles.emoji),
              const SizedBox(width: AppSpacing.md),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: AppTextStyles.body.copyWith(
                          color: context.ink, fontWeight: FontWeight.w600)),
                  if (subtitle != null) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(subtitle!,
                        style: AppTextStyles.caption
                            .copyWith(color: context.inkMuted)),
                  ],
                ],
              ),
            ),
            XSwitcher(
              duration: AppMotion.fast,
              child: selected
                  ? Icon(AppIcons.checkCircle,
                      key: ValueKey('check'),
                      color: context.palette.accent,
                      size: AppIconSize.md)
                  : const SizedBox(key: ValueKey('nocheck'), width: AppIconSize.md),
            ),
          ],
        ),
      ),
    );
  }
}
