import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/balances.dart';
import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/icons.dart';
import '../../../core/money_input.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/hold_to_confirm.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../money/ui/money_common.dart' show maskedMoney;
import '../../shared/app_dialogs.dart';
import '../../shared/app_list_row.dart';
import '../../shared/family_drawer.dart';
import '../../shared/grouped_section.dart';
import '../../shared/island/island.dart';
import '../../shared/monogram_avatar.dart';
import '../data/group_providers.dart';
import 'group_widgets.dart';

/// Opens the settle-up flow from anywhere (the shell tray's "Settle", a group
/// row swipe, the group hero). With no [groupId] it first asks which group.
/// Completes with true when a settlement was recorded.
Future<bool?> showSettleUpDrawer(BuildContext context, {String? groupId}) {
  final flow = _SettleFlow(groupId: groupId);
  return showFamilyDrawer<bool>(
    context,
    semanticsLabel: 'Settle up',
    steps: [
      if (groupId == null)
        FamilyDrawerStep(
          title: 'Settle up',
          builder: (context, c) => _PickGroup(
            onPick: (id) {
              flow.groupId = id;
              c.next();
            },
          ),
        ),
      FamilyDrawerStep(
        title: 'Settle up',
        builder: (context, c) => _PickTransfer(
          groupId: flow.groupId!,
          onPick: (t, names) {
            flow.pick(t, names);
            c.next();
          },
        ),
      ),
      _amountStep(flow),
    ],
  ).whenComplete(() => flow.dispose());
}

/// Records one known transfer: opens straight on the amount step, prefilled
/// with the whole debt (a part payment is entered by lowering it).
Future<bool?> showSettleUpSheet(
  BuildContext context, {
  required String groupId,
  required String fromId,
  required String toId,
  required String fromName,
  required String toName,
  required int amountMinor,
  required CurrencyOption currency,
}) {
  final flow = _SettleFlow(groupId: groupId)
    ..pick(Transfer(from: fromId, to: toId, amountMinor: amountMinor), (
      from: fromName,
      to: toName,
    ));
  return showFamilyDrawer<bool>(
    context,
    semanticsLabel: 'Settle up',
    steps: [_amountStep(flow)],
  ).whenComplete(() => flow.dispose());
}

typedef _Names = ({String from, String to});

/// Digits only, regrouped on every edit ("3257" → "3,257"), caret at the end.
class _GroupedDigitsFormatter extends TextInputFormatter {
  _GroupedDigitsFormatter(this.format);
  final NumberFormat format;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return TextEditingValue.empty;
    if (digits.length > 15) return oldValue;
    final text = format.format(int.parse(digits));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// State shared by the steps of one settle-up flow.
class _SettleFlow extends ChangeNotifier {
  _SettleFlow({this.groupId});

  String? groupId;
  Transfer? transfer;
  _Names names = (from: '', to: '');
  int? amountMinor;
  DateTime date = DateTime.now();

  void pick(Transfer t, _Names n) {
    transfer = t;
    names = n;
    amountMinor = t.amountMinor;
    notifyListeners();
  }

  void set({int? amount, bool clearAmount = false, DateTime? d}) {
    if (clearAmount) amountMinor = null;
    if (amount != null) amountMinor = amount;
    if (d != null) date = d;
    notifyListeners();
  }

  bool get valid {
    final a = amountMinor;
    final t = transfer;
    return t != null && a != null && a > 0 && a <= t.amountMinor;
  }

  /// "Ali pays you" / "You pay Ali" / "Ali pays Sara".
  String get title {
    final from = names.from, to = names.to;
    if (from == 'You') return 'You pay $to';
    return '$from pays ${to == 'You' ? 'you' : to}';
  }
}

FamilyDrawerStep<bool> _amountStep(_SettleFlow flow) => FamilyDrawerStep(
  title: 'Settle up',
  builder: (context, c) => _AmountStep(flow: flow),
  actions: (context, c) => _ConfirmRow(flow: flow, controller: c),
);

// ── Step: which group ───────────────────────────────────────────────────────

class _PickGroup extends ConsumerWidget {
  const _PickGroup({required this.onPick});
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final all = ref.watch(groupsProvider).valueOrNull;
    final writable = ref.watch(writableGroupIdsProvider).valueOrNull;
    // Only groups this account is a member of: a settlement in the previous
    // account's cached group would be queued under the wrong user.
    final groups = all == null || writable == null
        ? null
        : [
            for (final g in all)
              if (writable.contains(g.id)) g,
          ];
    final pos = ref.watch(groupPositionsProvider).valueOrNull ?? const {};
    final hidden = ref.watch(balanceHiddenProvider);
    if (groups == null) {
      return const SizedBox(height: AppSpacing.tapTarget);
    }
    if (groups.isEmpty) {
      return Text(
        'You’re not in any groups yet.',
        style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
      );
    }
    // Groups with money outstanding first; settled ones stay pickable, since
    // a payment can be recorded the other way too.
    final sorted = [...groups]
      ..sort((a, b) {
        final x = (pos[a.id] ?? 0) == 0 ? 1 : 0;
        final y = (pos[b.id] ?? 0) == 0 ? 1 : 0;
        return x - y;
      });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Which group?',
          style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
        ),
        const SizedBox(height: AppSpacing.md),
        GroupedSection(
          margin: EdgeInsets.zero,
          children: [
            for (final g in sorted)
              Builder(
                builder: (context) {
                  final net = pos[g.id] ?? 0;
                  final cur = currencyByCode(g.currency);
                  return AppListRow(
                    leading: MonogramAvatar(name: g.name),
                    title: g.name,
                    detail: net > 0
                        ? 'You’re owed ${maskedMoney(net, cur, hidden)}'
                        : net < 0
                        ? 'You owe ${maskedMoney(net, cur, hidden)}'
                        : 'Settled',
                    detailColor: net > 0
                        ? p.positive
                        : net < 0
                        ? p.negative
                        : null,
                    showChevron: true,
                    onTap: () {
                      AppHaptics.selection();
                      onPick(g.id);
                    },
                  );
                },
              ),
          ],
        ),
      ],
    );
  }
}

