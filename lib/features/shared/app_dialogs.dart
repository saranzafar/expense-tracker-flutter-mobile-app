import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/theme.dart';

/// Asks for a single line of text.
///
/// Replaces the near-identical "type a name" dialogs. The controller is owned
/// by [_PromptDialog]'s state: created once, and disposed in `State.dispose`,
/// which only runs once the route has finished its close animation and the
/// field is gone. (Disposing the moment the dialog *future* completes is what
/// causes the `_dependents.isEmpty is not true` crash documented in
/// `record_form_page` — the field is still on screen for ~200ms after that.)
Future<String?> promptForText(
  BuildContext context, {
  required String title,
  String? initial,
  String? hint,
  String confirmLabel = 'Save',
  int maxLength = 60,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _PromptDialog(
      title: title,
      initial: initial ?? '',
      hint: hint,
      confirmLabel: confirmLabel,
      maxLength: maxLength,
    ),
  );
}

class _PromptDialog extends StatefulWidget {
  const _PromptDialog({
    required this.title,
    required this.initial,
    required this.hint,
    required this.confirmLabel,
    required this.maxLength,
  });

  final String title;
  final String initial;
  final String? hint;
  final String confirmLabel;
  final int maxLength;

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _canSubmit => _controller.text.trim().isNotEmpty;

  void _submit() {
    if (_canSubmit) Navigator.pop(context, _controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AlertDialog(
      backgroundColor: p.raised,
      surfaceTintColor: p.raised,
      title: Text(widget.title),
      titleTextStyle: AppTextStyles.title.copyWith(color: p.label),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: widget.maxLength,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(hintText: widget.hint, counterText: ''),
        // Rebuild only to re-evaluate the enabled state of the confirm button.
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          style: _dialogButton(p, p.labelSecondary),
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          style: _dialogButton(p, p.label),
          // Disabled rather than silently accepting blank input.
          onPressed: _canSubmit ? _submit : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// Tells the user something they must read before they can act (a refused
/// action, say). A dialog, not an island pill: the pill leaves after a few
/// seconds.
Future<void> showAppMessage(
  BuildContext context, {
  required String title,
  required String message,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      final p = ctx.palette;
      return AlertDialog(
        backgroundColor: p.raised,
        surfaceTintColor: p.raised,
        title: Text(title),
        titleTextStyle: AppTextStyles.title.copyWith(color: p.label),
        contentTextStyle: AppTextStyles.rowTitle
            .copyWith(color: p.labelSecondary, fontWeight: FontWeight.w400),
        content: Text(message),
        actions: [
          TextButton(
            style: _dialogButton(p, p.label),
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      );
    },
  );
}

/// Confirms something irreversible. The one place a destructive haptic fires.
Future<bool> confirmDestructive(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = 'Delete',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) {
      final p = ctx.palette;
      return AlertDialog(
        backgroundColor: p.raised,
        surfaceTintColor: p.raised,
        title: Text(title),
        titleTextStyle: AppTextStyles.title.copyWith(color: p.label),
        contentTextStyle:
            AppTextStyles.rowTitle.copyWith(color: p.labelSecondary, fontWeight: FontWeight.w400),
        content: message == null ? null : Text(message),
        actions: [
          TextButton(
            style: _dialogButton(p, p.label),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            // Destructive is the one meaning red carries besides "you owe".
            style: _dialogButton(p, p.negative),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  if (ok == true) AppHaptics.warning();
  return ok ?? false;
}

/// Dialog actions: text only, in the r3 button style, at least 48dp tall.
ButtonStyle _dialogButton(AppPalette p, Color color) => TextButton.styleFrom(
      foregroundColor: color,
      disabledForegroundColor: p.labelTertiary,
      textStyle: AppTextStyles.button,
      minimumSize: const Size(AppSpacing.tapTarget, AppSpacing.tapTarget),
    );
