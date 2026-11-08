import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/currency.dart';
import '../../../core/icons.dart';
import '../../../core/money_input.dart';
import '../../../core/split.dart';
import '../../../core/theme.dart';
import '../../shared/app_sheet.dart';
import '../../shared/pill_chip.dart';

/// How an expense is divided. `name` is the wire value of
/// `group_expenses.split_mode`.
enum SplitMode {
  equal('Equal'),
  exact('Exact'),
  percent('%'),
  shares('Shares');

  const SplitMode(this.label);
  final String label;
}

/// A group member as the split UI needs them.
class SplitMember {
  const SplitMember(this.id, this.name, {this.isMe = false});
  final String id;
  final String name;
  final bool isMe;
}

/// What the user chose, before it is turned into shares. [values] is per mode:
/// exact = minor units, percent = basis points, shares = whole shares. Unused
/// for [SplitMode.equal], where [included] is the whole story.
class SplitDraft {
  const SplitDraft({
    this.mode = SplitMode.equal,
    this.included = const {},
    this.values = const {},
  });

  factory SplitDraft.equal(Iterable<String> memberIds) =>
      SplitDraft(included: Set.of(memberIds));

  final SplitMode mode;
  final Set<String> included;
  final Map<String, int> values;

  SplitRule toRule() => switch (mode) {
        SplitMode.equal => EqualSplit(included),
        SplitMode.exact => ExactSplit(values),
        SplitMode.percent => PercentSplit(values),
        SplitMode.shares => SharesSplit(values),
      };

  /// percent / shares inputs, kept on the expense so it can be re-edited.
  Map<String, double>? get weights =>
      (mode == SplitMode.percent || mode == SplitMode.shares)
          ? {
              for (final e in values.entries)
                if (e.value > 0) e.key: e.value.toDouble(),
            }
          : null;

  /// Shares for [totalMinor], or the reason there are none.
  SplitResult evaluate(int totalMinor) {
    if (totalMinor <= 0) return const SplitResult.needsAmount();
    try {
      return SplitResult.ok(computeShares(totalMinor, toRule()));
    } on SplitError catch (e) {
      return SplitResult.error(e);
    }
  }
}

class SplitResult {
  const SplitResult.ok(Map<String, int> this.shares)
      : error = null,
        needsAmount = false;
  const SplitResult.error(SplitError this.error)
      : shares = null,
        needsAmount = false;
  const SplitResult.needsAmount()
      : shares = null,
        error = null,
        needsAmount = true;

  final Map<String, int>? shares;
  final SplitError? error;
  final bool needsAmount;
  bool get isOk => shares != null;
}

String _percent(int bp) {
  final whole = bp ~/ 100;
  final frac = bp % 100;
  return frac == 0
      ? '$whole%'
      : '$whole.${frac.toString().padLeft(2, '0')}%';
}

/// One-line explanation for a failed or pending split. Shared by the sheet
/// footer and the form's summary.
String splitProblemText(SplitResult r, SplitDraft draft, CurrencyOption c) {
  if (r.needsAmount) return 'Enter the amount first';
  final e = r.error!;
  switch (e.kind) {
    case SplitErrorKind.exactMismatch:
      final d = e.diffMinor ?? 0;
      return d >= 0
          ? '${formatMoney(d, c)} left to assign'
          : '${formatMoney(-d, c)} over';
    case SplitErrorKind.percentNotHundred:
      final sum = draft.values.values.fold(0, (a, b) => a + b);
      final d = 10000 - sum;
      return d >= 0
          ? '${_percent(d)} left to assign'
          : '${_percent(-d)} over';
    case SplitErrorKind.noMembers:
      return 'Pick at least one person';
    case SplitErrorKind.zeroWeights:
      return 'Give at least one person a share';
    case SplitErrorKind.negativeTotal:
    case SplitErrorKind.negativeValue:
    case SplitErrorKind.overflow:
      return e.message;
  }
}

