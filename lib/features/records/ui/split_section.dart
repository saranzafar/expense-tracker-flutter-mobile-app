import 'package:flutter/material.dart';

import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../groups/ui/split_editor_sheet.dart';

/// The "Split with group" block of the expense form. Presentational only: the
/// form owns the state and the save path.
class SplitSection extends StatelessWidget {
  const SplitSection({
    super.key,
    required this.on,
    required this.onToggle,
    required this.groups,
    required this.groupId,
    required this.onGroup,
    required this.members,
    required this.paidById,
    required this.onPaidBy,
    required this.summary,
    required this.summaryIsProblem,
    required this.onEdit,
    this.locked = false,
    this.notInSplitNote,
    this.editedBy,
  });

  final bool on;
  final ValueChanged<bool> onToggle;
  final List<GroupRow> groups;
  final String? groupId;
  final ValueChanged<String> onGroup;
  final List<SplitMember> members;
  final String? paidById;
  final ValueChanged<String> onPaidBy;
  final String summary;
  final bool summaryIsProblem;
  final VoidCallback onEdit;

  /// Editing an expense that already lives in a group: it can't be turned off
  /// or moved to another group here.
  final bool locked;
  final String? notInSplitNote;
  final String? editedBy;

  @override
  Widget build(BuildContext context) {
    final caption = AppTextStyles.caption.copyWith(color: context.inkMuted);
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: context.hairline),
        borderRadius: BorderRadius.circular(AppRadii.inner),
      ),
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Split with group',
                style: AppTextStyles.body.copyWith(color: context.ink)),
            value: on,
            onChanged: locked ? null : onToggle,
          ),
          AnimatedSize(
            duration: AppMotion.med,
            curve: AppMotion.enter,
            alignment: Alignment.topCenter,
            child: !on
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (editedBy != null) ...[
                          Text(editedBy!, style: caption),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                        Text('Group', style: caption),
                        const SizedBox(height: AppSpacing.xs),
                        _Picker(
                          key: ValueKey('group-$groupId'),
                          value: groupId,
                          enabled: !locked,
                          items: {for (final g in groups) g.id: g.name},
                          onChanged: onGroup,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text('Paid by', style: caption),
                        const SizedBox(height: AppSpacing.xs),
                        _Picker(
                          key: ValueKey('paid-$groupId-$paidById'),
                          value: paidById,
                          items: {
                            for (final m in members)
                              m.id: m.isMe ? 'You' : m.name,
                          },
                          onChanged: onPaidBy,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                liveRegion: true,
                                child: Text(
                                  summary,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.body.copyWith(
                                    color: summaryIsProblem
                                        ? context.palette.dangerContent
                                        : context.ink,
                                  ),
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: onEdit,
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('Edit'),
                                  Icon(AppIcons.chevron,
                                      size: AppIconSize.dense),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (notInSplitNote != null) ...[
                          const SizedBox(height: AppSpacing.xs),
                          Text(notInSplitNote!, style: caption),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Picker extends StatelessWidget {
  const _Picker({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.enabled = true,
  });
  final String? value;
  final Map<String, String> items;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      initialValue: items.containsKey(value) ? value : null,
      isExpanded: true,
      icon: const Icon(AppIcons.dropdown),
      items: [
        for (final e in items.entries)
          DropdownMenuItem(
            value: e.key,
            child: Text(e.value, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: enabled ? (v) => v == null ? null : onChanged(v) : null,
    );
  }
}
