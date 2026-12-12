import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/currency.dart';
import '../../../core/icons.dart';
import '../../../core/money_input.dart';
import '../../../core/split.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/sliding_segment.dart';
import '../../shared/family_drawer.dart';
import '../../shared/monogram_avatar.dart';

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

  /// Shares for [totalMinor], or the reason there are none. [stepMinor] is
  /// `splitStepMinor(currency)`, so zero-decimal currencies split in whole
  /// units.
  SplitResult evaluate(int totalMinor, {int stepMinor = 1}) {
    if (totalMinor <= 0) return const SplitResult.needsAmount();
    try {
      return SplitResult.ok(
        computeShares(totalMinor, toRule(), stepMinor: stepMinor),
      );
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

/// Opens the editor on its own (a one-step drawer). Returns the confirmed
/// draft, or null when dismissed. The record form embeds [SplitEditor]
/// directly instead.
Future<SplitDraft?> showSplitEditor(
  BuildContext context, {
  required int totalMinor,
  required List<SplitMember> members,
  required CurrencyOption currency,
  required SplitDraft initial,
}) =>
    showFamilyDrawer<SplitDraft>(
      context,
      steps: [
        FamilyDrawerStep<SplitDraft>(
          title: 'Split',
          builder: (_, controller) => SplitEditorSheet(
            totalMinor: totalMinor,
            members: members,
            currency: currency,
            initial: initial,
            onDone: controller.close,
          ),
        ),
      ],
    );

/// [SplitEditor] plus its own "Adds up" line and a Done button: the body of
/// [showSplitEditor].
class SplitEditorSheet extends StatefulWidget {
  const SplitEditorSheet({
    super.key,
    required this.totalMinor,
    required this.members,
    required this.currency,
    required this.initial,
    this.onDone,
  });

  final int totalMinor;
  final List<SplitMember> members;
  final CurrencyOption currency;
  final SplitDraft initial;

  /// Defaults to popping the enclosing route with the draft.
  final ValueChanged<SplitDraft>? onDone;

  @override
  State<SplitEditorSheet> createState() => _SplitEditorSheetState();
}

class _SplitEditorSheetState extends State<SplitEditorSheet> {
  late SplitDraft _draft = widget.initial.mode == SplitMode.equal &&
          widget.initial.included.isEmpty
      ? SplitDraft.equal(widget.members.map((m) => m.id))
      : widget.initial;

  @override
  Widget build(BuildContext context) {
    final result = _draft.evaluate(
      widget.totalMinor,
      stepMinor: splitStepMinor(widget.currency),
    );
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SplitEditor(
          totalMinor: widget.totalMinor,
          members: widget.members,
          currency: widget.currency,
          draft: _draft,
          onChanged: (d) => setState(() => _draft = d),
        ),
        const SizedBox(height: AppSpacing.lg),
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Row(
                  children: [
                    // The icon carries the meaning too, never colour alone.
                    Icon(
                      result.isOk ? AppIcons.checkCircle : AppIcons.info,
                      size: AppIconSize.dense,
                      color: result.isOk ? p.label : p.negative,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        result.isOk
                            ? 'Adds up'
                            : splitProblemText(result, _draft, widget.currency),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.rowTitle.copyWith(
                            color: result.isOk ? p.label : p.negative),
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
                minimumSize: const Size(_kDoneMinWidth, AppSpacing.tapTarget),
                backgroundColor: p.primary,
                foregroundColor: p.onPrimary,
              ),
              onPressed: result.isOk
                  ? () => (widget.onDone ??
                      (d) => Navigator.of(context).pop(d))(_draft)
                  : null,
              child: const Text('Done'),
            ),
          ],
        ),
      ],
    );
  }
}

const double _kDoneMinWidth = 96;

/// Avatar size in the member strip, and the width each member gets.
const double _kAvatar = 44;
const double _kStripItemWidth = 68;

/// Height of the proportion bar.
const double _kBarHeight = 8;

/// The highest weight a tap cycles to in Shares mode before going back to 0.
const int _kMaxTapShares = 4;

/// Ink opacities for the proportion bar segments, cycled (brief §6).
const List<double> _kBarAlphas = [1, 0.6, 0.38, 0.22];

/// Order of the mode segments (brief §6). The enum order is untouched: its
/// names are wire values.
const List<SplitMode> _kModeOrder = [
  SplitMode.equal,
  SplitMode.shares,
  SplitMode.exact,
  SplitMode.percent,
];

