import 'package:flutter/material.dart';

import '../../../core/currency.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../groups/ui/split_editor_sheet.dart';
import '../../shared/category_glyph.dart';
import '../../shared/segment_line.dart';

/// "Equally among 5 · you lent Rs 800": how the bill is divided and what it
/// means for you, following the payer like the split step's outcome line
/// (you paid: what the others owe you; someone else paid: your share).
/// Used on the split card of the record drawer's first step.
String splitModeSummary(
  SplitDraft d,
  int totalMinor,
  String? myId,
  CurrencyOption currency, {
  String? paidById,
}) {
  final res = d.evaluate(totalMinor, stepMinor: splitStepMinor(currency));
  final mode = switch (d.mode) {
    SplitMode.equal => 'Equally among ${d.included.length}',
    SplitMode.exact => 'Exact amounts',
    SplitMode.percent => 'By percentage',
    SplitMode.shares => 'By shares',
  };
  if (res.needsAmount) return mode;
  if (!res.isOk) return splitProblemText(res, d, currency);
  final o = splitOutcome(d, totalMinor, myId, paidById, currency);
  if (o == null) return mode;
  if (o.iPaid) {
    return o.lent > 0
        ? '$mode · you lent ${formatMoney(o.lent, currency)}'
        : '$mode · nobody owes you';
  }
  // Not in the split at all: the card's own note says so.
  if (o.owe == 0) return mode;
  return '$mode · you owe ${formatMoney(o.owe, currency)}';
}

/// What the split means for me, once it adds up: whether I end up lending or
/// owing, and how much. Null while it doesn't add up.
({bool iPaid, int lent, int owe})? splitOutcome(
  SplitDraft d,
  int totalMinor,
  String? myId,
  String? paidById,
  CurrencyOption currency,
) {
  final res = d.evaluate(totalMinor, stepMinor: splitStepMinor(currency));
  if (!res.isOk || myId == null) return null;
  final mine = res.shares![myId] ?? 0;
  final iPaid = (paidById ?? myId) == myId;
  return (
    iPaid: iPaid,
    lent: iPaid ? totalMinor - mine : 0,
    owe: iPaid ? 0 : mine,
  );
}

/// The first step's reminder that this expense is split: group, how, and my
/// share. Tapping it opens the split step; the ✕ turns the split off (absent
/// when editing an expense that already lives in a group).
class SplitSummaryCard extends StatelessWidget {
  const SplitSummaryCard({
    super.key,
    required this.groupName,
    required this.summary,
    required this.summaryIsProblem,
    required this.onOpen,
    this.onRemove,
    this.editedBy,
    this.notInSplitNote,
  });

  final String groupName;
  final String summary;
  final bool summaryIsProblem;
  final VoidCallback onOpen;
  final VoidCallback? onRemove;
  final String? editedBy;
  final String? notInSplitNote;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final caption = AppTextStyles.rowDetail.copyWith(color: p.labelSecondary);
    return Material(
      color: p.fill,
      borderRadius: BorderRadius.circular(AppRadii.inner),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.inner),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.sm, AppSpacing.xs, AppSpacing.sm),
          child: Row(
            children: [
              const CategoryGlyph(icon: AppIcons.split),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Split with $groupName',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.rowTitle.copyWith(color: p.label)),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: summaryIsProblem
                            ? caption.copyWith(color: p.negative)
                            : caption,
                      ),
                    ),
                    if (editedBy != null) Text(editedBy!, style: caption),
                    if (notInSplitNote != null)
                      Text(notInSplitNote!, style: caption),
                  ],
                ),
              ),
              if (onRemove != null)
                IconButton(
                  tooltip: "Don't split",
                  onPressed: onRemove,
                  icon: Icon(AppIcons.close,
                      size: AppIconSize.dense, color: p.labelSecondary),
                )
              else
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Icon(AppIcons.chevron,
                      size: AppIconSize.dense, color: p.labelTertiary),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The split step of the record drawer: group chip, "Paid by" chip, the
/// inline [SplitEditor], and the outcome line ("You paid X · you lent Y").
/// Presentational only: the form owns the state and the save path.
class SplitSection extends StatelessWidget {
  const SplitSection({
    super.key,
    required this.groups,
    required this.groupId,
    required this.onGroup,
    required this.members,
    required this.myId,
    required this.paidById,
    required this.onPaidBy,
    required this.totalMinor,
    required this.currency,
    required this.draft,
    required this.onDraft,
    this.locked = false,
    this.editedBy,
  });

  final List<GroupRow> groups;
  final String groupId;
  final ValueChanged<String> onGroup;
  final List<SplitMember> members;
  final String? myId;
  final String? paidById;
  final ValueChanged<String> onPaidBy;
  final int totalMinor;
  final CurrencyOption currency;
  final SplitDraft draft;
  final ValueChanged<SplitDraft> onDraft;