// ── Step: who pays whom ─────────────────────────────────────────────────────

class _PickTransfer extends ConsumerWidget {
  const _PickTransfer({required this.groupId, required this.onPick});
  final String groupId;
  final void Function(Transfer t, _Names names) onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    final group = ref.watch(groupByIdProvider(groupId)).valueOrNull;
    final balances = ref.watch(groupBalancesProvider(groupId)).valueOrNull;
    final me = ref.watch(myMemberIdProvider(groupId)).valueOrNull;
    final hidden = ref.watch(balanceHiddenProvider);
    final members = {
      for (final m
          in ref.watch(groupMembersProvider(groupId)).valueOrNull ??
              const <GroupMemberRow>[])
        m.id: m,
    };
    if (group == null || balances == null) {
      return const SizedBox(height: AppSpacing.tapTarget);
    }
    final cur = currencyByCode(group.currency);
    // Mine first: those are the ones I can settle with a clear conscience.
    // Then largest first, the same order as the Balances tab.
    final transfers = [...balances.transfers]
      ..sort((a, b) {
        int mine(Transfer t) => t.from == me || t.to == me ? 0 : 1;
        final m = mine(a) - mine(b);
        return m != 0 ? m : compareTransfersLargestFirst(a, b);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${group.name} · who’s paying?',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyles.rowDetail.copyWith(color: p.labelSecondary),
        ),
        const SizedBox(height: AppSpacing.md),
        if (transfers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
            child: Row(
              children: [
                Icon(
                  AppIcons.checkCircleOutline,
                  size: AppIconSize.md,
                  color: p.labelSecondary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Everyone’s settled up',
                    style: AppTextStyles.rowTitle.copyWith(color: p.label),
                  ),
                ),
              ],
            ),
          )
        else
          GroupedSection(
            margin: EdgeInsets.zero,
            children: [
              for (final t in transfers)
                Builder(
                  builder: (context) {
                    final from = nameOf(t.from, members, me: me);
                    final to = nameOf(t.to, members, me: me);
                    final names = (from: from, to: to);
                    final title = from == 'You'
                        ? 'You pay $to'
                        : '$from pays ${to == 'You' ? 'you' : to}';
                    final verb = from == 'You' ? 'you owe' : 'owes';
                    return AppListRow(
                      leading: MonogramAvatar(
                        name: from == 'You' ? to : from,
                        semanticLabel: '',
                      ),
                      title: title,
                      detail:
                          '$verb ${maskedMoney(t.amountMinor, cur, hidden)}',
                      showChevron: true,
                      onTap: () {
                        AppHaptics.selection();
                        onPick(t, names);
                      },
                    );
                  },
                ),
            ],
          ),
      ],
    );
  }
}

// ── Step: amount, date, confirm ─────────────────────────────────────────────────

class _AmountStep extends ConsumerStatefulWidget {
  const _AmountStep({required this.flow});
  final _SettleFlow flow;

  @override
  ConsumerState<_AmountStep> createState() => _AmountStepState();
}

class _AmountStepState extends ConsumerState<_AmountStep> {
  late final CurrencyOption _cur = _currency();
  late final NumberFormat _grouping = NumberFormat.decimalPattern(_cur.locale);
  late final TextEditingController _amount = TextEditingController(
    text: _inputText(widget.flow.transfer?.amountMinor ?? 0),
  );

  /// Minor units are always 1/100 (see [formatMoney]), but a balance split
  /// by shares can carry a fraction the currency doesn't have (Rs 3257.14).
  /// A zero-decimal currency rounds to whole units, as [formatMoney] does.
  int _roundToCurrency(int minor) =>
      _cur.decimals == 0 ? ((minor + 50) ~/ 100) * 100 : minor;

  /// Zero-decimal currencies get grouping ("3,257"); the formatter keeps it
  /// while typing. Decimal currencies keep the plain edit text, because
  /// their field accepts ',' as the decimal separator.
  String _inputText(int minor) => _cur.decimals == 0
      ? _grouping.format(_roundToCurrency(minor) ~/ 100)
      : minorToInputText(minor, _cur);

