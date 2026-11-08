import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/money_input.dart';
import '../../../core/motion.dart';
import '../../../core/haptics.dart';
import '../../../core/hero.dart';
import '../../../core/category_icons.dart';
import '../../../core/icons.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/icon_badge.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import 'package:uuid/uuid.dart';

import '../../account/data/account_providers.dart';
import '../../groups/data/group_providers.dart';
import '../../groups/data/split_prefs.dart';
import '../../groups/ui/split_editor_sheet.dart';
import '../../shared/pill_chip.dart';
import '../../shared/app_dialogs.dart';
import 'split_section.dart';

const _uuid = Uuid();
const _sharedExpenseMessage =
    'Shared expense — open it to edit or delete for everyone';

class RecordFormPage extends ConsumerStatefulWidget {
  const RecordFormPage({
    super.key,
    required this.type,
    this.existing,
    this.heroTag,
    this.presetGroupId,
  });

  final RecordType type;
  final RecordRow? existing;

  /// Opens the form with "Split with group" already on for this group — the
  /// group page's Add expense button. Null everywhere else.
  final String? presetGroupId;

  /// Supplied by the list that pushed this page, so the row's badge can fly
  /// here. Null for pushes with no origin (deep links, the empty-state CTA),
  /// in which case there is simply no flight.
  final Object? heroTag;

  @override
  ConsumerState<RecordFormPage> createState() => _RecordFormPageState();
}

