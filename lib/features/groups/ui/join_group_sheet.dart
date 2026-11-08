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
import '../../shared/app_sheet.dart';
import '../data/group_providers.dart';
import '../data/join_code.dart';
import 'scan_page.dart';

/// Resolves to the joined group's id, or null if dismissed.
Future<String?> showJoinGroupSheet(BuildContext context) =>
    AppSheet.show<String>(context, builder: (_) => const JoinGroupSheet());

/// Upper-cases as you type and drops everything that cannot be part of a code
/// (spaces, dashes), so a pasted "abc-def ghj" lands as `ABCDEFGHJ`.
class JoinCodeFormatter extends TextInputFormatter {
  const JoinCodeFormatter();

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final text = normalizeJoinCode(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

class JoinGroupSheet extends ConsumerStatefulWidget {
  const JoinGroupSheet({super.key});

  @override
  ConsumerState<JoinGroupSheet> createState() => _JoinGroupSheetState();
}

class _JoinGroupSheetState extends ConsumerState<JoinGroupSheet> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  /// Set once the join succeeded and the group has people to claim.
  String? _joinedGroupId;
  List<GroupMemberRow> _placeholders = const [];

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final raw = await AppRoute.push<String>(context, const ScanPage());
    if (raw == null || !mounted) return;
    final code = normalizeJoinCode(raw);
    _code.text = code;
    if (isCompleteJoinCode(code)) _submit();
  }

  Future<void> _submit() async {
    final code = normalizeJoinCode(_code.text);
    if (!isCompleteJoinCode(code)) {
      setState(() => _error = 'Codes are $kJoinCodeLength characters');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final gid = await ref.read(groupSyncServiceProvider).joinGroup(code);
      if (!mounted) return;
      if (gid == null) {
        setState(() {
          _busy = false;
          _error = 'No group with that code';
        });
        return;
      }
      final members =
          await ref.read(databaseProvider).watchGroupMembers(gid).first;
      if (!mounted) return;
      final open = [
        for (final m in members)
          if (m.userId == null && m.leftAt == null) m,
      ];
      AppHaptics.success();
      if (open.isEmpty) {
        Navigator.of(context).pop(gid);
        return;
      }
      setState(() {
        _busy = false;
        _joinedGroupId = gid;
        _placeholders = open;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _messageFor(e);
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

  Future<void> _claim(GroupMemberRow? placeholder) async {
    final gid = _joinedGroupId!;
    if (placeholder != null) {
      final uid = ref.read(currentUserIdProvider);
      if (uid != null) {
        setState(() => _busy = true);
        await ref
            .read(databaseProvider)
            .claimPlaceholder(placeholderId: placeholder.id, myUserId: uid);
        AppHaptics.success();
        ref.read(groupSyncServiceProvider).drain(force: true);
      }
    }
    if (mounted) Navigator.of(context).pop(gid);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          AppSpacing.xl, AppSpacing.xs, AppSpacing.xl, AppSpacing.xl + bottom),
      child: _joinedGroupId != null
          ? ClaimPlaceholderStep(
              placeholders: _placeholders,
              busy: _busy,
              onPick: _claim,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Join a group',
                    style: AppTextStyles.title.copyWith(color: p.label)),
                const SizedBox(height: AppSpacing.lg),
                TextField(
                  controller: _code,
                  autofocus: true,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  enableSuggestions: false,
                  inputFormatters: const [JoinCodeFormatter()],
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _submit(),
                  style: AppTextStyles.title
                      .copyWith(color: p.label, letterSpacing: 3),
                  decoration: InputDecoration(
                    labelText: 'Join code',
                    hintText: 'ABC DEF GHJ',
                    errorText: _error,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                      minimumSize: const Size(0, AppSpacing.tapTarget),
                    ),
                    onPressed: _busy ? null : _submit,
                    child: const Text('Join'),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                SizedBox(
                  width: double.infinity,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                        minimumSize: const Size(0, AppSpacing.tapTarget)),
                    onPressed: _busy ? null : _scan,
                    icon: const Icon(AppIcons.qrScanner),
                    label: const Text('Scan QR'),
                  ),
                ),
              ],
            ),
    );
  }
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
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Which one are you?',
            style: AppTextStyles.title.copyWith(color: p.label)),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'These people were added by name. Pick yourself to take over their expenses.',
          style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
        ),
        const SizedBox(height: AppSpacing.lg),
        for (final m in placeholders)
          ListTile(
            contentPadding: EdgeInsets.zero,
            minVerticalPadding: AppSpacing.sm,
            leading: const Icon(AppIcons.person),
            title: Text(m.displayName),
            trailing: const Icon(AppIcons.chevron),
            enabled: !busy,
            onTap: () => onPick(m),
          ),
        const SizedBox(height: AppSpacing.sm),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, AppSpacing.tapTarget)),
            onPressed: busy ? null : () => onPick(null),
            child: const Text('I’m new'),
          ),
        ),
      ],
    );
  }
}