  List<TextInputFormatter> get _formatters => _cur.decimals == 0
      ? [_GroupedDigitsFormatter(_grouping)]
      : moneyInputFormatters(_cur);

  /// The typed amount. Typing back the rounded full balance means the full
  /// balance, so the exact debt (fraction included) is settled.
  int? _parse(String s, Transfer t) {
    final m = parseMoneyMinor(
      _cur.decimals == 0 ? s.replaceAll(RegExp(r'\D'), '') : s,
      _cur,
    );
    if (m != null && m == _roundToCurrency(t.amountMinor)) return t.amountMinor;
    return m;
  }

  CurrencyOption _currency() {
    final gid = widget.flow.groupId;
    final g = gid == null ? null : ref.read(groupByIdProvider(gid)).valueOrNull;
    return g == null ? ref.read(currencyProvider) : currencyByCode(g.currency);
  }

  @override
  void initState() {
    super.initState();
    widget.flow.set(amount: widget.flow.transfer?.amountMinor);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: widget.flow.date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (d != null) widget.flow.set(d: d);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final flow = widget.flow;
    final t = flow.transfer;
    if (t == null) return const SizedBox.shrink();
    final toMe = flow.names.to == 'You';

    return ListenableBuilder(
      listenable: flow,
      builder: (context, _) {
        final a = flow.amountMinor;
        final hidden = ref.watch(balanceHiddenProvider);
        final owed = maskedMoney(t.amountMinor, _cur, hidden);
        final over = a != null && a > t.amountMinor;
        final String hint;
        if (over) {
          hint = 'More than the $owed owed';
        } else if (a == t.amountMinor) {
          hint = 'Full balance · edit to record part of it';
        } else {
          hint = 'Part of $owed';
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              header: true,
              child: Text(
                flow.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.rowTitle.copyWith(color: p.label),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            // Symbol and digits centred as one unit: a prefixText would pin
            // the symbol to the field's start edge, far from the number.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${_cur.symbol} ',
                    style: AppTextStyles.heroMoney.copyWith(
                      color: toMe ? p.positive : p.label,
                    ),
                  ),
                  IntrinsicWidth(
                    child: TextField(
                      controller: _amount,
                      keyboardType: moneyKeyboard(_cur),
                      inputFormatters: _formatters,
                      style: AppTextStyles.heroMoney.copyWith(
                        color: toMe ? p.positive : p.label,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        semanticCounterText: '',
                      ),
                      onChanged: (s) {
                        final m = _parse(s, t);
                        flow.set(amount: m, clearAmount: m == null);
                      },
                    ),
                  ),
                ],
              ),
            ),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: AppTextStyles.rowDetail.copyWith(
                color: over ? p.negative : p.labelSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: p.label,
                  minimumSize: const Size(0, AppSpacing.tapTarget),
                ),
                onPressed: _pickDate,
                icon: const Icon(AppIcons.calendar, size: AppIconSize.dense),
                label: Text(
                  DateUtils.isSameDay(flow.date, DateTime.now())
                      ? 'Paid today'
                      : 'Paid ${formatDate(flow.date)}',
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ConfirmRow extends ConsumerWidget {
  const _ConfirmRow({required this.flow, required this.controller});
  final _SettleFlow flow;
  final FamilyDrawerController<bool> controller;

  Future<void> _save(WidgetRef ref) async {
    final t = flow.transfer!;
    final gid = flow.groupId!;
    final minor = flow.amountMinor!;
    final island = ref.read(islandProvider.notifier);
    final group = ref.read(groupByIdProvider(gid)).valueOrNull;
    final cur = group == null
        ? ref.read(currencyProvider)
        : currencyByCode(group.currency);
    await ref
        .read(databaseProvider)
        .recordSettlement(
          groupId: gid,
          fromMemberId: t.from,
          toMemberId: t.to,
          amountMinor: minor,
          occurredAt: flow.date,
        );
    unawaited(
      ref
          .read(groupSyncServiceProvider)
          .drain(force: true)
          .then<void>((_) {}, onError: (_) {}),
    );
    final from = flow.names.from, to = flow.names.to;
    final money = maskedMoney(minor, cur, ref.read(balanceHiddenProvider));
    final title = from == 'You'
        ? 'You paid $to $money'
        : '$from paid ${to == 'You' ? 'you' : to} $money';
    island.showSaved(title);
    controller.close(true);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.palette;
    return ListenableBuilder(
      listenable: flow,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // HoldToConfirm only has a minimum height; in a Column it must be
          // given a bounded one.
          SizedBox(
            height: HoldToConfirm.height,
            child: HoldToConfirm(
              label: 'Hold to confirm',
              enabled: flow.valid,
              onConfirmed: () => _save(ref),
              confirmDialog: () => confirmDestructive(
                context,
                title: 'Record this payment?',
                message: flow.title,
                confirmLabel: 'Record',
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Settlements are not income. They only move the group balance.',
            textAlign: TextAlign.center,
            style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
          ),
        ],
      ),
    );
  }
}