/// Percent is typed with two decimals ("33.33"), stored as basis points.
final CurrencyOption _twoDecimals = currencyByCode('USD');

/// The split, inline: Equal / Shares / Exact / % segment, an avatar strip
/// with each person's live share, value fields for Exact and %, and a
/// proportion bar.
///
/// Controlled: [draft] is the truth and every change goes out through
/// [onChanged]. It only remembers the values typed in modes you've left, so
/// flipping Equal → Exact → Equal → Exact loses nothing.
///
/// Tapping an avatar: Equal toggles the person in or out; Shares cycles their
/// weight 0 → 1 → … → $_kMaxTapShares → 0; Exact and % give them whatever is
/// left to assign, or take theirs back to zero.
class SplitEditor extends StatefulWidget {
  const SplitEditor({
    super.key,
    required this.totalMinor,
    required this.members,
    required this.currency,
    required this.draft,
    required this.onChanged,
  });

  final int totalMinor;
  final List<SplitMember> members;
  final CurrencyOption currency;
  final SplitDraft draft;
  final ValueChanged<SplitDraft> onChanged;

  @override
  State<SplitEditor> createState() => _SplitEditorState();
}

class _SplitEditorState extends State<SplitEditor> {
  /// Values of the modes not currently shown.
  final Map<SplitMode, Map<String, int>> _memory = {};

  /// Bumped when a tap (not typing) changes someone's value, so their field
  /// is rebuilt with the new text.
  final Map<String, int> _rev = {};

  /// The last draft sent out, until the parent hands it back. Two taps in one
  /// frame must build on each other, not both on the stale [widget.draft].
  SplitDraft? _sent;

  SplitDraft get _d => _sent ?? widget.draft;

  @override
  void didUpdateWidget(covariant SplitEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sent = null;
  }

  void _emit(SplitDraft d) {
    _sent = d;
    widget.onChanged(d);
  }

  /// First visit to a mode starts from an even split, so the user adjusts
  /// numbers instead of typing them all.
  void _setMode(SplitMode m) {
    final d = _d;
    if (m == d.mode) return;
    if (d.mode != SplitMode.equal) _memory[d.mode] = Map.of(d.values);
    final ids = (d.mode == SplitMode.equal
            ? d.included
            : d.values.entries
                .where((e) => e.value > 0)
                .map((e) => e.key)
                .toSet())
        .toList();
    final seed =
        (ids.isEmpty ? widget.members.map((x) => x.id) : ids).toSet();
    var included = d.included;
    var values = const <String, int>{};
    switch (m) {
      case SplitMode.equal:
        if (included.isEmpty) included = seed;
      case SplitMode.exact:
        values = _memory[m] ??
            (widget.totalMinor > 0
                ? computeShares(
                    widget.totalMinor,
                    EqualSplit(seed),
                    stepMinor: splitStepMinor(widget.currency),
                  )
                : {});
      case SplitMode.percent:
        values = _memory[m] ?? computeShares(10000, EqualSplit(seed));
      case SplitMode.shares:
        values = _memory[m] ?? {for (final id in seed) id: 1};
    }
    _emit(SplitDraft(mode: m, included: included, values: values));
  }

  void _setValue(String id, int v) => _emit(SplitDraft(
        mode: _d.mode,
        included: _d.included,
        values: {..._d.values, id: v},
      ));

  void _tap(String id) {
    final d = _d;
    switch (d.mode) {
      case SplitMode.equal:
        final next = Set.of(d.included);
        next.contains(id) ? next.remove(id) : next.add(id);
        _emit(SplitDraft(mode: d.mode, included: next, values: d.values));
      case SplitMode.shares:
        final w = d.values[id] ?? 0;
        _setValue(id, w >= _kMaxTapShares ? 0 : w + 1);
      case SplitMode.exact || SplitMode.percent:
        final whole =
            d.mode == SplitMode.exact ? widget.totalMinor : 10000;
        final mine = d.values[id] ?? 0;
        final others = d.values.entries
            .where((e) => e.key != id)
            .fold(0, (a, e) => a + e.value);
        final rest = whole - others;
        _rev[id] = (_rev[id] ?? 0) + 1;
        _setValue(id, mine > 0 ? 0 : (rest > 0 ? rest : 0));
    }
  }

