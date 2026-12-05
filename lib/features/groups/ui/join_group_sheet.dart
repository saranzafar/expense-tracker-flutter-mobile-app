import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../shared/app_list_row.dart';
import '../../shared/family_drawer.dart';
import '../../shared/grouped_section.dart';
import '../../shared/monogram_avatar.dart';
import '../data/group_providers.dart';
import '../data/join_code.dart';
import 'group_widgets.dart';
import 'scan_page.dart';

/// Joins a group by code (typed, pasted or scanned), then asks "Which one are
/// you?" when the group has unclaimed placeholders. Resolves to the joined
/// group's id, or null if dismissed.
Future<String?> showJoinGroupSheet(BuildContext context) async {
  final flow = _JoinFlow();
  final id = await showFamilyDrawer<String>(
    context,
    semanticsLabel: 'Join a group',
    steps: [
      FamilyDrawerStep(
        title: 'Join a group',
        builder: (context, c) => _CodeStep(flow: flow, controller: c),
        actions: (context, c) => _JoinActions(flow: flow, controller: c),
      ),
      FamilyDrawerStep(
        title: 'Which one are you?',
        builder: (context, c) => _ClaimStep(flow: flow, controller: c),
      ),
    ],
  );
  flow.dispose();
  return id;
}

/// Upper-cases as you type and drops everything that cannot be part of a code
/// (spaces, dashes), so a pasted "abc-def ghj" lands as `ABCDEFGHJ`.
class JoinCodeFormatter extends TextInputFormatter {
  const JoinCodeFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = normalizeJoinCode(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class _JoinFlow extends ChangeNotifier {
  String code = '';

  /// Bumped when a scan fills the code, so the field picks it up.
  int scans = 0;
  bool busy = false;
  String? error;
  String? joinedGroupId;
  List<GroupMemberRow> placeholders = const [];

  void update(VoidCallback f) {
    f();
    notifyListeners();
  }
}

Future<void> _submit(
  WidgetRef ref,
  _JoinFlow flow,
  FamilyDrawerController<String> c,
) async {
  final code = normalizeJoinCode(flow.code);
  if (!isCompleteJoinCode(code)) {
    flow.update(() => flow.error = 'Codes are $kJoinCodeLength characters');
    return;
  }
  flow.update(() {
    flow.busy = true;
    flow.error = null;
  });
  try {
    final gid = await ref.read(groupSyncServiceProvider).joinGroup(code);
    if (c.isClosed) return;
    if (gid == null) {
      flow.update(() {
        flow.busy = false;
        flow.error = 'No group with that code';
      });
      return;
    }
    final members = await ref.read(databaseProvider).groupMembersOnce(gid);
    if (c.isClosed) return;
    final open = [
      for (final m in members)
        if (m.userId == null && m.leftAt == null) m,
    ];
    AppHaptics.success();
    if (open.isEmpty) {
      c.close(gid);
      return;
    }
    flow.update(() {
      flow.busy = false;
      flow.joinedGroupId = gid;
      flow.placeholders = open;
    });
    c.next();
  } catch (e) {
    if (c.isClosed) return;
    flow.update(() {
      flow.busy = false;
      flow.error = _messageFor(e);
    });
  }
}

String _messageFor(Object e) {
  if (e is PostgrestException && e.code == 'PT429') {
    return 'Too many attempts, try in a few minutes';
  }
  if (e is StateError) return 'Sign in to join a group';
  return 'Couldn’t reach the server. Check your connection.';
}

class _CodeStep extends ConsumerStatefulWidget {
  const _CodeStep({required this.flow, required this.controller});
  final _JoinFlow flow;
  final FamilyDrawerController<String> controller;

  @override
  ConsumerState<_CodeStep> createState() => _CodeStepState();
}

class _CodeStepState extends ConsumerState<_CodeStep> {
  late final _code = TextEditingController(text: widget.flow.code);
  late int _scans = widget.flow.scans;

  @override
  void initState() {
    super.initState();
    widget.flow.addListener(_sync);
  }

  void _sync() {
    if (widget.flow.scans == _scans) return;
    _scans = widget.flow.scans;
    _code.text = widget.flow.code;
  }

  @override
  void dispose() {
    widget.flow.removeListener(_sync);
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final flow = widget.flow;
    return ListenableBuilder(
      listenable: flow,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Type the code a friend shared, or scan their QR.',
            style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _code,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            enableSuggestions: false,
            inputFormatters: const [JoinCodeFormatter()],
            textInputAction: TextInputAction.go,
            onChanged: (v) => flow.code = v,
            onSubmitted: (_) => _submit(ref, flow, widget.controller),
            style: AppTextStyles.title.copyWith(
              color: p.label,
              letterSpacing: AppSpacing.xs,
            ),
            decoration: InputDecoration(
              labelText: 'Join code',
              hintText: 'ABC DEF GHJ',
              errorText: flow.error,
            ),
          ),
        ],
      ),
    );
  }
}

