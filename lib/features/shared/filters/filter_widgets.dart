import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/date_range.dart';
import '../../../core/icons.dart';
import '../../../core/motion.dart';
import '../../../core/money_input.dart';
import '../../../core/theme.dart';
import '../../../data/filter_providers.dart';
import '../../records/data/activity_data.dart';
import '../pill_chip.dart';

/// The one entry point to a tab's filters: "Filters" with the number of
/// active ones. Mint (`primary`) fill while any filter narrows the list, so
/// the state reads without opening the drawer. 48dp target.
class FiltersChip extends StatelessWidget {
  const FiltersChip({super.key, required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final active = count > 0;
    final fg = active ? p.onPrimary : p.label;
    return Semantics(
      button: true,
      label: 'Filters',
      value: active ? '$count active' : null,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpacing.tapTarget),
          child: Center(
            widthFactor: 1,
            child: AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.enter,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.tight,
              ),
              decoration: BoxDecoration(
                color: active ? p.primary : p.fill,
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcons.filter, size: AppIconSize.sm, color: fg),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    'Filters',
                    maxLines: 1,
                    style: AppTextStyles.rowDetail.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (active) ...[
                    const SizedBox(width: AppSpacing.xs),
                    // The badge is a card-coloured disc on the ink pill, so it
                    // inverts with the theme like the pill itself.
                    Container(
                      key: const ValueKey('filters-badge'),
                      constraints: const BoxConstraints(
                        minWidth: AppIconSize.md,
                        minHeight: AppIconSize.md,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: p.card,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '$count',
                        style: AppTextStyles.caption.copyWith(
                          color: p.label,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Report": opens a tab's report sheet. Sits beside [FiltersChip] in the
/// chip row, neutral fill, 48dp target.
class ReportChip extends StatelessWidget {
  const ReportChip({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      label: 'Report',
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSpacing.tapTarget),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.tight,
              ),
              decoration: BoxDecoration(
                color: p.fill,
                borderRadius: BorderRadius.circular(AppRadii.pill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcons.report, size: AppIconSize.sm, color: p.label),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    'Report',
                    maxLines: 1,
                    style: AppTextStyles.rowDetail.copyWith(
                      color: p.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A titled block inside a filter drawer.
class FilterSection extends StatelessWidget {
  const FilterSection({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTextStyles.rowTitle.copyWith(
              color: context.palette.label,
            ),
          ),
          const SizedBox(height: AppSpacing.snug),
          child,
        ],
      ),
    );
  }
}

/// One choice out of several, as a wrap of [PillChip]s.
class ChoiceChips<T> extends StatelessWidget {
  const ChoiceChips({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<(String, T)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    children: [
      for (final (label, v) in options)
        PillChip(label: label, selected: v == value, onTap: () => onChanged(v)),
    ],
  );
}

/// Several choices at once. [onChanged] gets the new set; the caller owns it.
class MultiChoiceChips<T> extends StatelessWidget {
  const MultiChoiceChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final List<(String, T)> options;
  final Set<T> selected;
  final ValueChanged<Set<T>> onChanged;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.sm,
    children: [
      for (final (label, v) in options)
        PillChip(
          label: label,
          selected: selected.contains(v),
          onTap: () => onChanged(
            selected.contains(v)
                ? ({...selected}..remove(v))
                : {...selected, v},
          ),
        ),
    ],
  );
}

/// A min / max amount pair. Parsed by [parseMoneyMinor], so it never touches
/// a double and honours the currency's fraction digits.
///
/// Swapped bounds are not an error here: [normalizeAmountRange] orders them
/// when the drawer is applied.
class AmountRangeSection extends StatefulWidget {
  const AmountRangeSection({
    super.key,
    required this.currency,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final CurrencyOption currency;
  final int? min;
  final int? max;
  final void Function(int? min, int? max) onChanged;

  @override
  State<AmountRangeSection> createState() => _AmountRangeSectionState();
}

class _AmountRangeSectionState extends State<AmountRangeSection> {
  // Owned here and disposed in dispose(): the drawer keeps the field on screen
  // while it animates out.
  late final _min = TextEditingController(text: _text(widget.min));
  late final _max = TextEditingController(text: _text(widget.max));

  String _text(int? minor) =>
      minor == null ? '' : minorToInputText(minor, widget.currency);

  int? _parse(String s) =>
      s.trim().isEmpty ? null : parseMoneyMinor(s, widget.currency);

  @override
  void didUpdateWidget(AmountRangeSection old) {
    super.didUpdateWidget(old);
    // Reset from outside: only rewrite a field whose meaning changed, so
    // typing "1." is never rewritten to "1" mid-keystroke.
    if (widget.min != _parse(_min.text)) _min.text = _text(widget.min);
    if (widget.max != _parse(_max.text)) _max.text = _text(widget.max);
  }

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _emit() => widget.onChanged(_parse(_min.text), _parse(_max.text));

  Widget _field(TextEditingController c, String label) => Expanded(
    child: TextField(
      controller: c,
      keyboardType: moneyKeyboard(widget.currency),
      inputFormatters: moneyInputFormatters(widget.currency),
      onChanged: (_) => _emit(),
      decoration: InputDecoration(
        labelText: label,
        prefixText: '${widget.currency.symbol}  ',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Row(
    children: [
      _field(_min, 'Min'),
      const SizedBox(width: AppSpacing.md),
      _field(_max, 'Max'),
    ],
  );
}

/// Puts a min / max pair in order. Both null stays both null.
(int?, int?) normalizeAmountRange(int? min, int? max) =>
    (min != null && max != null && min > max) ? (max, min) : (min, max);

/// Date presets plus a custom range. The page's default (this month) is one
/// of the presets, so "All time" is a deliberate choice.
class DateRangeSection extends StatelessWidget {
  const DateRangeSection({
    super.key,
    required this.value,
    required this.onChanged,
    required this.now,
  });

  final DateRangeFilter value;
  final ValueChanged<DateRangeFilter> onChanged;
  final DateTime now;

  Future<void> _custom(BuildContext context) async {
    final current = isCustomRange(value) ? value.resolve(now) : null;
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: current,
    );
    if (picked == null) return;
    onChanged(
      DateRangeFilter.custom(
        picked.start,
        DateTime(
          picked.end.year,
          picked.end.month,
          picked.end.day + 1,
        ).subtract(const Duration(microseconds: 1)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final presets = <(String, DateRangeFilter)>[
      ('All time', DateRangeFilter.all),
      ('This month', activityThisMonth(now)),
      ('Last month', activityMonthOf(now.year, now.month - 1)),
      ('Last 7 days', DateRangeFilter.week),
      ('Last 30 days', DateRangeFilter.month),
      ('This year', DateRangeFilter.calendarYear(now.year)),
    ];
    final isPreset = presets.any((e) => e.$2 == value);
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final (label, r) in presets)
          PillChip(
            label: label,
            selected: value == r,
            onTap: () => onChanged(r),
          ),
        PillChip(
          label: isPreset ? 'Custom…' : activityRangeLabel(value, now),
          selected: !isPreset,
          onTap: () => _custom(context),
        ),
      ],
    );
  }
}

/// A text field for a filter that searches by name. Reports each keystroke;
/// the caller normalises it. Owns its controller (see [AmountRangeSection]).
class TextSearchSection extends StatefulWidget {
  const TextSearchSection({
    super.key,
    required this.text,
    required this.hint,
    required this.onChanged,
  });

  final String text;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  State<TextSearchSection> createState() => _TextSearchSectionState();
}

class _TextSearchSectionState extends State<TextSearchSection> {
  late final _c = TextEditingController(text: widget.text);

  @override
  void didUpdateWidget(TextSearchSection old) {
    super.didUpdateWidget(old);
    // A reset from outside; typing never differs, the draft is what was typed.
    if (widget.text != _c.text) _c.text = widget.text;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _c,
    onChanged: widget.onChanged,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: widget.hint,
      prefixIcon: Icon(
        AppIcons.search,
        size: AppIconSize.dense,
        color: context.palette.labelSecondary,
      ),
    ),
  );
}

/// "Anyone" plus every person with a loan counterparty.
class PersonSection extends ConsumerWidget {
  const PersonSection({
    super.key,
    required this.person,
    required this.onChanged,
  });

  /// A `personKey`, or null for everyone.
  final String? person;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = ref.watch(loanPeopleProvider);
    if (people.isEmpty) {
      return Text(
        'Nobody yet. Names appear once a loan has one.',
        style: AppTextStyles.rowDetail.copyWith(
          color: context.palette.labelSecondary,
        ),
      );
    }
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        PillChip(
          label: 'Anyone',
          selected: person == null,
          onTap: () => onChanged(null),
        ),
        for (final x in people)
          PillChip(
            label: x.name,
            selected: person == x.key,
            onTap: () => onChanged(person == x.key ? null : x.key),
          ),
      ],
    );
  }
}