  /// Editing an expense that already lives in a group: it can't move to
  /// another group here.
  final bool locked;
  final String? editedBy;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final group = groups.where((g) => g.id == groupId).firstOrNull;
    final payer = paidById ?? myId;
    final payerMember = members.where((m) => m.id == payer).firstOrNull;
    final payerName = payerMember == null
        ? '…'
        : (payerMember.isMe ? 'You' : payerMember.name);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            _MenuChip(
              key: const ValueKey('split-group'),
              tooltip: 'Group',
              leading: AppIcons.groups,
              label: group?.name ?? 'Group',
              selected: true,
              enabled: !locked && groups.length > 1,
              items: {for (final g in groups) g.id: g.name},
              onSelected: onGroup,
            ),
            _MenuChip(
              key: const ValueKey('split-paid-by'),
              tooltip: 'Paid by',
              prefix: 'Paid by ',
              label: payerName,
              items: {
                for (final m in members) m.id: m.isMe ? 'You' : m.name,
              },
              onSelected: onPaidBy,
            ),
          ],
        ),
        if (editedBy != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(editedBy!,
              style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary)),
        ],
        const SizedBox(height: AppSpacing.md),
        SplitEditor(
          totalMinor: totalMinor,
          members: members,
          currency: currency,
          draft: draft,
          onChanged: onDraft,
        ),
        const SizedBox(height: AppSpacing.md),
        Semantics(
          liveRegion: true,
          child: _OutcomeLine(
            draft: draft,
            totalMinor: totalMinor,
            myId: myId,
            paidById: payer,
            payerName: payerName,
            currency: currency,
          ),
        ),
      ],
    );
  }
}

class _OutcomeLine extends StatelessWidget {
  const _OutcomeLine({
    required this.draft,
    required this.totalMinor,
    required this.myId,
    required this.paidById,
    required this.payerName,
    required this.currency,
  });

  final SplitDraft draft;
  final int totalMinor;
  final String? myId;
  final String? paidById;
  final String payerName;
  final CurrencyOption currency;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final base = AppTextStyles.rowTitle.copyWith(color: p.label);
    final res = draft.evaluate(
      totalMinor,
      stepMinor: splitStepMinor(currency),
    );
    if (!res.isOk) {
      return Text(
        draft.mode == SplitMode.equal && res.needsAmount
            ? 'Equally among ${draft.included.length}'
            : splitProblemText(res, draft, currency),
        style: res.needsAmount
            ? base.copyWith(color: p.labelSecondary)
            : base.copyWith(color: p.negative),
      );
    }
    final o = splitOutcome(draft, totalMinor, myId, paidById, currency);
    final people = res.shares!.values.where((v) => v > 0).length;
    final paid = '$payerName paid ${formatMoney(totalMinor, currency)}';
    final InlineSpan? detail;
    if (o == null) {
      detail = null;
    } else if (o.iPaid) {
      detail = o.lent > 0
          ? TextSpan(
              text: 'you lent ${formatMoney(o.lent, currency)}',
              style: base.copyWith(color: p.positive))
          : const TextSpan(text: 'nobody owes you');
    } else {
      detail = o.owe > 0
          ? TextSpan(
              text: 'you owe ${formatMoney(o.owe, currency)}',
              style: base.copyWith(color: p.negative))
          : const TextSpan(text: "you're not in this split");
    }
    // Each part wraps as a unit: "4 people" must not leave "people" alone
    // on the second line.
    return SegmentLine(
      key: const ValueKey('split-outcome-line'),
      style: base,
      segments: [
        TextSpan(text: paid),
        ?detail,
        TextSpan(text: '$people ${people == 1 ? 'person' : 'people'}'),
      ],
    );
  }
}

/// A chip that opens a menu ("Flat 4B ▾", "Paid by You ▾").
class _MenuChip extends StatelessWidget {
  const _MenuChip({
    super.key,
    required this.tooltip,
    required this.label,
    required this.items,
    required this.onSelected,
    this.leading,
    this.prefix,
    this.selected = false,
    this.enabled = true,
  });

  final String tooltip;
  final String label;
  final Map<String, String> items;
  final ValueChanged<String> onSelected;
  final IconData? leading;
  final String? prefix;
  final bool selected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // Selected = ink fill (the group in play); the payer chip is neutral.
    final bg = selected ? p.primary : p.fill;
    final fg = selected ? p.onPrimary : p.label;
    return PopupMenuButton<String>(
      tooltip: tooltip,
      enabled: enabled,
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final e in items.entries)
          PopupMenuItem(value: e.key, child: Text(e.value)),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.tapTarget),
        child: Center(
          widthFactor: 1,
          child: Container(
            padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md, vertical: AppSpacing.sm),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[
                  Icon(leading, size: AppIconSize.sm, color: fg),
                  const SizedBox(width: AppSpacing.tight),
                ],
                if (prefix != null)
                  Text(prefix!,
                      style: AppTextStyles.rowDetail.copyWith(
                          color: selected ? fg : p.labelSecondary)),
                Flexible(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.rowTitle.copyWith(color: fg)),
                ),
                if (enabled) ...[
                  const SizedBox(width: AppSpacing.xxs),
                  Icon(AppIcons.dropdown, size: AppIconSize.sm, color: fg),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
