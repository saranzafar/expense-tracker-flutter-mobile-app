import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../data/features.dart';
import '../../account/data/account_providers.dart';
import '../../shared/app_list_row.dart';
import '../../shared/category_glyph.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';

/// Settings → Features: one switch per optional part of the app.
///
/// A switch hides surfaces, never data, and the balance keeps counting what
/// is hidden. A switch that cannot be used says why in its own detail line
/// (Split needs Groups), and the row reads that reason to a screen reader.
class FeaturesSection extends ConsumerWidget {
  const FeaturesSection({super.key});

  static IconData _icon(AppFeature f) => switch (f) {
        AppFeature.groups => AppIcons.groups,
        AppFeature.split => AppIcons.split,
        AppFeature.loans => AppIcons.loans,
        AppFeature.projects => AppIcons.projects,
        AppFeature.insights => AppIcons.activity,
      };

  static String _detail(AppFeature f, FeatureStatus s, {required bool signedIn}) {
    if (s.blockedReason != null) return s.blockedReason!;
    return switch (f) {
      AppFeature.groups => !s.on
          ? 'Hidden'
          : signedIn
              ? 'Shared expenses with friends'
              : 'Shared expenses · needs sign-in',
      AppFeature.split => s.on ? 'Split a bill when you add an expense' : 'Hidden',
      AppFeature.loans => s.on ? 'Money lent and borrowed' : 'Hidden',
      AppFeature.projects => s.on ? 'Projects and their payments' : 'Hidden',
      AppFeature.insights => s.on ? 'Where your spending goes' : 'Hidden',
    };
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final availability = ref.watch(featureAvailabilityProvider);
    final hasAccounts = ref.watch(supabaseEnabledProvider);
    final signedIn = hasAccounts && ref.watch(isSignedInProvider);

    Widget row(AppFeature f) {
      final status = availability[f];
      final detail = _detail(f, status, signedIn: signedIn);
      final label = '${f.label}, ${status.on ? 'on' : 'off'}. $detail';
      return AppListRow(
        key: ValueKey('feature-${f.name}'),
        leading: CategoryGlyph(icon: _icon(f)),
        title: f.label,
        detail: detail,
        semanticLabel: label,
        trailing: Switch(
          value: status.on,
          // Disabled, not removed: the row stays and keeps explaining.
          onChanged: status.blocked ? null : (v) => _set(ref, f, v),
        ),
        onTap: () {
          if (status.blocked) {
            ref
                .read(islandProvider.notifier)
                .showInfo(AppIcons.info, status.blockedReason!);
          } else {
            _set(ref, f, !status.on);
          }
        },
      );
    }

    return GroupedSection(
      header: 'Features',
      footer: 'Turning a feature off only hides it. Your data is kept and '
          'still counts in your balance.',
      children: [
        // Groups needs accounts in the build; without them there is nothing
        // to switch, and Split with it.
        if (hasAccounts) ...[row(AppFeature.groups), row(AppFeature.split)],
        row(AppFeature.loans),
        row(AppFeature.projects),
        row(AppFeature.insights),
        // SLOT: Reminders row (owned by the notifications work) and Cat row
        // (owned by the cat work) are added here by their own changes.
      ],
    );
  }

  static void _set(WidgetRef ref, AppFeature f, bool on) {
    AppHaptics.selection();
    ref.read(featuresProvider.notifier).set(f, on);
    if (!on) {
      ref
          .read(islandProvider.notifier)
          .showInfo(AppIcons.info, '${f.label} hidden · your data is kept');
    }
  }
}