/// Opens the editor. Returns the confirmed draft, or null when dismissed.
Future<SplitDraft?> showSplitEditor(
  BuildContext context, {
  required int totalMinor,
  required List<SplitMember> members,
  required CurrencyOption currency,
  required SplitDraft initial,
}) =>
    AppSheet.show<SplitDraft>(
      context,
      builder: (_) => SplitEditorSheet(
        totalMinor: totalMinor,
        members: members,
        currency: currency,
        initial: initial,
      ),
    );

class SplitEditorSheet extends StatefulWidget {
  const SplitEditorSheet({
    super.key,
    required this.totalMinor,
    required this.members,
    required this.currency,
    required this.initial,
  });

  final int totalMinor;
  final List<SplitMember> members;
  final CurrencyOption currency;
  final SplitDraft initial;

  @override
  State<SplitEditorSheet> createState() => _SplitEditorSheetState();
}

class _SplitEditorSheetState extends State<SplitEditorSheet> {
  late SplitMode _mode;
  late Set<String> _included;

  /// Typed values per mode, so flipping tabs and back loses nothing.
  final Map<SplitMode, Map<String, int>> _values = {};

  /// Percent is typed with two decimals ("33.33"), stored as basis points.
  static final _twoDecimals = currencyByCode('USD');

  @override
  void initState() {
    super.initState();
    _mode = widget.initial.mode;
    _included = Set.of(widget.initial.included);
    if (_included.isEmpty && widget.initial.mode == SplitMode.equal) {
      _included = {for (final m in widget.members) m.id};
    }
    if (widget.initial.mode != SplitMode.equal) {
      _values[_mode] = Map.of(widget.initial.values);
    }
  }

  SplitDraft get _draft => SplitDraft(
        mode: _mode,
        included: _included,
        values: _mode == SplitMode.equal ? const {} : (_values[_mode] ?? {}),
      );

  /// First visit to a mode: start from an even split so the user adjusts
  /// numbers instead of typing them all.
  void _setMode(SplitMode m) {
    if (m == _mode) return;
    final ids = (_mode == SplitMode.equal
            ? _included
            : (_values[_mode] ?? {}).entries
                .where((e) => e.value > 0)
                .map((e) => e.key)
                .toSet())
        .toList();
    final seedIds = ids.isEmpty ? widget.members.map((x) => x.id).toList() : ids;
    if (m != SplitMode.equal && _values[m] == null) {
      switch (m) {
        case SplitMode.exact:
          _values[m] = widget.totalMinor > 0
              ? computeShares(widget.totalMinor, EqualSplit(seedIds.toSet()))
              : {};
        case SplitMode.percent:
          _values[m] = computeShares(10000, EqualSplit(seedIds.toSet()));
        case SplitMode.shares:
          _values[m] = {for (final id in seedIds) id: 1};
        case SplitMode.equal:
          break;
      }
    }
    if (m == SplitMode.equal && _included.isEmpty) {
      _included = seedIds.toSet();
    }
    setState(() => _mode = m);
  }

  void _setValue(String id, int v) {
    setState(() => (_values[_mode] ??= {})[id] = v);
  }

  int _parse(String text) => switch (_mode) {
        SplitMode.exact => parseMoneyMinor(text, widget.currency) ?? 0,
        SplitMode.percent => parseMoneyMinor(text, _twoDecimals) ?? 0,
        _ => int.tryParse(text.trim()) ?? 0,
      };