class _RecordFormPageState extends ConsumerState<RecordFormPage> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _amount;
  late TextEditingController _description;
  late TextEditingController _counterparty;
  late DateTime _occurredAt;
  DateTime? _expectedReturnAt;
  late RecordType _type;
  String? _selectedCategoryId;

  // ── Split with group ──
  bool _splitOn = false;
  String? _groupId;
  String? _paidById;

  /// Null = the default: equal among every active member.
  SplitDraft? _draft;
  String? _lastGroupId;

  /// Editing a group-mirrored record: the expense is the source of truth, so
  /// Save is held until it has loaded.
  bool _mirrorReady = true;
  String? _editedBy;
  bool get _isMirror => widget.existing?.groupExpenseId != null;

  bool get _isLoan =>
      _type == RecordType.loanGiven || _type == RecordType.loanTaken;
  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _type = widget.type;
    _amount = TextEditingController(
        text: e == null ? '' : minorToInputText(e.amountMinor, ref.read(currencyProvider)));
    _description = TextEditingController(text: e?.description ?? '');
    _counterparty = TextEditingController(text: e?.counterparty ?? '');
    _occurredAt = e?.occurredAt ?? DateTime.now();
    _expectedReturnAt = e?.expectedReturnAt;
    _selectedCategoryId = e?.categoryId;
    if (_isMirror) {
      _splitOn = true;
      _mirrorReady = false;
      unawaited(_loadMirror());
    } else if (widget.presetGroupId != null && !_isEdit) {
      _splitOn = true;
      _groupId = widget.presetGroupId;
    }
    if (!_isEdit) unawaited(_loadLastGroup());
  }

  Future<void> _loadLastGroup() async {
    final id = await readLastSplitGroup();
    if (mounted) setState(() => _lastGroupId = id);
  }

  /// Fills the form from the group expense behind a mirrored record: the
  /// record only holds my share, but the amount here is the whole bill.
  Future<void> _loadMirror() async {
    final id = widget.existing!.groupExpenseId!;
    final e = await ref.read(groupExpenseByIdProvider(id).future);
    if (e == null || e.deletedAt != null) {
      if (mounted) setState(() => _mirrorReady = true);
      return;
    }
    final shares = await ref.read(groupSharesForExpenseProvider(id).future);
    final members = await ref.read(groupMembersProvider(e.groupId).future);
    final myId = await ref.read(myMemberIdProvider(e.groupId).future);
    if (!mounted) return;
    final owed = {for (final s in shares) s.memberId: s.owedMinor};
    final weights = {
      for (final s in shares)
        if (s.weight != null) s.memberId: s.weight!.round(),
    };
    final SplitDraft draft;
    switch (e.splitMode) {
      case 'percent' || 'shares'
          when weights.length == shares.length && weights.isNotEmpty:
        draft = SplitDraft(
          mode: e.splitMode == 'percent' ? SplitMode.percent : SplitMode.shares,
          values: weights,
        );
      case 'equal':
        draft = SplitDraft.equal(owed.keys);
      default:
        // Exact, or a percent / shares expense from a client that did not keep
        // the weights: the owed amounts are the truth.
        draft = SplitDraft(mode: SplitMode.exact, values: owed);
    }
    String? by;
    if (myId != null && e.updatedByMemberId != myId) {
      final name = members
          .where((m) => m.id == e.updatedByMemberId)
          .map((m) => m.displayName)
          .firstOrNull;
      if (name != null) by = 'Edited by $name · ${timeAgo(e.updatedAt)}';
    }
    setState(() {
      _amount.text = minorToInputText(e.amountMinor, ref.read(currencyProvider));
      _description.text = e.description ?? '';
      _occurredAt = e.occurredAt;
      _groupId = e.groupId;
      _paidById = e.paidByMemberId;
      _draft = draft;
      _editedBy = by;
      _mirrorReady = true;
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    _counterparty.dispose();
    super.dispose();
  }

  String get _title {
    final action = _isEdit ? 'Edit' : 'New';
    switch (_type) {
      case RecordType.expense:
        return '$action expense';
      case RecordType.income:
        return '$action income';
      case RecordType.loanGiven:
        return '$action loan given';
      case RecordType.loanTaken:
        return '$action loan taken';
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final captionMuted =
        AppTextStyles.caption.copyWith(color: context.inkMuted);
    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
        actions: [
          if (_isEdit)
            IconButton(
              tooltip: _isMirror ? 'Delete for everyone' : 'Delete record',
              icon: const Icon(AppIcons.delete),
              onPressed: _confirmDelete,
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.xxxl),
          children: [
            if (widget.heroTag != null) ...[
              Center(
                child: MaybeHero(
                  tag: widget.heroTag,
                  // Must resolve to the SAME glyph as the source row, or the
                  // badge visibly swaps icon mid-flight.
                  child: IconBadge(_badgeIcon(ref),
                      tinted: _type != RecordType.expense),
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
            ],
            Text('Amount (${currency.code})', style: captionMuted),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _amount,
              autofocus: !_isEdit,
              style: AppTextStyles.amountInput.copyWith(color: context.ink),
              decoration: InputDecoration(
                prefixText: '${currency.symbol}  ',
                hintText: '0',
              ),
              keyboardType: moneyKeyboard(currency),
              inputFormatters: moneyInputFormatters(currency),
              validator: moneyValidator(currency),
            ),
            const SizedBox(height: AppSpacing.xl),
            AnimatedSize(
              duration: AppMotion.med,
              curve: AppMotion.enter,
              alignment: Alignment.topCenter,
              child: !_isLoan
                  ? const SizedBox(width: double.infinity)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          _type == RecordType.loanTaken
                              ? 'From whom'
                              : 'To whom',
                          style: captionMuted,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        TextFormField(
                          controller: _counterparty,
                          decoration: const InputDecoration(hintText: 'Name'),
                          validator: (v) {
                            if (!_isLoan) return null;
                            if (v == null || v.trim().isEmpty) return 'Required';
                            return null;
                          },
                        ),
                        const SizedBox(height: AppSpacing.xl),
                      ],
                    ),
            ),
            Text('Description', style: captionMuted),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _description,
              decoration: const InputDecoration(
                hintText: 'Optional note',
              ),
              maxLines: 2,
            ),
            AnimatedSize(
              duration: AppMotion.med,
              curve: AppMotion.enter,
              alignment: Alignment.topCenter,
              child: _isLoan
                  ? const SizedBox(width: double.infinity)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: AppSpacing.xl),
                        Text('Category', style: captionMuted),
                        const SizedBox(height: AppSpacing.sm),
                        _CategoryPicker(
                          selected: _selectedCategoryId,
                          onChanged: (id) =>
                              setState(() => _selectedCategoryId = id),
                          onAdd: _addCategory,
                        ),
                      ],
                    ),
            ),
            _buildSplit(currency),
            const SizedBox(height: AppSpacing.xl),
            Text('Date', style: captionMuted),
            const SizedBox(height: AppSpacing.sm),
            _DateField(
              value: _occurredAt,
              onPick: (d) => setState(() => _occurredAt = d),
            ),
            AnimatedSize(
              duration: AppMotion.med,
              curve: AppMotion.enter,
              alignment: Alignment.topCenter,
              child: !_isLoan
                  ? const SizedBox(width: double.infinity)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: AppSpacing.xl),
                        Text(
                          _type == RecordType.loanTaken
                              ? 'Expected repayment date'
                              : 'Expected return date',
                          style: captionMuted,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        _DateField(
                          value: _expectedReturnAt,
                          placeholder: 'Pick a date',
                          onPick: (d) =>
                              setState(() => _expectedReturnAt = d),
                          onClear: () =>
                              setState(() => _expectedReturnAt = null),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: AppSpacing.xxxl),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: context.palette.accent,
                foregroundColor: context.palette.onAccent,
              ),
              onPressed: _mirrorReady ? _save : null,
              child: Text(_isEdit ? 'Save changes' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }

  /// Mirrors `RecordTile`'s choice: loans keep their directional glyph,
  /// categorised money rows use the category's icon.
  IconData _badgeIcon(WidgetRef ref) {
    if (_type == RecordType.loanGiven) return AppIcons.loanGiven;
    if (_type == RecordType.loanTaken) return AppIcons.loanTaken;
    final cats = ref.watch(categoriesProvider).valueOrNull ?? const [];
    final name = _selectedCategoryId == null
        ? null
        : cats.where((c) => c.id == _selectedCategoryId).map((c) => c.name).firstOrNull;
    if (name != null) return iconForCategory(name);
    return _type == RecordType.expense ? AppIcons.expense : AppIcons.income;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final minor = parseMoneyMinor(_amount.text, ref.read(currencyProvider))!;
    final db = ref.read(databaseProvider);
    if (_isMirror || (_splitOn && _splitVisible)) {
      await _saveGroup(minor);
      return;
    }
    final id = widget.existing?.id;
    try {
      await _savePersonal(db, id, minor);
    } on GroupMirrorLockedException {
      if (mounted) _snack(_sharedExpenseMessage);
    }
  }

  Future<void> _savePersonal(AppDatabase db, String? id, int minor) async {
    await db.upsertRecord(RecordsCompanion(
      id: id == null ? const Value.absent() : Value(id),
      amountMinor: Value(minor),
      type: Value(_type),
      description: Value(_description.text.trim().isEmpty
          ? null
          : _description.text.trim()),
      occurredAt: Value(_occurredAt),
      counterparty: Value(_isLoan && _counterparty.text.trim().isNotEmpty
          ? _counterparty.text.trim()
          : null),
      expectedReturnAt: Value(_isLoan ? _expectedReturnAt : null),
      returned: Value(widget.existing?.returned ?? false),
      returnedAt: Value(widget.existing?.returnedAt),
      categoryId: Value(!_isLoan ? _selectedCategoryId : null),
    ));
    // If this income record mirrors a project payment, keep the payment's
    // amount and date in sync so the project's totals don't drift.
    final paymentId = widget.existing?.projectPaymentId;
    if (paymentId != null) {
      await db.syncProjectPaymentFromRecord(
        paymentId,
        amountMinor: minor,
        paidAt: _occurredAt,
      );
    }
    AppHaptics.success();
    if (mounted) Navigator.of(context).pop();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// Saves through the group path: one transaction (expense, shares, my
  /// mirror, outbox op), then a drain that the UI does not wait for.
  Future<void> _saveGroup(int minor) async {
    if (!_mirrorReady) return;
    final db = ref.read(databaseProvider);
    final sync = ref.read(groupSyncServiceProvider);
    final currency = ref.read(currencyProvider);
    final gid = _isMirror
        ? (await ref
                    .read(groupExpenseByIdProvider(widget.existing!.groupExpenseId!)
                        .future))
                ?.groupId ??
            _groupId
        : _effectiveGroup(_eligibleGroups());
    if (gid == null) return;
    final myId = await ref.read(myMemberIdProvider(gid).future);
    final members = await ref.read(groupMembersProvider(gid).future);
    if (!mounted) return;
    if (myId == null) {
      _snack('This group is still syncing — try again in a moment');
      return;
    }
    final draft = _draft ??
        SplitDraft.equal(
            members.where((m) => m.leftAt == null).map((m) => m.id));
    final result = draft.evaluate(minor);
    if (!result.isOk) {
      _snack(splitProblemText(result, draft, currency));
      return;
    }
    var paidBy = _paidById ?? myId;
    if (!members.any((m) => m.id == paidBy)) paidBy = myId;
    final cats = ref.read(categoriesProvider).valueOrNull ?? const [];
    final catName = cats
        .where((c) => c.id == _selectedCategoryId)
        .map((c) => c.name)
        .firstOrNull;
    final desc = _description.text.trim();
    await db.saveGroupExpense(
      expense: GroupExpensesCompanion.insert(
        id: widget.existing?.groupExpenseId ?? _uuid.v4(),
        groupId: gid,
        paidByMemberId: paidBy,
        amountMinor: minor,
        description: Value(desc.isEmpty ? null : desc),
        categoryName: Value(catName),
        occurredAt: _occurredAt,
        splitMode: draft.mode.name,
        createdByMemberId: myId,
        updatedByMemberId: myId,
      ),
      shares: result.shares!,
      myMemberId: myId,
      localCategoryId: _selectedCategoryId,
      weights: draft.weights,
      appCurrencyCode: currency.code,
    );
    unawaited(writeLastSplitGroup(gid));
    unawaited(sync.drain().then<void>((_) {}, onError: (_) {}));
    AppHaptics.success();
    if (mounted) Navigator.of(context).pop();
  }

  // ── Split section ──

  bool get _signedIn =>
      ref.watch(supabaseEnabledProvider) && ref.watch(isSignedInProvider);

  /// Groups a new expense can be split with: the group's amounts are in its
  /// own currency, so only groups in the app currency qualify (see the mirror
  /// invariant in CLAUDE.md).
  List<GroupRow> _eligibleGroups() {
    final code = ref.read(currencyProvider).code;
    final all = ref.read(groupsProvider).valueOrNull ?? const <GroupRow>[];
    if (_isMirror) return all;
    return [
      for (final g in all)
        if (g.deletedAt == null && g.currency == code) g,
    ];
  }

  bool get _splitVisible {
    if (_type != RecordType.expense) return false;
    if (_isMirror) return true;
    if (_isEdit) return false;
    final enabled =
        ref.read(supabaseEnabledProvider) && ref.read(isSignedInProvider);
    return enabled && _eligibleGroups().isNotEmpty;
  }

  String? _effectiveGroup(List<GroupRow> groups) {
    if (groups.isEmpty) return null;
    for (final id in [_groupId, _lastGroupId]) {
      if (id != null && groups.any((g) => g.id == id)) return id;
    }
    return groups.first.id;
  }

  Widget _buildSplit(CurrencyOption currency) {
    final signedIn = _signedIn; // watches, so sign-out hides the block
    final groups = _isMirror
        ? (ref.watch(groupsProvider).valueOrNull ?? const <GroupRow>[])
        : [
            for (final g
                in ref.watch(groupsProvider).valueOrNull ?? const <GroupRow>[])
              if (g.deletedAt == null && g.currency == currency.code) g,
          ];
    final visible = _type == RecordType.expense &&
        (_isMirror || (!_isEdit && signedIn && groups.isNotEmpty));
    final gid = visible ? _effectiveGroup(groups) : null;
    return AnimatedSize(
      duration: AppMotion.med,
      curve: AppMotion.enter,
      alignment: Alignment.topCenter,
      child: gid == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xl),
              child: _SplitBlock(
                key: ValueKey('split-$gid'),
                groups: groups,
                groupId: gid,
                on: _splitOn,
                locked: _isMirror,
                amount: _amount,
                currency: currency,
                draft: _draft,
                paidById: _paidById,
                editedBy: _editedBy,
                onToggle: (v) => setState(() {
                  _splitOn = v;
                  if (v) _groupId ??= gid;
                }),
                onGroup: (id) => setState(() {
                  _groupId = id;
                  _draft = null;
                  _paidById = null;
                }),
                onPaidBy: (id) => setState(() => _paidById = id),
                onDraft: (d) => setState(() => _draft = d),
              ),
            ),
    );
  }

  Future<void> _addCategory() async {
    final cats = ref.read(categoriesProvider).valueOrNull ?? [];
    final name = await promptForText(
      context,
      title: 'New category',
      hint: 'e.g. Food, Transport',
      confirmLabel: 'Add',
    );
    if (name == null || name.isEmpty || !mounted) return;
    final existing =
        cats.where((c) => c.name.toLowerCase() == name.toLowerCase());
    if (existing.isNotEmpty) {
      setState(() => _selectedCategoryId = existing.first.id);
      return;
    }
    final row = await ref.read(databaseProvider).addCategory(name);
    if (!mounted) return;
    setState(() => _selectedCategoryId = row.id);
  }

  Future<void> _confirmDelete() async {
    final db = ref.read(databaseProvider);
    final gid = widget.existing!.groupExpenseId;
    if (gid != null) {
      final ok = await confirmDestructive(
        context,
        title: 'Delete for everyone?',
        message: 'This removes the expense for every member of the group.',
        confirmLabel: 'Delete for everyone',
      );
      if (!ok) return;
      final sync = ref.read(groupSyncServiceProvider);
      await db.deleteGroupExpense(gid);
      unawaited(sync.drain().then<void>((_) {}, onError: (_) {}));
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final ok = await confirmDestructive(context, title: 'Delete record?');
    if (!ok) return;
    try {
      await db.deleteRecord(widget.existing!.id);
    } on GroupMirrorLockedException {
      if (mounted) _snack(_sharedExpenseMessage);
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }
}

class _CategoryPicker extends ConsumerWidget {
  const _CategoryPicker({
    required this.selected,
    required this.onChanged,
    required this.onAdd,
  });
  final String? selected;
  final ValueChanged<String?> onChanged;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cats = ref.watch(categoriesProvider).valueOrNull ?? [];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final cat in cats) ...[
            PillChip(
              size: PillSize.compact,
              label: cat.name,
              selected: selected == cat.id,
              onTap: () => onChanged(selected == cat.id ? null : cat.id),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          AddPillChip(size: PillSize.compact, onTap: onAdd),
        ],
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.value,
    required this.onPick,
    this.placeholder,
    this.onClear,
  });
  final DateTime? value;
  final String? placeholder;
  final ValueChanged<DateTime> onPick;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value ?? DateTime.now(),
          firstDate: DateTime(2000),
          lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
        );
        if (picked != null) onPick(picked);
      },
      borderRadius: BorderRadius.circular(AppRadii.inner),
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        decoration: BoxDecoration(
          border: Border.all(color: context.hairline),
          borderRadius: BorderRadius.circular(AppRadii.inner),
        ),
        child: Row(
          children: [
            Icon(AppIcons.calendar,
                size: AppIconSize.dense, color: context.ink),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                value != null
                    ? formatDate(value!)
                    : (placeholder ?? 'Pick a date'),
                style: AppTextStyles.body.copyWith(
                    color: value != null
                        ? context.ink
                        : context.inkSubtle),
              ),
            ),
            if (value != null && onClear != null)
              IconButton(
                tooltip: 'Clear date',
                icon: const Icon(AppIcons.close, size: AppIconSize.dense),
                onPressed: onClear,
              ),
          ],
        ),
      ),
    );
  }
}

