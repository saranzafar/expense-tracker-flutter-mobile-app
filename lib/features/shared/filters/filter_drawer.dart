import 'package:flutter/material.dart';

import '../../../core/haptics.dart';
import '../../../core/theme.dart';
import '../family_drawer.dart';

/// Opens a tab's filter drawer and completes with the applied value, or null
/// when it was dismissed (nothing changes then).
///
/// The draft lives in a notifier, so tapping chips never touches a provider:
/// the list behind only reacts once, on Apply. [reset] is what "Reset" puts
/// back, and also what disables it when the draft already equals it.
///
/// [sections] draws the body from the draft; call its second argument with the
/// new draft to change it.
Future<T?> showFilterDrawer<T>(
  BuildContext context, {
  required String title,
  required T initial,
  required T reset,
  required Widget Function(
    BuildContext context,
    T draft,
    ValueChanged<T> onChanged,
  )
  sections,
  T Function(T draft)? finalize,
}) {
  // Deliberately not disposed: the card is still on screen while it animates
  // out, and a disposed notifier throws when its listener detaches.
  final draft = ValueNotifier<T>(initial);
  return showFamilyDrawer<T>(
    context,
    semanticsLabel: title,
    steps: [
      FamilyDrawerStep<T>(
        title: title,
        builder: (context, c) => ValueListenableBuilder<T>(
          valueListenable: draft,
          builder: (context, value, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              sections(context, value, (next) => draft.value = next),
            ],
          ),
        ),
        actions: (context, c) => ValueListenableBuilder<T>(
          valueListenable: draft,
          builder: (context, value, _) => Row(
            children: [
              Expanded(
                child: _DrawerButton(
                  label: 'Reset',
                  primary: false,
                  onPressed: value == reset
                      ? null
                      : () {
                          AppHaptics.selection();
                          draft.value = reset;
                        },
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                flex: 2,
                child: _DrawerButton(
                  label: 'Apply',
                  primary: true,
                  onPressed: () =>
                      c.close(finalize == null ? value : finalize(value)),
                ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _DrawerButton extends StatelessWidget {
  const _DrawerButton({
    required this.label,
    required this.primary,
    required this.onPressed,
  });

  final String label;
  final bool primary;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bg = primary ? p.label : p.fill;
    final fg = primary ? p.onLabel : p.label;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        disabledBackgroundColor: p.fill,
        disabledForegroundColor: p.labelTertiary,
        minimumSize: const Size.fromHeight(AppSpacing.tapTarget),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.inner),
        ),
        elevation: 0,
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: AppTextStyles.button.copyWith(color: onPressed == null ? p.labelTertiary : fg),
      ),
    );
  }
}
