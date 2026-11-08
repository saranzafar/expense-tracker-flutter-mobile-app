import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme.dart';

const kCodeLength = 6;

/// Six boxes for a one-time code, driven by ONE hidden text field.
///
/// Six separate fields need fragile focus juggling (and a soft keyboard sends
/// no key event for backspace on an empty field). One field gets paste, SMS
/// autofill and backspace right for free: the "active" box is simply the one at
/// the end of the text, so backspace steps left by construction.
class CodeBoxes extends StatefulWidget {
  const CodeBoxes({
    super.key,
    required this.onChanged,
    this.onCompleted,
    this.enabled = true,
    this.hasError = false,
  });

  /// Called with the digits typed so far (0 to 6 of them).
  final ValueChanged<String> onChanged;

  /// Called once when the sixth digit lands.
  final ValueChanged<String>? onCompleted;
  final bool enabled;
  final bool hasError;

  @override
  State<CodeBoxes> createState() => _CodeBoxesState();
}

class _CodeBoxesState extends State<CodeBoxes> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
    _focus.addListener(() => setState(() {}));
  }

  @override
  void didUpdateWidget(CodeBoxes oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Disabling the field (while a resend or verify is in flight) drops its
    // focus, and re-enabling does not restore it — the keyboard stayed down
    // and typed digits went nowhere until the user tapped the boxes again.
    // After the frame, because right now the inner TextField hasn't rebuilt
    // yet: it is still disabled, and a disabled field ignores the request.
    if (!oldWidget.enabled && widget.enabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.enabled) _focus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed(String value) {
    widget.onChanged(value);
    if (value.length == kCodeLength) widget.onCompleted?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final text = _controller.text;
    final active = _focus.hasFocus && text.length < kCodeLength
        ? text.length
        : (_focus.hasFocus ? kCodeLength - 1 : -1);

    return Semantics(
      label: 'Verification code, $kCodeLength digits',
      textField: true,
      child: Stack(
        children: [
          Row(
            children: [
              for (var i = 0; i < kCodeLength; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _Box(
                    key: ValueKey(i == active ? 'code-box-active' : 'code-box-$i'),
                    char: i < text.length ? text[i] : '',
                    active: i == active,
                    error: widget.hasError,
                  ),
                ),
              ],
            ],
          ),
          // The real input. Invisible, but it must keep its full size: a
          // zero-sized field can't be focused or hit-tested, so a tap on the
          // boxes would do nothing.
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                enabled: widget.enabled,
                autofocus: true,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                enableInteractiveSelection: false,
                showCursor: false,
                inputFormatters: [_DigitsOnly(kCodeLength)],
                onChanged: _changed,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Keeps digits only, so a pasted "123 456" or "123-456" becomes `123456`, and
/// truncates at [max] so an over-long paste still fills exactly six.
class _DigitsOnly extends TextInputFormatter {
  _DigitsOnly(this.max);
  final int max;

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > max) digits = digits.substring(0, max);
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({
    super.key,
    required this.char,
    required this.active,
    required this.error,
  });

  final String char;
  final bool active;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final border = error
        ? p.dangerContent
        : active
            ? p.accent
            : context.hairline;
    return Container(
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: context.cardSurface,
        borderRadius: BorderRadius.circular(AppRadii.inner),
        border: Border.all(color: border, width: active ? 2 : 1),
      ),
      child: Text(char,
          style: AppTextStyles.title.copyWith(color: context.ink)),
    );
  }
}
