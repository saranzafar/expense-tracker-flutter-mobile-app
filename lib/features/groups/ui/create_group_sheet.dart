import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../shared/family_drawer.dart';
import '../../shared/pill_chip.dart';
import '../data/group_providers.dart';
import 'group_widgets.dart';
import 'invite_page.dart';

/// Creates a group in a drawer that ends on its invite ticket. Resolves to
/// the new group's id once it exists (even if the ticket is then closed with
/// ✕), or null if dismissed before creating.
Future<String?> showCreateGroupSheet(BuildContext context) async {
  final flow = _CreateFlow();
  await showFamilyDrawer<String>(
    context,
    semanticsLabel: 'New group',
    steps: [
      FamilyDrawerStep(
        title: 'New group',
        builder: (context, _) => _CreateForm(flow: flow),
        actions: (context, c) => _CreateButton(flow: flow, controller: c),
      ),
      FamilyDrawerStep(
        title: 'Invite people',
        builder: (context, _) => ListenableBuilder(
          listenable: flow,
          builder: (context, _) => flow.createdId == null
              ? const SizedBox.shrink()
              : InviteTicket(groupId: flow.createdId!),
        ),
        actions: (context, c) => ListenableBuilder(
          listenable: flow,
          builder: (context, _) => flow.createdId == null
              ? const SizedBox.shrink()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InviteActions(groupId: flow.createdId!),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: context.palette.label,
                        minimumSize: const Size(0, AppSpacing.tapTarget),
                      ),
                      onPressed: () => c.close(flow.createdId),
                      child: const Text('Open the group'),
                    ),
                  ],
                ),
        ),
      ),
    ],
  );
  final id = flow.createdId;
  flow.dispose();
  return id;
}

class _CreateFlow extends ChangeNotifier {
  String name = '';
  String? currency;
  final people = <String>[];
  String pendingPerson = '';
  String? error;
  bool busy = false;
  String? createdId;

  void update(VoidCallback f) {
    f();
    notifyListeners();
  }
}

class _CreateForm extends ConsumerStatefulWidget {
  const _CreateForm({required this.flow});
  final _CreateFlow flow;

  @override
  ConsumerState<_CreateForm> createState() => _CreateFormState();
}

class _CreateFormState extends ConsumerState<_CreateForm> {
  final _person = TextEditingController();

  @override
  void initState() {
    super.initState();
    widget.flow.currency ??= ref.read(currencyProvider).code;
  }

  @override
  void dispose() {
    _person.dispose();
    super.dispose();
  }

  void _addPerson() {
    final flow = widget.flow;
    final n = _person.text.trim();
    _person.clear();
    flow.update(() => flow.pendingPerson = '');
    if (n.isEmpty) return;
    if (flow.people.any((p) => p.toLowerCase() == n.toLowerCase())) return;
    AppHaptics.selection();
    flow.update(() => flow.people.add(n));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final flow = widget.flow;
    return ListenableBuilder(
      listenable: flow,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            autofocus: true,
            maxLength: 40,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            onChanged: (v) => flow.update(() {
              flow.name = v;
              flow.error = null;
            }),
            decoration: InputDecoration(
              labelText: 'Group name',
              hintText: 'Flat 4B, Goa trip…',
              errorText: flow.error,
              counterText: '',
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Currency',
            style: AppTextStyles.sectionHeader.copyWith(
              color: p.labelSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final c in kCurrencies)
                PillChip(
                  label: c.code,
                  size: PillSize.compact,
                  selected: c.code == flow.currency,
                  onTap: () {
                    AppHaptics.selection();
                    flow.update(() => flow.currency = c.code);
                  },
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          Text(
            'People who aren’t on the app yet',
            style: AppTextStyles.sectionHeader.copyWith(
              color: p.labelSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _person,
                  maxLength: 40,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onChanged: (v) => flow.pendingPerson = v,
                  onSubmitted: (_) => _addPerson(),
                  decoration: const InputDecoration(
                    hintText: 'Name',
                    counterText: '',
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              IconButton(
                tooltip: 'Add person',
                constraints: const BoxConstraints(
                  minWidth: AppSpacing.tapTarget,
                  minHeight: AppSpacing.tapTarget,
                ),
                onPressed: _addPerson,
                icon: Icon(AppIcons.add, color: p.label),
              ),
            ],
          ),
          if (flow.people.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final n in flow.people)
                  InputChip(
                    label: Text(n),
                    onDeleted: () => flow.update(() => flow.people.remove(n)),
                    deleteButtonTooltipMessage: 'Remove $n',
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CreateButton extends ConsumerWidget {
  const _CreateButton({required this.flow, required this.controller});
  final _CreateFlow flow;
  final FamilyDrawerController<String> controller;

  Future<void> _create(WidgetRef ref) async {
    final name = flow.name.trim();
    if (name.isEmpty) {
      flow.update(() => flow.error = 'Give the group a name');
      return;
    }
    final uid = ref.read(currentUserIdProvider);
    if (uid == null) {
      flow.update(() => flow.error = 'Sign in to create a group');
      return;
    }
    // A name typed but not yet "added" still counts.
    final pending = flow.pendingPerson.trim();
    final people = [
      ...flow.people,
      if (pending.isNotEmpty &&
          !flow.people.any((p) => p.toLowerCase() == pending.toLowerCase()))
        pending,
    ];
    flow.update(() {
      flow.busy = true;
      flow.error = null;
    });
    final display = ref.read(displayNameProvider).trim();
    final id = await ref
        .read(databaseProvider)
        .createGroupLocal(
          name: name,
          currency: flow.currency ?? ref.read(currencyProvider).code,
          ownerUserId: uid,
          ownerDisplayName: display.isEmpty ? 'Me' : display,
          placeholderNames: people,
        );
    AppHaptics.success();
    ref
        .read(groupSyncServiceProvider)
        .drain(force: true)
        .then<void>((_) {}, onError: (_) {});
    flow.update(() {
      flow.busy = false;
      flow.createdId = id;
    });
    controller.next();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: flow,
    builder: (context, _) => SizedBox(
      width: double.infinity,
      child: InkButton(
        label: 'Create group',
        onPressed: flow.busy ? null : () => _create(ref),
      ),
    ),
  );
}
