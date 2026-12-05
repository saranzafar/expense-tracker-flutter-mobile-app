import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../../core/motion.dart';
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
    // The next cell is marked whenever the field can take input, not only
    // while it holds focus: the keyboard can be down (or focus not yet
    // granted when the step opens) and the user still needs to see where a
    // digit will go.
    final active = widget.enabled
        ? (text.length < kCodeLength ? text.length : kCodeLength - 1)
        : -1;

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
                  // A stable key per slot keeps each box's pop animation
                  // alive while the "active" marker moves along the row.
                  child: _Box(
                    key: ValueKey('code-box-slot-$i'),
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
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.length > max) digits = digits.substring(0, max);
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}

/// Height of one code cell. Square-ish at six across a phone width.
const double _kBoxHeight = 56;

/// Scale a cell starts its pop from when a digit lands in it; the pop spring
/// overshoots slightly past 1 and settles.
const double _kPopFrom = 0.86;

/// Ring weight of the active (and error) cell.
const double _kRingWidth = 1.5;

class _Box extends StatefulWidget {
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
  State<_Box> createState() => _BoxState();
}

class _BoxState extends State<_Box> with SingleTickerProviderStateMixin {
  /// The cell's scale. Unbounded: the pop spring overshoots past 1.
  late final AnimationController _scale = AnimationController.unbounded(
    vsync: this,
    value: 1,
  );

  @override
  void didUpdateWidget(_Box old) {
    super.didUpdateWidget(old);
    // Pop only when a digit lands in an empty cell: a paste fills all six at
    // once and they pop together, which reads as "accepted"; backspace and
    // an unchanged rebuild do nothing.
    if (old.char.isEmpty &&
        widget.char.isNotEmpty &&
        !MediaQuery.disableAnimationsOf(context)) {
      _scale
        ..value = _kPopFrom
        ..animateWith(SpringSimulation(AppSprings.pop, _kPopFrom, 1, 0))
        // The spring stops within its tolerance, a hair short of 1; land
        // exactly so a settled cell is never resampled.
        .whenCompleteOrCancel(() {
          if (mounted && !_scale.isAnimating) _scale.value = 1;
        });
    }
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final ring = widget.error
        ? p.negative
        : widget.active
        ? p.label
        // Not p.fill: on a raised sheet in dark the cell fill is ~1.05:1
        // against the sheet, so a fill-coloured ring left no edge at all.
        : p.labelTertiary;
    return ScaleTransition(
      scale: _scale,
      child: AnimatedContainer(
        // The test harness finds the active cell by this key.
        key: widget.active ? const ValueKey('code-box-active') : null,
        duration: AppMotion.fast,
        curve: AppMotion.enter,
        height: _kBoxHeight,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: p.fill,
          borderRadius: BorderRadius.circular(AppRadii.inner),
          border: Border.all(color: ring, width: _kRingWidth),
        ),
        child: Text(
          widget.char,
          style: AppTextStyles.title.copyWith(color: p.label),
        ),
      ),
    );
  }
}
