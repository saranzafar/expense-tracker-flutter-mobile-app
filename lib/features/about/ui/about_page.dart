import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/providers.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/large_title_scaffold.dart';
import '../../shared/monogram_avatar.dart';

const _name = 'Saran Zafar';
const _title = 'Software Engineer · Full-Stack';
const _tagline =
    'Builds production systems across healthcare, retail & e-commerce.';
const _bio =
    'Software engineer from AJK, Pakistan. Specializes in NestJS REST APIs, '
    'multi-tenant SaaS platforms, offline-first Electron desktop apps, and '
    'WordPress / WooCommerce solutions.';

const _repoUrl =
    'https://github.com/saranzafar/expense-tracker-flutter-mobile-app';

class _Link {
  final IconData icon;
  final String label;
  final String value;
  final String url;
  const _Link(this.icon, this.label, this.value, this.url);
}

const _links = <_Link>[
  _Link(AppIcons.code, 'GitHub', '@saranzafar',
      'https://github.com/saranzafar'),
  _Link(AppIcons.workOutline, 'LinkedIn', 'in/saranzafar',
      'https://www.linkedin.com/in/saranzafar'),
  _Link(AppIcons.cameraAlt, 'Instagram', '@saran.devvv',
      'https://www.instagram.com/saran.devvv/'),
  _Link(AppIcons.public, 'Website', 'saranzafar.com', 'https://saranzafar.com'),
  _Link(AppIcons.mailOutline, 'Email', 'saran.development@gmail.com',
      'mailto:saran.development@gmail.com'),
];

Future<void> _open(WidgetRef ref, String url) async {
  final ok =
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  if (!ok) {
    ref
        .read(islandProvider.notifier)
        .showError(AppIcons.errorOutline, 'Couldn’t open the link');
  }
}

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final version = ref.watch(appVersionProvider).maybeWhen(
          data: (v) => 'v$v',
          orElse: () => '',
        );
    const gap = SizedBox(height: AppSpacing.xxl);

    return LargeTitleScaffold(
      title: 'About',
      backLabel: 'Settings',
      bottomPadding: AppSpacing.xxxl,
      slivers: [
        SliverList.list(children: [
          const _AuthorCard(),
          gap,
          GroupedSection(
            header: 'Connect',
            children: [
              for (final l in _links)
                AppListRow(
                  leading: CategoryGlyph(icon: l.icon),
                  title: l.label,
                  detail: l.value,
                  trailing: Icon(AppIcons.openExternal,
                      size: AppIconSize.sm, color: p.labelTertiary),
                  onTap: () => _open(ref, l.url),
                ),
            ],
          ),
          gap,
          GroupedSection(
            header: 'This app',
            footer: 'Open source. Made in AJK, Pakistan.',
            children: [
              AppListRow(
                leading: const CategoryGlyph(icon: AppIcons.terminal),
                title: 'Source code',
                detail: 'expense-tracker-flutter-mobile-app',
                trailing: Icon(AppIcons.openExternal,
                    size: AppIconSize.sm, color: p.labelTertiary),
                onTap: () => _open(ref, _repoUrl),
              ),
              if (version.isNotEmpty)
                AppListRow(
                  leading: const CategoryGlyph(icon: AppIcons.infoOutline),
                  title: 'Xpense Tracker',
                  trailing: Text(version,
                      style: AppTextStyles.rowTitle.copyWith(
                          color: p.labelSecondary,
                          fontWeight: FontWeight.w500)),
                ),
            ],
          ),
        ]),
      ],
    );
  }
}

class _AuthorCard extends StatelessWidget {
  const _AuthorCard();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: DecoratedBox(
        decoration: groupedCardDecoration(p),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const MonogramAvatar(
                      name: _name, size: _kAuthorAvatar, semanticLabel: ''),
                  const SizedBox(width: AppSpacing.cozy),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_name,
                            style: AppTextStyles.title.copyWith(color: p.label)),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(_title,
                            style: AppTextStyles.rowDetail
                                .copyWith(color: p.labelSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(_tagline,
                  style: AppTextStyles.rowTitle.copyWith(color: p.label)),
              const SizedBox(height: AppSpacing.sm),
              Text(_bio,
                  style: AppTextStyles.body.copyWith(color: p.labelSecondary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The author monogram, a step larger than a list row's avatar.
const double _kAuthorAvatar = 56;