  String _initialText(int v) {
    if (v == 0) return '';
    return switch (_mode) {
      SplitMode.exact => minorToInputText(v, widget.currency),
      SplitMode.percent => minorToInputText(v, _twoDecimals),
      _ => '$v',
    };
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final result = draft.evaluate(widget.totalMinor);
    final currency = widget.currency;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: Text('Split',
                  style: AppTextStyles.headline.copyWith(color: context.ink)),
            ),
            const SizedBox(height: AppSpacing.md),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: Row(
                children: [
                  for (final m in SplitMode.values) ...[
                    PillChip(
                      size: PillSize.compact,
                      label: m.label,
                      selected: _mode == m,
                      onTap: () => _setMode(m),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                children: [
                  for (final m in widget.members)
                    _mode == SplitMode.equal
                        ? _EqualRow(
                            member: m,
                            checked: _included.contains(m.id),
                            share: result.shares?[m.id],
                            currency: currency,
                            onChanged: (on) => setState(() {
                              on ? _included.add(m.id) : _included.remove(m.id);
                            }),
                          )
                        : _ValueRow(
                            // Key by mode so a tab flip rebuilds the field with
                            // that mode's text instead of reusing stale state.
                            key: ValueKey('${_mode.name}-${m.id}'),
                            member: m,
                            mode: _mode,
                            currency: currency,
                            initialText:
                                _initialText(_values[_mode]?[m.id] ?? 0),
                            onChanged: (t) => _setValue(m.id, _parse(t)),
                          ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Row(
                        children: [
                          Icon(
                            result.isOk ? AppIcons.checkCircle : AppIcons.info,
                            size: AppIconSize.dense,
                            color: result.isOk
                                ? context.palette.accentContent
                                : context.palette.dangerContent,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              result.isOk
                                  ? 'Adds up'
                                  : splitProblemText(result, draft, currency),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.body.copyWith(
                                color: result.isOk
                                    ? context.palette.accentContent
                                    : context.palette.dangerContent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      // The theme's button is full-width; in a Row it must not be.
                      minimumSize: const Size(_kDoneMinWidth, _kDoneHeight),
                      backgroundColor: context.palette.accent,
                      foregroundColor: context.palette.onAccent,
                    ),
                    onPressed:
                        result.isOk ? () => Navigator.of(context).pop(draft) : null,
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
        ),
      ),
    );
  }
}

const double _kDoneMinWidth = 96;
const double _kDoneHeight = 48;

String _label(SplitMember m) => m.isMe ? '${m.name} (you)' : m.name;

class _EqualRow extends StatelessWidget {
  const _EqualRow({
    required this.member,
    required this.checked,
    required this.share,
    required this.currency,
    required this.onChanged,
  });
  final SplitMember member;
  final bool checked;
  final int? share;
  final CurrencyOption currency;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      value: checked,
      onChanged: (v) => onChanged(v ?? false),
      title: Text(_label(member),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.body.copyWith(color: context.ink)),
      secondary: share == null || !checked
          ? null
          : Text(formatMoney(share!, currency),
              style: AppTextStyles.body.copyWith(color: context.inkMuted)),
    );
  }
}

/// Width of the numeric field. A fixed box so names get the rest of the row.
const double _kValueFieldWidth = 120;

class _ValueRow extends StatelessWidget {
  const _ValueRow({
    super.key,
    required this.member,
    required this.mode,
    required this.currency,
    required this.initialText,
    required this.onChanged,
  });
  final SplitMember member;
  final SplitMode mode;
  final CurrencyOption currency;
  final String initialText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final suffix = switch (mode) {
      SplitMode.percent => '%',
      SplitMode.shares => 'x',
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(_label(member),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.body.copyWith(color: context.ink)),
          ),
          const SizedBox(width: AppSpacing.md),
          SizedBox(
            width: _kValueFieldWidth,
            child: TextFormField(
              initialValue: initialText,
              textAlign: TextAlign.end,
              onChanged: onChanged,
              keyboardType: mode == SplitMode.shares
                  ? const TextInputType.numberWithOptions(decimal: false)
                  : const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: mode == SplitMode.shares
                  ? [FilteringTextInputFormatter.digitsOnly]
                  : moneyInputFormatters(
                      mode == SplitMode.percent
                          ? currencyByCode('USD')
                          : currency),
              decoration: InputDecoration(
                hintText: '0',
                isDense: true,
                suffixText: suffix,
                prefixText: mode == SplitMode.exact ? '${currency.symbol} ' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