  int _parse(String text) => switch (_d.mode) {
        SplitMode.exact => parseMoneyMinor(text, widget.currency) ?? 0,
        SplitMode.percent => parseMoneyMinor(text, _twoDecimals) ?? 0,
        _ => int.tryParse(text.trim()) ?? 0,
      };

  String _initialText(int v) {
    if (v == 0) return '';
    return switch (_d.mode) {
      SplitMode.exact => minorToInputText(v, widget.currency),
      SplitMode.percent => minorToInputText(v, _twoDecimals),
      _ => '$v',
    };
  }

  bool _isIn(String id) => switch (_d.mode) {
        SplitMode.equal => _d.included.contains(id),
        _ => (_d.values[id] ?? 0) > 0,
      };

  /// The line under a person's name: their share when the split adds up,
  /// otherwise what has been typed for them so far.
  String _shareLine(String id, SplitResult r) {
    final s = r.shares?[id];
    if (s != null) return s == 0 ? '—' : formatMoney(s, widget.currency);
    final v = _d.values[id] ?? 0;
    return switch (_d.mode) {
      SplitMode.equal => _isIn(id) ? '…' : '—',
      SplitMode.exact => v == 0 ? '—' : formatMoney(v, widget.currency),
      SplitMode.percent => v == 0 ? '—' : _percent(v),
      SplitMode.shares => v == 0 ? '—' : '×$v',
    };
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final result = d.evaluate(
      widget.totalMinor,
      stepMinor: splitStepMinor(widget.currency),
    );
    final typed = d.mode == SplitMode.exact || d.mode == SplitMode.percent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlidingSegment<SplitMode>(
          options: [
            for (final m in _kModeOrder) SegmentOption(m, m.label),
          ],
          selected: d.mode,
          onChanged: _setMode,
        ),
        const SizedBox(height: AppSpacing.md),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final m in widget.members)
                _StripItem(
                  member: m,
                  included: _isIn(m.id),
                  line: _shareLine(m.id, result),
                  mode: d.mode,
                  weight: d.values[m.id] ?? 0,
                  onTap: () => _tap(m.id),
                ),
            ],
          ),
        ),
        if (typed) ...[
          const SizedBox(height: AppSpacing.sm),
          for (final m in widget.members)
            _ValueRow(
              // Key by mode so a mode flip rebuilds the field with that
              // mode's text instead of reusing stale state.
              key: ValueKey('${d.mode.name}-${m.id}'),
              fieldKey: ValueKey(_rev[m.id] ?? 0),
              member: m,
              mode: d.mode,
              currency: widget.currency,
              initialText: _initialText(d.values[m.id] ?? 0),
              onChanged: (t) => _setValue(m.id, _parse(t)),
            ),
        ],
        const SizedBox(height: AppSpacing.md),
        ProportionBar(
          parts: [
            for (final m in widget.members)
              result.shares?[m.id] ??
                  (d.mode == SplitMode.equal
                      ? (_isIn(m.id) ? 1 : 0)
                      : (d.values[m.id] ?? 0)),
          ],
        ),
      ],
    );
  }
}

/// One person in the strip: avatar (ringed when in the split), name, share.
class _StripItem extends StatelessWidget {
  const _StripItem({
    required this.member,
    required this.included,
    required this.line,
    required this.mode,
    required this.weight,
    required this.onTap,
  });

