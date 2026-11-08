import 'package:flutter/material.dart';

import '../../../core/theme.dart';
import '../../../data/database.dart';
import 'record_form_page.dart';
import '../../shared/app_sheet.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';

Future<void> openAddRecordSheet(BuildContext context) async {
  final picked = await AppSheet.show<RecordType>(
    context,
    scrollable: false,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, AppSpacing.xxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Add new',
                style: AppTextStyles.headline.copyWith(color: ctx.ink)),
            const SizedBox(height: AppSpacing.lg),
            _TypeCard(
              icon: AppIcons.expense,
              title: 'Expense',
              subtitle: 'Money you spent',
              onTap: () => Navigator.pop(ctx, RecordType.expense),
            ),
            const SizedBox(height: AppSpacing.snug),
            _TypeCard(
              icon: AppIcons.income,
              title: 'Income',
              subtitle: 'Money you received',
              onTap: () => Navigator.pop(ctx, RecordType.income),
            ),
            const SizedBox(height: AppSpacing.snug),
            _TypeCard(
              icon: AppIcons.loans,
              title: 'Loan given',
              subtitle: 'Money you lent to someone',
              onTap: () => Navigator.pop(ctx, RecordType.loanGiven),
              accent: true,
            ),
            const SizedBox(height: AppSpacing.snug),
            _TypeCard(
              icon: AppIcons.loanTaken,
              title: 'Loan taken',
              subtitle: 'Money you borrowed from someone',
              onTap: () => Navigator.pop(ctx, RecordType.loanTaken),
            ),
          ],
        ),
      ),
    ),
  );
  if (picked != null && context.mounted) {
    await AppRoute.push<void>(context, RecordFormPage(type: picked));
  }
}

class _TypeCard extends StatelessWidget {
  const _TypeCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.accent = false,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadii.card),
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.roomy),
        decoration: BoxDecoration(
          border: Border.all(color: context.hairline),
          borderRadius: BorderRadius.circular(AppRadii.card),
        ),
        child: Row(
          children: [
            Container(
              height: 44,
              width: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent ? context.palette.accentSoft : Colors.transparent,
                border: Border.all(color: context.hairline),
                borderRadius: BorderRadius.circular(AppRadii.chip),
              ),
              child: Icon(icon, color: context.ink, size: AppIconSize.md),
            ),
            const SizedBox(width: AppSpacing.cozy),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: AppTextStyles.title.copyWith(color: context.ink)),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(subtitle,
                      style: AppTextStyles.caption
                          .copyWith(color: context.inkMuted)),
                ],
              ),
            ),
            Icon(AppIcons.chevron, color: context.inkSubtle),
          ],
        ),
      ),
    );
  }
}
