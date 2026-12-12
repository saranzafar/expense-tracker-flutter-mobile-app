import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/grouped_section.dart';
import '../data/cat_prefs.dart';

/// Settings > Companion: the one switch for the cat. Its own small group, so
/// it does not share a section with anything else.
class CatCompanionSection extends ConsumerWidget {
  const CatCompanionSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(catEnabledProvider);
    void set(bool v) {
      AppHaptics.selection();
      ref.read(catEnabledProvider.notifier).set(v);
    }

    return GroupedSection(
      header: 'Companion',
      children: [
        AppListRow(
          leading: const CategoryGlyph(icon: AppIcons.pets),
          title: 'Cat',
          detail: 'A black cat that keeps you company on Home',
          trailing: Switch(value: on, onChanged: set),
          onTap: () => set(!on),
        ),
      ],
    );
  }
}
