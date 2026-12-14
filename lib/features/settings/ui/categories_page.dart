import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/tap_target.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/bin_restore.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/empty_state.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/large_title_scaffold.dart';

/// The one category pool shared by records and projects. Tap a row to
/// rename it; the trailing bin deletes (references are nulled, never
/// cascaded).
class CategoriesPage extends ConsumerStatefulWidget {
  const CategoriesPage({super.key});

  @override
  ConsumerState<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends ConsumerState<CategoriesPage> {
  Future<void> _addCategory() async {
    final name = await promptForText(context,
        title: 'New category', hint: 'e.g. Food, Transport', confirmLabel: 'Add');
    if (name == null || !mounted) return;
    await ref.read(databaseProvider).addCategory(name);
  }

  Future<void> _renameCategory(CategoryRow cat) async {
    final name = await promptForText(context,
        title: 'Rename category', initial: cat.name);
    if (name == null || !mounted) return;
    await ref.read(databaseProvider).renameCategory(cat.id, name);
  }

  Future<void> _deleteCategory(CategoryRow cat) async {
    final ok = await confirmDestructive(context,
        title: 'Delete "${cat.name}"?',
        message: 'Records keep their history but lose this category.');
    if (!ok || !mounted) return;
    final db = ref.read(databaseProvider);
    final island = ref.read(islandProvider.notifier);
    final binId = await db.deleteCategory(cat.id);
    if (binId != null) {
      island.showUndo(
          'Moved to bin · ${cat.name}',
          () => restoreBinnedWithFeedback(db, island, binId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final cats = ref.watch(categoriesProvider).valueOrNull ?? const [];

    return LargeTitleScaffold(
      title: 'Categories',
      backLabel: 'Settings',
      bottomPadding: AppSpacing.xxxl,
      actions: [
        CircleIconButton(
          icon: AppIcons.add,
          tooltip: 'Add category',
          onPressed: _addCategory,
        ),
      ],
      slivers: [
        if (cats.isEmpty)
          SliverToBoxAdapter(
            child: FadeIn(
              child: EmptyState(
                icon: AppIcons.category,
                title: 'No categories yet',
                message: 'Group your spending to see where it goes.',
                actionLabel: 'Add category',
                onAction: _addCategory,
              ),
            ),
          )
        else
          SliverGroupedSection(
            itemCount: cats.length,
            itemBuilder: (_, i) {
              final cat = cats[i];
              // The bin sits beside the row, not inside it: AppListRow merges
              // its semantics, and two tap actions in one node would leave
              // TalkBack with only one of them.
              return Row(
                key: ValueKey(cat.id),
                children: [
                  Expanded(
                    child: AppListRow(
                      leading: CategoryGlyph(name: cat.name),
                      title: cat.name,
                      detail: 'Tap to rename',
                      onTap: () => _renameCategory(cat),
                    ),
                  ),
                  TapTarget(
                    onTap: () => _deleteCategory(cat),
                    label: 'Delete ${cat.name}',
                    child: Icon(AppIcons.delete,
                        size: AppIconSize.md, color: p.negative),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                ],
              );
            },
          ),
      ],
    );
  }
}