  final SplitMember member;
  final bool included;
  final String line;
  final SplitMode mode;
  final int weight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // The cell grows with the text, so at 1.3x a share line still has a
    // gutter instead of running into the next person's.
    final width = MediaQuery.textScalerOf(context).scale(_kStripItemWidth);
    final name = member.isMe ? 'You' : member.name;
    final hint = switch (mode) {
      SplitMode.equal => included ? 'Tap to leave out' : 'Tap to include',
      SplitMode.shares => 'Tap to change shares',
      _ => included ? 'Tap to clear' : 'Tap to give the rest',
    };
    return Semantics(
      button: true,
      selected: included,
      label: '$name, $line',
      hint: hint,
      excludeSemantics: true,
      onTap: onTap,
      child: InkResponse(
        onTap: onTap,
        radius: width / 2,
        child: SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.xs, horizontal: AppSpacing.xxs),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    MonogramAvatar(
                      name: member.name,
                      initials: member.isMe ? 'Y' : null,
                      size: _kAvatar,
                      selected: included,
                      semanticLabel: '',
                    ),
                    // Shares mode: the weight sits on the avatar, so after a
                    // few taps you can still see who has 2 or 3 shares (the
                    // line below shows money once there is an amount). It is
                    // a corner badge hanging off the bottom-right, clear of
                    // the centred initial; the strip item is wider than the
                    // avatar, so the overhang stays inside the tap area.
                    if (mode == SplitMode.shares && weight > 0)
                      PositionedDirectional(
                        bottom: -AppSpacing.xxs,
                        end: -AppSpacing.md,
                        child: _WeightBadge(weight: weight),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.tight),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.caption.copyWith(
                    color: included ? p.label : p.labelSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                // Shrinks rather than truncates: a clipped amount is wrong.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    line,
                    maxLines: 1,
                    style: AppTextStyles.caption
                        .copyWith(color: p.labelSecondary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "×2" in an ink pill on the bottom-right corner of a Shares-mode avatar,
/// ringed in the card colour so it reads as sitting on top of the circle.
class _WeightBadge extends StatelessWidget {
  const _WeightBadge({required this.weight});
  final int weight;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ExcludeSemantics(
      child: Container(
        key: ValueKey('split-weight-$weight'),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        decoration: BoxDecoration(
          color: p.label,
          borderRadius: BorderRadius.circular(AppRadii.pill),
          border: Border.all(color: p.card, width: AppSpacing.xxs),
        ),
        child: Text(
          '×$weight',
          maxLines: 1,
          style: AppTextStyles.caption.copyWith(
            color: p.onLabel,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// Who pays what, as one bar: a segment per person, ink at 100 / 60 / 38 /
/// 22% opacity in turn, 2dp gaps. The fills are blended onto the surface
/// once, so they stay opaque (see CLAUDE.md on translucent fills).
class ProportionBar extends StatelessWidget {
  const ProportionBar({super.key, required this.parts});

  /// One entry per person, in strip order. Zero parts are skipped.
  final List<int> parts;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final base = p.raised;
    final shown = [
      for (var i = 0; i < parts.length; i++)
        if (parts[i] > 0) (i, parts[i]),
    ];
    const radius = BorderRadius.all(Radius.circular(AppRadii.handle));
    return ExcludeSemantics(
      child: SizedBox(
        height: _kBarHeight,
        child: shown.isEmpty
            ? DecoratedBox(
                decoration: BoxDecoration(color: p.fill, borderRadius: radius))
            // Stretch: a childless DecoratedBox sizes to its smallest
            // constraint, so under the Row's default loose cross-axis it was
            // 0dp tall and the bar never painted.
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = 0; j < shown.length; j++) ...[
                    if (j > 0) const SizedBox(width: AppSpacing.xxs),
                    Expanded(
                      // Flex is an int; minor units fit, and the ratio is all
                      // that matters.
                      flex: shown[j].$2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: radius,
                          color: Color.alphaBlend(
                            p.label.withValues(
                                alpha: _kBarAlphas[j % _kBarAlphas.length]),
                            base,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

/// Width of the numeric field. A fixed box so names get the rest of the row.
const double _kValueFieldWidth = 120;

class _ValueRow extends StatelessWidget {
  const _ValueRow({
    super.key,
    required this.fieldKey,
    required this.member,
    required this.mode,
    required this.currency,
    required this.initialText,
    required this.onChanged,
  });
  final Key fieldKey;
  final SplitMember member;
  final SplitMode mode;
  final CurrencyOption currency;
  final String initialText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Row(
        children: [
          MonogramAvatar(
            name: member.name,
            initials: member.isMe ? 'Y' : null,
            semanticLabel: '',
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(member.isMe ? 'You' : member.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.rowTitle.copyWith(color: p.label)),
          ),
          const SizedBox(width: AppSpacing.md),
          SizedBox(
            width: _kValueFieldWidth,
            child: TextFormField(
              key: fieldKey,
              initialValue: initialText,
              textAlign: TextAlign.end,
              onChanged: onChanged,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: mode == SplitMode.shares
                  ? [FilteringTextInputFormatter.digitsOnly]
                  : moneyInputFormatters(
                      mode == SplitMode.percent ? _twoDecimals : currency),
              style: AppTextStyles.amount.copyWith(color: p.label),
              decoration: InputDecoration(
                hintText: '0',
                isDense: true,
                suffixText: mode == SplitMode.percent ? '%' : null,
                prefixText:
                    mode == SplitMode.exact ? '${currency.symbol} ' : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
