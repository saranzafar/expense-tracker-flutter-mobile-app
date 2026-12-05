import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/database.dart';
import '../../data/providers.dart';
import 'app_dialogs.dart';
import 'pill_chip.dart';

/// The "Category" block of a filter sheet: label, an "All" chip, one chip per
/// category and an "Add" chip that creates one in place.
///
/// Records, Loans and Projects each carried an identical copy of this
/// including the add-and-dedupe logic. Selection is owned by the sheet; this
/// reports the new set through [onChanged] and never mutates [selected].
///
/// Adding a category whose name already exists (case-insensitive) selects the
/// existing one rather than creating a duplicate.
class CategoryFilterSection extends ConsumerWidget {
  const CategoryFilterSection({
    super.key,
    required this.selected,
    required this.onChanged,
    required this.hint,
  });

  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  /// Placeholder in the "New category" dialog, e.g. `e.g. Food, Transport`.
  final String hint;

  Future<void> _add(
      BuildContext context, WidgetRef ref, List<CategoryRow> cats) async {
    final name = await promptForText(
      context,
      title: 'New category',
      hint: hint,
      confirmLabel: 'Add',
    );
    if (name == null || name.isEmpty || !context.mounted) return;
    final existing =
        cats.where((c) => c.name.toLowerCase() == name.toLowerCase());
    if (existing.isNotEmpty) {
      onChanged({...selected, existing.first.id});
      return;
    }
    final row = await ref.read(databaseProvider).addCategory(name);
    if (!context.mounted) return;
    onChanged({...selected, row.id});
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cats = ref.watch(categoriesProvider).valueOrNull ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Category',
            style: AppTextStyles.rowTitle.copyWith(color: context.palette.label)),
        const SizedBox(height: AppSpacing.snug),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            if (cats.isNotEmpty)
              PillChip(
                label: 'All',
                selected: selected.isEmpty,
                onTap: () => onChanged({}),
              ),
            for (final cat in cats)
              PillChip(
                label: cat.name,
                selected: selected.contains(cat.id),
                onTap: () => onChanged(
                  selected.contains(cat.id)
                      ? ({...selected}..remove(cat.id))
                      : {...selected, cat.id},
                ),
              ),
            AddPillChip(onTap: () => _add(context, ref, cats)),
          ],
        ),
      ],
    );
  }
}
