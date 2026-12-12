import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/formatters.dart';
import '../../../../core/icons.dart';
import '../../../../core/theme.dart';
import '../../../../core/widgets/tap_target.dart';
import '../../../../data/screen_common.dart';
import '../../../../data/up_next.dart';
import '../../../cat/data/cat_emotions.dart' show CatPerchKind;
import '../../../cat/data/cat_world.dart' show CatPlacement;
import '../../../cat/ui/cat_perch.dart';
import '../../../shared/app_list_row.dart';
import '../../../shared/category_glyph.dart';
import '../../../shared/family_drawer.dart';
import '../../../shared/grouped_section.dart';
import '../../../shared/money.dart';
import '../../../shared/section_header.dart';
import '../../../shared/monogram_avatar.dart';
import '../home_nav.dart';

/// "Up next": overdue and due loans, people who owe me in groups, unpaid
/// projects, most urgent first (ordering is [buildUpNext]'s). Home shows
/// [kUpNextHomeLimit]; "See all" opens the rest in a drawer. Absent when
/// there is nothing to chase.
class UpNextSection extends ConsumerWidget {
  const UpNextSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(upNextProvider).valueOrNull;
    if (items == null || items.isEmpty) return const SizedBox.shrink();
    final now = ref.watch(clockProvider)();
    final shown = items.take(kUpNextHomeLimit).toList();
    // The header row is always one tap target tall (48dp) whether or not
    // "See all" is there, and carries no padding of its own: the 48dp box
    // already puts ~15dp of air above and below the 13dp label, which is the
    // r3 spacing. GroupedSection's own header would add its padding on top.
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: ConstrainedBox(
              constraints:
                  const BoxConstraints(minHeight: AppSpacing.tapTarget),
              child: SectionHeader(
                'Up next',
                trailing: items.length > kUpNextHomeLimit
                    ? SeeAllLink(onTap: () => _showAll(context, items, now))
                    : null,
              ),
            ),
          ),
          GroupedSection(
            margin: EdgeInsets.zero,
            children: [
              for (final i in shown) UpNextRow(item: i, now: now),
            ],
          ),
        ],
      ),
    );
  }

  static Future<void> _showAll(
    BuildContext context,
    List<UpNextItem> items,
    DateTime now,
  ) {
    return showFamilyDrawer<void>(
      context,
      semanticsLabel: 'Up next',
      steps: [
        FamilyDrawerStep<void>(
          title: 'Up next',
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var n = 0; n < items.length; n++) ...[
                if (n > 0) const GroupedDivider(),
                UpNextRow(item: items[n], now: now),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// "See all ›" in a section header: a text link with a 48dp target.
class SeeAllLink extends StatelessWidget {
  const SeeAllLink({super.key, required this.onTap, this.label = 'See all'});
  final VoidCallback onTap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Its own button node wherever it is placed, so it is never merged into
    // the section it sits above.
    return Semantics(
      container: true,
      child: TapTarget(
        onTap: onTap,
        alignment: AlignmentDirectional.centerEnd,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: AppTextStyles.sectionHeader.copyWith(color: p.label),
            ),
            ExcludeSemantics(
              child: Icon(
                AppIcons.chevron,
                size: AppIconSize.sm,
                color: p.labelTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class UpNextRow extends ConsumerWidget {
  const UpNextRow({super.key, required this.item, required this.now});
  final UpNextItem item;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final toYou = item.direction == MoneyDirection.toYou;
    final leading = item.overdue
        ? CategoryGlyph(icon: AppIcons.errorOutline, color: p.negative)
        : switch (item.kind) {
            UpNextKind.projectMilestone => const CategoryGlyph(
              icon: AppIcons.projects,
            ),
            _ => MonogramAvatar(name: item.title, semanticLabel: ''),
          };
    return AppListRow(
      leading: leading,
      title: _title(item),
      detail: _detail(item, now),
      detailColor: item.overdue ? p.negative : null,
      // A gap in the row, left of the amount, where the cat can sit.
      trailing: CatPerch(
        kind: CatPerchKind.upNext,
        placement: CatPlacement.leftOf,
        child: AppMoneyText(
          minor: item.amountMinor,
          tone: toYou ? MoneyTone.positive : MoneyTone.negative,
        ),
      ),
      onTap: () => openUpNextTarget(context, ref, item),
    );
  }

  static String _title(UpNextItem i) => switch (i.kind) {
    UpNextKind.overdueLoan || UpNextKind.loanDueSoon =>
      i.direction == MoneyDirection.toYou
          ? 'Collect from ${i.title}'
          : 'Repay ${i.title}',
    UpNextKind.groupOwesYou => '${i.title} owes you',
    UpNextKind.projectMilestone => i.title,
  };

  static String _detail(UpNextItem i, DateTime now) {
    final due = i.dueAt;
    String when() {
      if (due == null) return '';
      final days = DateTime.utc(
        due.year,
        due.month,
        due.day,
      ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
      if (days < 0) return 'Overdue ${-days} day${days == -1 ? '' : 's'}';
      if (days == 0) return 'Due today';
      if (days == 1) return 'Due tomorrow';
      if (days < 7) return 'Due in $days days';
      return 'Due ${formatShortDate(due)}';
    }

    return switch (i.kind) {
      UpNextKind.overdueLoan || UpNextKind.loanDueSoon =>
        '${when()} · ${i.direction == MoneyDirection.toYou ? 'you lent' : 'you borrowed'}',
      UpNextKind.groupOwesYou => i.subtitle.replaceFirst('Owes you in ', 'In '),
      UpNextKind.projectMilestone =>
        due == null ? 'Project payment unpaid' : 'Project payment · ${when()}',
    };
  }
}