class _JoinActions extends ConsumerWidget {
  const _JoinActions({required this.flow, required this.controller});
  final _JoinFlow flow;
  final FamilyDrawerController<String> controller;

  Future<void> _scan(BuildContext context, WidgetRef ref) async {
    final raw = await AppRoute.push<String>(context, const ScanPage());
    if (raw == null || controller.isClosed) return;
    final code = normalizeJoinCode(raw);
    flow.update(() {
      flow.code = code;
      flow.scans++;
    });
    if (isCompleteJoinCode(code)) await _submit(ref, flow, controller);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: flow,
    builder: (context, _) => Row(
      children: [
        Expanded(
          child: FillButton(
            label: 'Scan QR',
            icon: AppIcons.qrScanner,
            onPressed: flow.busy ? null : () => _scan(context, ref),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: InkButton(
            label: 'Join',
            onPressed: flow.busy ? null : () => _submit(ref, flow, controller),
          ),
        ),
      ],
    ),
  );
}

class _ClaimStep extends ConsumerWidget {
  const _ClaimStep({required this.flow, required this.controller});
  final _JoinFlow flow;
  final FamilyDrawerController<String> controller;

  Future<void> _claim(WidgetRef ref, GroupMemberRow? placeholder) async {
    final gid = flow.joinedGroupId!;
    if (placeholder != null) {
      final uid = ref.read(currentUserIdProvider);
      if (uid != null) {
        flow.update(() => flow.busy = true);
        await ref
            .read(databaseProvider)
            .claimPlaceholder(placeholderId: placeholder.id, myUserId: uid);
        AppHaptics.success();
        ref
            .read(groupSyncServiceProvider)
            .drain(force: true)
            .then<void>((_) {}, onError: (_) {});
      }
    }
    controller.close(gid);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: flow,
    builder: (context, _) => ClaimPlaceholderStep(
      placeholders: flow.placeholders,
      busy: flow.busy,
      onPick: (m) => _claim(ref, m),
    ),
  );
}

/// "Which one are you?" Shown only when the group has people who were added
/// by name and have not claimed it yet.
class ClaimPlaceholderStep extends StatelessWidget {
  const ClaimPlaceholderStep({
    super.key,
    required this.placeholders,
    required this.onPick,
    this.busy = false,
  });

  final List<GroupMemberRow> placeholders;

  /// A placeholder to claim, or null for "I'm new".
  final void Function(GroupMemberRow? placeholder) onPick;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'These people were added by name. Pick yourself to take over their expenses.',
          style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
        ),
        const SizedBox(height: AppSpacing.md),
        GroupedSection(
          margin: EdgeInsets.zero,
          children: [
            for (final m in placeholders)
              AppListRow(
                leading: MonogramAvatar(name: m.displayName, semanticLabel: ''),
                title: m.displayName,
                showChevron: true,
                onTap: busy ? null : () => onPick(m),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        FillButton(
          label: 'I’m new',
          onPressed: busy ? null : () => onPick(null),
        ),
      ],
    );
  }
}
