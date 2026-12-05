import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../shared/app_sheet.dart';
import '../../shared/pill_chip.dart';
import '../data/group_providers.dart';

/// Resolves to the new group's id, or null if dismissed.
Future<String?> showCreateGroupSheet(BuildContext context) =>
    AppSheet.show<String>(context, builder: (_) => const CreateGroupSheet());

class CreateGroupSheet extends ConsumerStatefulWidget {
  const CreateGroupSheet({super.key});

  @override
  ConsumerState<CreateGroupSheet> createState() => _CreateGroupSheetState();
}

class _CreateGroupSheetState extends ConsumerState<CreateGroupSheet> {
  final _name = TextEditingController();
  final _person = TextEditingController();
  late String _currency = ref.read(currencyProvider).code;
  final _people = <String>[];
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _person.dispose();
    super.dispose();
  }

  void _addPerson() {
    final n = _person.text.trim();
    if (n.isEmpty) return;
    if (_people.any((p) => p.toLowerCase() == n.toLowerCase())) {
      _person.clear();
      return;
    }
    AppHaptics.selection();
    setState(() => _people.add(n));
    _person.clear();
  }

  Future<void> _create() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give the group a name');
      return;
    }
    final uid = ref.read(currentUserIdProvider);
    if (uid == null) {
      setState(() => _error = 'Sign in to create a group');
      return;
    }
    // A name typed but not yet "added" still counts.
    final pending = _person.text.trim();
    final people = [
      ..._people,
      if (pending.isNotEmpty &&
          !_people.any((p) => p.toLowerCase() == pending.toLowerCase()))
        pending,
    ];
    setState(() {
      _busy = true;
      _error = null;
    });
    final display = ref.read(displayNameProvider).trim();
    final id = await ref.read(databaseProvider).createGroupLocal(
          name: name,
          currency: _currency,
          ownerUserId: uid,
          ownerDisplayName: display.isEmpty ? 'Me' : display,
          placeholderNames: people,
        );
    AppHaptics.success();
    ref.read(groupSyncServiceProvider).drain(force: true);
    if (!mounted) return;
    Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          AppSpacing.xl, AppSpacing.xs, AppSpacing.xl, AppSpacing.xl + bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('New group',
              style: AppTextStyles.rowTitle.copyWith(color: p.label)),
          const SizedBox(height: AppSpacing.lg),
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Group name',
              hintText: 'Flat 4B, Goa trip…',
              errorText: _error,
              counterText: '',
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text('Currency',
              style: AppTextStyles.caption.copyWith(color: p.labelSecondary)),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              for (final c in kCurrencies)
                PillChip(
                  label: c.code,
                  size: PillSize.compact,
                  selected: c.code == _currency,
                  onTap: () {
                    AppHaptics.selection();
                    setState(() => _currency = c.code);
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          Text('Add people who aren’t on the app yet',
              style: AppTextStyles.caption.copyWith(color: p.labelSecondary)),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _person,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addPerson(),
                  decoration: const InputDecoration(
                      hintText: 'Name', counterText: ''),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              IconButton(
                tooltip: 'Add person',
                constraints: const BoxConstraints(
                    minWidth: AppSpacing.tapTarget,
                    minHeight: AppSpacing.tapTarget),
                onPressed: _addPerson,
                icon: const Icon(AppIcons.add),
              ),
            ],
          ),
          if (_people.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                for (final n in _people)
                  InputChip(
                    label: Text(n),
                    onDeleted: () => setState(() => _people.remove(n)),
                    deleteButtonTooltipMessage: 'Remove $n',
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: p.label,
                foregroundColor: p.onLabel,
                minimumSize: const Size(0, AppSpacing.tapTarget),
              ),
              onPressed: _busy ? null : _create,
              child: const Text('Create group'),
            ),
          ),
        ],
      ),
    );
  }
}