/// Resolves members / summary for the section. Its own widget so the live
/// summary rebuilds on every keystroke without rebuilding the whole form.
class _SplitBlock extends ConsumerWidget {
  const _SplitBlock({
    super.key,
    required this.groups,
    required this.groupId,
    required this.on,
    required this.locked,
    required this.amount,
    required this.currency,
    required this.draft,
    required this.paidById,
    required this.editedBy,
    required this.onToggle,
    required this.onGroup,
    required this.onPaidBy,
    required this.onDraft,
  });

  final List<GroupRow> groups;
  final String groupId;
  final bool on;
  final bool locked;
  final TextEditingController amount;
  final CurrencyOption currency;
  final SplitDraft? draft;
  final String? paidById;
  final String? editedBy;
  final ValueChanged<bool> onToggle;
  final ValueChanged<String> onGroup;
  final ValueChanged<String> onPaidBy;
  final ValueChanged<SplitDraft> onDraft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(groupMembersProvider(groupId)).valueOrNull ??
        const <GroupMemberRow>[];
    final myId = ref.watch(myMemberIdProvider(groupId)).valueOrNull;
    final d = draft ??
        SplitDraft.equal(rows.where((m) => m.leftAt == null).map((m) => m.id));
    final involved = {...d.included, ...d.values.keys, ?paidById};
    final members = [
      for (final m in rows)
        if (m.leftAt == null || involved.contains(m.id))
          SplitMember(m.id, m.displayName, isMe: m.id == myId),
    ];
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: amount,
      builder: (context, v, _) {
        final total = parseMoneyMinor(v.text, currency) ?? 0;
        final res = d.evaluate(total);
        final mode = switch (d.mode) {
          SplitMode.equal => 'Equally among ${d.included.length}',
          SplitMode.exact => 'Exact amounts',
          SplitMode.percent => 'By percentage',
          SplitMode.shares => 'By shares',
        };
        final mine = myId == null ? null : res.shares?[myId];
        final String summary;
        if (res.needsAmount) {
          summary = mode;
        } else if (!res.isOk) {
          summary = splitProblemText(res, d, currency);
        } else {
          summary = '$mode · you owe ${formatMoney(mine ?? 0, currency)}';
        }
        return SplitSection(
          on: on,
          onToggle: onToggle,
          locked: locked,
          groups: groups,
          groupId: groupId,
          onGroup: onGroup,
          members: members,
          paidById: paidById ?? myId,
          onPaidBy: onPaidBy,
          summary: summary,
          summaryIsProblem: !res.isOk && !res.needsAmount,
          editedBy: editedBy,
          notInSplitNote: res.isOk && (mine ?? 0) == 0
              ? "You're not in this split — it won't appear in your spending."
              : null,
          onEdit: () async {
            final out = await showSplitEditor(
              context,
              totalMinor: total,
              members: members,
              currency: currency,
              initial: d,
            );
            if (out != null) onDraft(out);
          },
        );
      },
    );
  }
}
