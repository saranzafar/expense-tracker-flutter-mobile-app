import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/category_icons.dart';
import '../../../core/currency.dart';
import '../../../core/formatters.dart';
import '../../../core/haptics.dart';
import '../../../core/hero.dart';
import '../../../core/icons.dart';
import '../../../core/money_input.dart';
import '../../../core/motion.dart';
import '../../../core/routes.dart';
import '../../../core/theme.dart';
import '../../../core/widgets/icon_badge.dart';
import '../../../core/widgets/rolling_money.dart' show kHiddenAmountMask;
import '../../../core/widgets/sliding_segment.dart';
import '../../../data/database.dart';
import '../../../data/features.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../account/data/account_providers.dart';
import '../../groups/data/group_providers.dart';
import '../../groups/data/split_prefs.dart';
import '../../groups/ui/group_detail_page.dart';
import '../../groups/ui/split_editor_sheet.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/bin_restore.dart';
import '../../shared/family_drawer.dart';
import '../../shared/island/island.dart';
import '../../shared/pill_chip.dart';
import 'amount_keypad.dart';
import 'split_section.dart';

const _uuid = Uuid();
const _sharedExpenseMessage =
    'Shared expense — open it to edit or delete for everyone';

/// Opens the add / edit record drawer (brief §6): step 1 is the type, the
/// amount on a keypad, note, date, category and loan fields; step 2 is the
/// split. Completes when the drawer closes.
///
/// [existing] opens it prefilled. A record mirrored from a group expense
/// opens in group mode: the whole bill, payer and split, and "Delete for
/// everyone". [presetGroupId] starts a new expense already split with that
/// group; [startWithSplit] starts a new expense with the split already on,
/// on the keypad step (the "+" tray's Split: the split step has nothing to
/// divide until there is an amount). Both fall back to a personal expense when no group qualifies.
Future<void> openRecordForm(
  BuildContext context, {
  required RecordType type,
  RecordRow? existing,
  String? presetGroupId,
  bool startWithSplit = false,
}) {
  final form = RecordFormModel(
    container: ProviderScope.containerOf(context, listen: false),
    type: type,
    existing: existing,
    presetGroupId: presetGroupId,
    startWithSplit: startWithSplit,
  );
  RecordFormNav nav(FamilyDrawerController<void> c) => RecordFormNav(
        toSplit: () => c.next(1),
        back: () {
          if (!c.back()) c.next(0);
        },
        close: () => c.close(),
      );
  return showFamilyDrawer<void>(
    context,
    semanticsLabel: form.detailsTitle.value,
    steps: [
      FamilyDrawerStep<void>(
        titleListenable: form.detailsTitle,
        builder: (_, c) => RecordDetailsStep(form: form, nav: nav(c)),
        actions: (_, c) => RecordDetailsActions(form: form, nav: nav(c)),
      ),
      FamilyDrawerStep<void>(
        titleListenable: form.splitTitle,
        builder: (_, c) => RecordSplitStep(form: form),
        actions: (_, c) => RecordSplitActions(form: form, nav: nav(c)),
      ),
    ],
  );
}

/// How a step moves: the drawer's controller, or [RecordFormPage]'s own
/// step index.
class RecordFormNav {
  const RecordFormNav({
    required this.toSplit,
    required this.back,
    required this.close,
  });
  final VoidCallback toSplit;
  final VoidCallback back;
  final VoidCallback close;
}

/// The record form as a pushed page: the same two steps as the drawer, for
/// call sites that still push a page. New code should call [openRecordForm].
class RecordFormPage extends ConsumerStatefulWidget {
  const RecordFormPage({
    super.key,
    required this.type,
    this.existing,
    this.heroTag,
    this.presetGroupId,
    this.startWithSplit = false,
  });

  final RecordType type;
  final RecordRow? existing;

  /// Opens the form with the split already on for this group — the group
  /// page's Add expense button. Null everywhere else.
  final String? presetGroupId;
  final bool startWithSplit;

  /// Supplied by the list that pushed this page, so the row's badge can fly
  /// here. Null for pushes with no origin, in which case there is no flight.
  final Object? heroTag;

  @override
  ConsumerState<RecordFormPage> createState() => _RecordFormPageState();
}

class _RecordFormPageState extends ConsumerState<RecordFormPage> {
  late final RecordFormModel _form = RecordFormModel(
    container: ProviderScope.containerOf(context, listen: false),
    type: widget.type,
    existing: widget.existing,
    presetGroupId: widget.presetGroupId,
    startWithSplit: widget.startWithSplit,
  );
  // Always the keypad first: with [RecordFormPage.startWithSplit] the
  // split is already on, but the split step has nothing to divide until an
  // amount is typed.
  int _step = 0;

  late final RecordFormNav _nav = RecordFormNav(
    toSplit: () => setState(() => _step = 1),
    back: () => _step == 1
        ? setState(() => _step = 0)
        : Navigator.of(context).maybePop(),
    close: () {
      if (mounted) Navigator.of(context).pop();
    },
  );

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final title = _step == 0 ? _form.detailsTitle : _form.splitTitle;
    return PopScope(
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _step = 0);
      },
      child: Scaffold(
        appBar: AppBar(
          title: ValueListenableBuilder<String>(
            valueListenable: title,
            builder: (_, t, _) => Text(t),
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xl, AppSpacing.sm, AppSpacing.xl, AppSpacing.lg),
                child: AnimatedSwitcher(
                  duration: reduce ? AppMotion.instant : AppMotion.enterDuration,
                  switchInCurve: AppMotion.enter,
                  switchOutCurve: AppMotion.exit,
                  child: _step == 0
                      ? RecordDetailsStep(
                          key: const ValueKey(0),
                          form: _form,
                          nav: _nav,
                          heroTag: widget.heroTag,
                        )
                      : RecordSplitStep(key: const ValueKey(1), form: _form),
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
                child: _step == 0
                    ? RecordDetailsActions(form: _form, nav: _nav)
                    : RecordSplitActions(form: _form, nav: _nav),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// State
// ─────────────────────────────────────────────────────────────────────────

/// Everything the record drawer has typed or picked, plus the save paths.
///
/// Holds plain values only (no TextEditingControllers): the text fields own
/// their controllers and dispose them with their own State, because the
/// drawer keeps painting for a moment after its future completes. For the
/// same reason the drawer never disposes this model; it has no resources of
/// its own and goes with its last listener.
class RecordFormModel extends ChangeNotifier {
  RecordFormModel({
    required this.container,
    required RecordType type,
    this.existing,
    String? presetGroupId,
    bool startWithSplit = false,
  })  : type = existing?.type ?? type,
        amountText = existing == null
            ? ''
            : minorToInputText(
                existing.amountMinor, container.read(currencyProvider)),
        note = existing?.description ?? '',
        counterparty = existing?.counterparty ?? '',
        occurredAt = existing?.occurredAt ?? DateTime.now(),
        expectedReturnAt = existing?.expectedReturnAt,
        categoryId = existing?.categoryId {
    if (isMirror) {
      splitOn = true;
      mirrorReady = false;
      unawaited(_loadMirror());
    } else if (!isEdit && (presetGroupId != null || startWithSplit)) {
      splitOn = true;
      groupId = presetGroupId;
    }
    if (!isEdit) unawaited(_loadLastGroup());
    _retitle();
  }

  final ProviderContainer container;
  final RecordRow? existing;

  RecordType type;
  String amountText;
  String note;
  String counterparty;
  DateTime occurredAt;
  DateTime? expectedReturnAt;
  String? categoryId;

  bool splitOn = false;
  String? groupId;
  String? paidById;

  /// Null = the default: equal among every active member.
  SplitDraft? draft;
  String? lastGroupId;

  /// Editing a group-mirrored record: the expense is the source of truth, so
  /// Save is held until it has loaded.
  bool mirrorReady = true;
  String? editedBy;
  bool saving = false;

  /// Bumped when values are loaded from outside (the mirror), so text fields
  /// that own their controllers know to take the new text.
  int loadGeneration = 0;

  final ValueNotifier<String> detailsTitle = ValueNotifier('');
  final ValueNotifier<String> splitTitle = ValueNotifier('Split');

  bool _disposed = false;

  bool get isEdit => existing != null;
  bool get isMirror => existing?.groupExpenseId != null;
  bool get isLoan =>
      type == RecordType.loanGiven || type == RecordType.loanTaken;

  /// The ledger's currency: what personal records and mirrors are in.
  CurrencyOption get appCurrency => container.read(currencyProvider);

  /// Set by [_loadMirror] in group mode: the bill is typed, parsed and shown
  /// in the group's own currency, which can differ from the app's (an
  /// expense in another-currency group, opened through a stand-in record).
  CurrencyOption? groupCurrency;

  /// The currency the amount field, keypad and split use.
  CurrencyOption get currency => groupCurrency ?? appCurrency;
  int get amountMinor => parseMoneyMinor(amountText, currency) ?? 0;

  bool get canSave =>
      mirrorReady &&
      !saving &&
      amountMinor > 0 &&
      (!isLoan || counterparty.trim().isNotEmpty);

  @override
  void dispose() {
    _disposed = true;
    detailsTitle.dispose();
    splitTitle.dispose();
    super.dispose();
  }

  void _changed() {
    if (_disposed) return;
    _retitle();
    notifyListeners();
  }

  void _retitle() {
    final action = isEdit ? 'Edit' : 'New';
    detailsTitle.value = switch (type) {
      RecordType.expense => '$action expense',
      RecordType.income => '$action income',
      RecordType.loanGiven => '$action loan given',
      RecordType.loanTaken => '$action loan taken',
    };
    final m = amountMinor;
    splitTitle.value = m > 0 ? 'Split ${formatMoney(m, currency)}' : 'Split';
  }

  void setType(RecordType t) {
    if (t == type) return;
    type = t;
    _changed();
  }

  void pressKey(String key) {
    final next = applyKeypadKey(amountText, key, currency);
    if (next == amountText) return;
    amountText = next;
    _changed();
  }

  void setNote(String v) => note = v;

  void setCounterparty(String v) {
    final wasEmpty = counterparty.trim().isEmpty;
    counterparty = v;
    if (wasEmpty != v.trim().isEmpty) _changed();
  }

  void setDate(DateTime d) {
    occurredAt = d;
    _changed();
  }

  void setExpected(DateTime? d) {
    expectedReturnAt = d;
    _changed();
  }

  void setCategory(String? id) {
    categoryId = id;
    _changed();
  }

  void setSplit(bool on, {String? group}) {
    splitOn = on;
    if (on) groupId ??= group;
    _changed();
  }

  void setGroup(String id) {
    groupId = id;
    draft = null;
    paidById = null;
    _changed();
  }

  void setPaidBy(String id) {
    paidById = id;
    _changed();
  }

  void setDraft(SplitDraft d) {
    draft = d;
    _changed();
  }

  /// Reads a provider's future while holding a listener, so an autoDispose
  /// provider can't be torn down before it resolves.
  Future<T> _readFuture<T>(ProviderListenable<Future<T>> p) async {
    final sub = container.listen<Future<T>>(p, (_, _) {});
    try {
      return await sub.read();
    } finally {
      sub.close();
    }
  }

  Future<void> _loadLastGroup() async {
    lastGroupId = await readLastSplitGroup();
    _changed();
  }

  /// Fills the form from the group expense behind a mirrored record: the
  /// record only holds my share, but the amount here is the whole bill.
  Future<void> _loadMirror() async {
    final id = existing!.groupExpenseId!;
    final e = await _readFuture(groupExpenseByIdProvider(id).future);
    if (e == null || e.deletedAt != null) {
      mirrorReady = true;
      _changed();
      return;
    }
    final shares = await _readFuture(groupSharesForExpenseProvider(id).future);
    final members = await _readFuture(groupMembersProvider(e.groupId).future);
    final myId = await _readFuture(myMemberIdProvider(e.groupId).future);
    // From the groups list (already loaded for the split section) rather
    // than a per-id query. Not found (a group since left): the app currency.
    final groups = await _readFuture(groupsProvider.future);
    final group = groups.where((g) => g.id == e.groupId).firstOrNull;
    if (group != null) groupCurrency = currencyByCode(group.currency);
    final owed = {for (final s in shares) s.memberId: s.owedMinor};
    final weights = {
      for (final s in shares)
        if (s.weight != null) s.memberId: s.weight!.round(),
    };
    final SplitDraft d;
    switch (e.splitMode) {
      case 'percent' || 'shares'
          when weights.length == shares.length && weights.isNotEmpty:
        d = SplitDraft(
          mode: e.splitMode == 'percent' ? SplitMode.percent : SplitMode.shares,
          values: weights,
        );
      case 'equal':
        d = SplitDraft.equal(owed.keys);
      default:
        // Exact, or a percent / shares expense from a client that did not keep
        // the weights: the owed amounts are the truth.
        d = SplitDraft(mode: SplitMode.exact, values: owed);
    }
    String? by;
    if (myId != null && e.updatedByMemberId != myId) {
      final name = members
          .where((m) => m.id == e.updatedByMemberId)
          .map((m) => m.displayName)
          .firstOrNull;
      if (name != null) by = 'Edited by $name · ${timeAgo(e.updatedAt)}';
    }
    amountText = minorToInputText(e.amountMinor, currency);
    note = e.description ?? '';
    occurredAt = e.occurredAt;
    groupId = e.groupId;
    paidById = e.paidByMemberId;
    draft = d;
    editedBy = by;
    mirrorReady = true;
    loadGeneration++;
    _changed();
  }

  // ── Split eligibility ──

  /// Groups a new expense can be split with: the group's amounts are in its
  /// own currency, so only groups in the app currency qualify (see the mirror
  /// invariant in CLAUDE.md). A mirror keeps its own group whatever it is.
  List<GroupRow> eligibleGroups(List<GroupRow> all) {
    if (isMirror) return all;
    final code = appCurrency.code;
    // Only groups the signed-in account is a member of: another account's
    // cached group would queue the split under a non-member.
    final writable =
        container.read(writableGroupIdsProvider).valueOrNull ?? const {};
    return [
      for (final g in all)
        if (g.deletedAt == null && g.currency == code && writable.contains(g.id))
          g,
    ];
  }

  /// A mirror of another account's group (cached after a switch) cannot be
  /// changed from here: the op would be queued under a non-member.
  bool _groupReadOnly(String gid) {
    final writable =
        container.read(writableGroupIdsProvider).valueOrNull ?? const {};
    if (writable.contains(gid)) return false;
    container.read(islandProvider.notifier).showWarning(
        AppIcons.info,
        'This group belongs to another account on this phone. '
        'Switch back to it to change this expense.');
    return true;
  }

  /// Whether this record can be split at all: an expense, and either already
  /// a mirror or new, signed in, with a group in the app currency. A personal
  /// record cannot be converted into a split.
  bool splitAllowed({
    required bool signedIn,
    required List<GroupRow> groups,
  }) {
    if (type != RecordType.expense) return false;
    if (isMirror) return true;
    if (isEdit) return false;
    return signedIn && eligibleGroups(groups).isNotEmpty;
  }

  String? effectiveGroup(List<GroupRow> groups) {
    if (groups.isEmpty) return null;
    for (final id in [groupId, lastGroupId]) {
      if (id != null && groups.any((g) => g.id == id)) return id;
    }
    return groups.first.id;
  }

  bool _splitAllowedNow() => splitAllowed(
        signedIn: container.read(featureAvailabilityProvider).split &&
            container.read(isSignedInProvider),
        groups: container.read(groupsProvider).valueOrNull ?? const [],
      );

  String? _categoryName() {
    final cats = container.read(categoriesProvider).valueOrNull ?? const [];
    return cats.where((c) => c.id == categoryId).map((c) => c.name).firstOrNull;
  }

  // ── Save ──

  /// Saves and closes. Group path when split (or a mirror), personal path
  /// otherwise; then one success haptic and an island confirmation.
  Future<void> save(BuildContext context, RecordFormNav nav) async {
    if (!canSave) return;
    final minor = amountMinor;
    saving = true;
    _changed();
    try {
      if (isMirror || (splitOn && _splitAllowedNow())) {
        await _saveGroup(context, nav, minor);
      } else {
        await _savePersonal(context, nav, minor);
      }
    } finally {
      saving = false;
      _changed();
    }
  }

  Future<void> _savePersonal(
      BuildContext context, RecordFormNav nav, int minor) async {
    final db = container.read(databaseProvider);
    final desc = note.trim();
    final who = counterparty.trim();
    try {
      await db.upsertRecord(RecordsCompanion(
        id: existing == null ? const Value.absent() : Value(existing!.id),
        amountMinor: Value(minor),
        type: Value(type),
        description: Value(desc.isEmpty ? null : desc),
        occurredAt: Value(occurredAt),
        counterparty: Value(isLoan && who.isNotEmpty ? who : null),
        expectedReturnAt: Value(isLoan ? expectedReturnAt : null),
        returned: Value(existing?.returned ?? false),
        returnedAt: Value(existing?.returnedAt),
        categoryId: Value(!isLoan ? categoryId : null),
      ));
    } on GroupMirrorLockedException {
      if (context.mounted) await _explainLocked(context, nav, forDelete: false);
      return;
    }
    // If this income record mirrors a project payment, keep the payment's
    // amount and date in sync so the project's totals don't drift.
    final paymentId = existing?.projectPaymentId;
    if (paymentId != null) {
      await db.syncProjectPaymentFromRecord(
        paymentId,
        amountMinor: minor,
        paidAt: occurredAt,
      );
    }
    AppHaptics.success();
    nav.close();
    final what = switch (type) {
      RecordType.loanGiven => 'lent to $who',
      RecordType.loanTaken => 'borrowed from $who',
      RecordType.income => _categoryName() ?? 'Income',
      RecordType.expense => _categoryName() ?? 'Expense',
    };
    final money = container.read(balanceHiddenProvider)
        ? kHiddenAmountMask
        : formatMoney(minor, currency);
    container
        .read(islandProvider.notifier)
        .showSaved('Saved',
            subtitle: '$money $what',
            // Income keeps its own tone and glyph: money to you.
            tone: type == RecordType.income
                ? IslandTone.income
                : IslandTone.success,
            icon: type == RecordType.income ? AppIcons.income : null);
  }

  /// Saves through the group path: one transaction (expense, shares, my
  /// mirror, outbox op), then a drain that the UI does not wait for.
  Future<void> _saveGroup(
      BuildContext context, RecordFormNav nav, int minor) async {
    final island = container.read(islandProvider.notifier);
    final gid = isMirror
        ? (await _readFuture(
                    groupExpenseByIdProvider(existing!.groupExpenseId!).future))
                ?.groupId ??
            groupId
        : effectiveGroup(eligibleGroups(
            container.read(groupsProvider).valueOrNull ?? const []));
    if (gid == null) return;
    if (!context.mounted || _groupReadOnly(gid)) return;
    final myId = await _readFuture(myMemberIdProvider(gid).future);
    final members = await _readFuture(groupMembersProvider(gid).future);
    if (myId == null) {
      island.showInfo(
          AppIcons.sync, 'This group is still syncing — try again in a moment');
      return;
    }
    final d = draft ??
        SplitDraft.equal(
            members.where((m) => m.leftAt == null).map((m) => m.id));
    final result = d.evaluate(minor, stepMinor: splitStepMinor(currency));
    if (!result.isOk) {
      // The split step shows what is wrong, in place.
      nav.toSplit();
      return;
    }
    var paidBy = paidById ?? myId;
    if (!members.any((m) => m.id == paidBy)) paidBy = myId;
    final desc = note.trim();
    final db = container.read(databaseProvider);
    await db.saveGroupExpense(
      expense: GroupExpensesCompanion.insert(
        id: existing?.groupExpenseId ?? _uuid.v4(),
        groupId: gid,
        paidByMemberId: paidBy,
        amountMinor: minor,
        description: Value(desc.isEmpty ? null : desc),
        categoryName: Value(_categoryName()),
        occurredAt: occurredAt,
        splitMode: d.mode.name,
        createdByMemberId: myId,
        updatedByMemberId: myId,
      ),
      shares: result.shares!,
      myMemberId: myId,
      localCategoryId: categoryId,
      weights: d.weights,
      appCurrencyCode: appCurrency.code,
    );
    unawaited(writeLastSplitGroup(gid));
    unawaited(container
        .read(groupSyncServiceProvider)
        .drain()
        .then<void>((_) {}, onError: (_) {}));
    AppHaptics.success();
    nav.close();
    final groups = container.read(groupsProvider).valueOrNull ?? const [];
    final name =
        groups.where((g) => g.id == gid).map((g) => g.name).firstOrNull;
    final o = splitOutcome(d, minor, myId, paidBy, currency);
    final sub = o == null
        ? null
        : o.iPaid
            ? (o.lent > 0 ? 'you lent ${formatMoney(o.lent, currency)}' : null)
            : (o.owe > 0 ? 'you owe ${formatMoney(o.owe, currency)}' : null);
    island.showSaved(name == null ? 'Split saved' : 'Split with $name',
        subtitle: sub, subtitlePositive: o != null && o.iPaid && o.lent > 0);
  }

  // ── Delete ──

  Future<void> delete(BuildContext context, RecordFormNav nav) async {
    final db = container.read(databaseProvider);
    final gid = existing!.groupExpenseId;
    if (gid != null) {
      final expense = await _readFuture(groupExpenseByIdProvider(gid).future);
      if (!context.mounted) return;
      if (expense != null && _groupReadOnly(expense.groupId)) return;
      final ok = await confirmDestructive(
        context,
        title: 'Delete for everyone?',
        message: 'This removes the expense for every member of the group.',
        confirmLabel: 'Delete for everyone',
      );
      if (!ok) return;
      await db.deleteGroupExpense(gid);
      unawaited(container
          .read(groupSyncServiceProvider)
          .drain()
          .then<void>((_) {}, onError: (_) {}));
      nav.close();
      return;
    }
    final ok = await confirmDestructive(context, title: 'Delete record?');
    if (!ok) return;
    try {
      final binId = await db.deleteRecord(existing!.id);
      if (binId != null) {
        container.read(islandProvider.notifier).showUndo(
              'Moved to bin',
              () => restoreBinnedWithFeedback(
                db,
                container.read(islandProvider.notifier),
                binId,
              ),
            );
      }
    } on GroupMirrorLockedException {
      if (context.mounted) await _explainLocked(context, nav, forDelete: true);
      return;
    }
    nav.close();
  }

  /// The record turned out to mirror a group expense (it became one after
  /// this form opened): it can only be changed from the group. Offers the way
  /// there.
  Future<void> _explainLocked(BuildContext context, RecordFormNav nav,
      {required bool forDelete}) async {
    final db = container.read(databaseProvider);
    final row = await (db.select(db.records)
          ..where((r) => r.id.equals(existing!.id)))
        .getSingleOrNull();
    final expenseId = row?.groupExpenseId;
    final expense = expenseId == null
        ? null
        : await _readFuture(groupExpenseByIdProvider(expenseId).future);
    if (!context.mounted) return;
    final navigator = Navigator.of(context);
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final p = ctx.palette;
        return AlertDialog(
          backgroundColor: p.raised,
          surfaceTintColor: p.raised,
          title: const Text('Shared expense'),
          titleTextStyle: AppTextStyles.title.copyWith(color: p.label),
          content: const Text(_sharedExpenseMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            if (expense != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(forDelete ? 'Open in group' : 'Edit in group'),
              ),
          ],
        );
      },
    );
    if (go != true || expense == null) return;
    nav.close();
    unawaited(navigator
        .push(AppRoute.page<void>(GroupDetailPage(groupId: expense.groupId))));
  }
}

// ─────────────────────────────────────────────────────────────────────────
// Step 1: details
// ─────────────────────────────────────────────────────────────────────────

const _typeOptions = [
  SegmentOption(RecordType.expense, 'Expense'),
  SegmentOption(RecordType.income, 'Income'),
  SegmentOption(RecordType.loanGiven, 'Lent'),
  SegmentOption(RecordType.loanTaken, 'Borrowed'),
];

/// Wraps [child] in an AnimatedSize, left out under reduced motion (a
/// zero-duration AnimatedSize asserts).
Widget _grow(BuildContext context, Widget child) =>
    MediaQuery.disableAnimationsOf(context)
        ? child
        : AnimatedSize(
            duration: AppMotion.height,
            curve: AppMotion.heightCurve,
            alignment: Alignment.topCenter,
            child: child,
          );

/// Step 1 of the record drawer: type, amount + keypad, note and date,
/// loan fields or category chips, and the split card when split is on.
class RecordDetailsStep extends ConsumerWidget {
  const RecordDetailsStep({
    super.key,
    required this.form,
    required this.nav,
    this.heroTag,
  });

  final RecordFormModel form;
  final RecordFormNav nav;
  final Object? heroTag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(currencyProvider);
    final signedIn = ref.watch(featureAvailabilityProvider).split &&
        ref.watch(isSignedInProvider);
    final loansOn =
        ref.watch(featureAvailabilityProvider.select((f) => f.loans));
    final allGroups =
        ref.watch(groupsProvider).valueOrNull ?? const <GroupRow>[];
    // eligibleGroups reads the writable set; rebuild when it lands.
    ref.watch(writableGroupIdsProvider);
    final p = context.palette;
    return ListenableBuilder(
      listenable: form,
      builder: (context, _) {
        // The group's currency in group mode, else the app's.
        final currency = form.currency;
        final splitShown = form.splitOn &&
            form.splitAllowed(signedIn: signedIn, groups: allGroups);
        final groups = form.eligibleGroups(allGroups);
        final gid = splitShown ? form.effectiveGroup(groups) : null;
        final hint = form.amountMinor == 0
            ? 'Enter an amount'
            : (form.isLoan && form.counterparty.trim().isEmpty
                ? (form.type == RecordType.loanTaken
                    ? 'Add who you borrowed from'
                    : 'Add who you lent to')
                : null);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (heroTag != null) ...[
              Center(
                child: MaybeHero(
                  tag: heroTag,
                  // Must resolve to the SAME glyph as the source row, or the
                  // badge visibly swaps icon mid-flight.
                  child: IconBadge(_badgeIcon(ref),
                      tinted: form.type != RecordType.expense),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            // Changing a saved record's type would strand what hangs off it
            // (instalments, a project payment), so edits keep their type.
            if (!form.isEdit) ...[
              SlidingSegment<RecordType>(
                // Loans hidden: no Lent / Borrowed for a new record.
                options: loansOn ? _typeOptions : _typeOptions.sublist(0, 2),
                selected: form.type,
                onChanged: form.setType,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            Center(
              child: AmountDisplay(
                key: const ValueKey('record-amount'),
                text: form.amountText,
                currency: currency,
              ),
            ),
            Row(
              children: [
                Expanded(child: _NoteField(form: form)),
                const SizedBox(width: AppSpacing.sm),
                _DateChip(
                  value: form.occurredAt,
                  semanticPrefix: 'Date',
                  onPick: form.setDate,
                ),
              ],
            ),
            _grow(
              context,
              !form.isLoan
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _CounterpartyField(form: form),
                          const SizedBox(height: AppSpacing.sm),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: _DateChip(
                              value: form.expectedReturnAt,
                              semanticPrefix: form.type == RecordType.loanTaken
                                  ? 'Expected repayment date'
                                  : 'Expected return date',
                              placeholder: form.type == RecordType.loanTaken
                                  ? 'Repay by…'
                                  : 'Expected back…',
                              onPick: form.setExpected,
                              onClear: () => form.setExpected(null),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
            _grow(
              context,
              form.isLoan
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs),
                      child: _CategoryChips(form: form),
                    ),
            ),
            _grow(
              context,
              gid == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: _SplitCard(
                        form: form,
                        groups: groups,
                        groupId: gid,
                        onOpen: nav.toSplit,
                      ),
                    ),
            ),
            const SizedBox(height: AppSpacing.md),
            AmountKeypad(currency: currency, onKey: form.pressKey),
            const SizedBox(height: AppSpacing.sm),
            // Why Save is off, said once, in words. The line keeps its height
            // when there is nothing to say: the drawer is bottom-anchored, so
            // dropping it on the first key press would shift the chips and
            // keys under the finger mid-typing.
            Visibility(
              visible: hint != null,
              maintainSize: true,
              maintainAnimation: true,
              maintainState: true,
              child: Text(
                hint ?? 'Enter an amount',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.caption.copyWith(color: p.labelSecondary),
              ),
            ),
          ],
        );
      },
    );
  }

  /// Mirrors RecordTile's choice: loans keep their directional glyph,
  /// categorised money rows use the category's icon.
  IconData _badgeIcon(WidgetRef ref) {
    if (form.type == RecordType.loanGiven) return AppIcons.loanGiven;
    if (form.type == RecordType.loanTaken) return AppIcons.loanTaken;
    final cats = ref.watch(categoriesProvider).valueOrNull ?? const [];
    final name = cats
        .where((c) => c.id == form.categoryId)
        .map((c) => c.name)
        .firstOrNull;
    if (name != null) return iconForCategory(name);
    return form.type == RecordType.expense ? AppIcons.expense : AppIcons.income;
  }
}

/// The pinned action row of step 1: [Delete] [Split…] [Save].
class RecordDetailsActions extends ConsumerWidget {
  const RecordDetailsActions({
    super.key,
    required this.form,
    required this.nav,
  });

  final RecordFormModel form;
  final RecordFormNav nav;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(featureAvailabilityProvider).split &&
        ref.watch(isSignedInProvider);
    final allGroups =
        ref.watch(groupsProvider).valueOrNull ?? const <GroupRow>[];
    // eligibleGroups reads the writable set; rebuild when it lands.
    ref.watch(writableGroupIdsProvider);
    return ListenableBuilder(
      listenable: form,
      builder: (context, _) {
        final allowed =
            form.splitAllowed(signedIn: signedIn, groups: allGroups);
        final splitting = allowed && form.splitOn;
        return Row(
          children: [
            if (form.isEdit) ...[
              _DeleteButton(
                tooltip:
                    form.isMirror ? 'Delete for everyone' : 'Delete record',
                onPressed: () => form.delete(context, nav),
              ),
              const SizedBox(width: AppSpacing.sm),
            ],
            if (allowed && !form.splitOn) ...[
              Expanded(
                child: _SecondaryButton(
                  key: const ValueKey('record-split'),
                  icon: AppIcons.split,
                  label: 'Split…',
                  tooltip: 'Split with group',
                  onPressed: () {
                    form.setSplit(true,
                        group: form
                            .effectiveGroup(form.eligibleGroups(allGroups)));
                    nav.toSplit();
                  },
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
            ],
            Expanded(
              child: _PrimaryButton(
                label: form.isEdit
                    ? 'Save changes'
                    : (splitting ? 'Save split' : 'Save'),
                onPressed: form.canSave ? () => form.save(context, nav) : null,
              ),
            ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// Step 2: split
// ─────────────────────────────────────────────────────────────────────────

/// Resolves the group's members for the split UI and the default draft.
({List<SplitMember> members, SplitDraft draft, String? myId}) _resolveSplit(
    WidgetRef ref, RecordFormModel form, String groupId) {
  final rows = ref.watch(groupMembersProvider(groupId)).valueOrNull ??
      const <GroupMemberRow>[];
  final myId = ref.watch(myMemberIdProvider(groupId)).valueOrNull;
  final d = form.draft ??
      SplitDraft.equal(rows.where((m) => m.leftAt == null).map((m) => m.id));
  final involved = {...d.included, ...d.values.keys, ?form.paidById};
  final members = [
    for (final m in rows)
      if (m.leftAt == null || involved.contains(m.id))
        SplitMember(m.id, m.displayName, isMe: m.id == myId),
  ];
  // "You" first: the strip reads from your point of view. (Stable sort.)
  final ordered = [
    ...members.where((m) => m.isMe),
    ...members.where((m) => !m.isMe),
  ];
  return (members: ordered, draft: d, myId: myId);
}

class _SplitCard extends ConsumerWidget {
  const _SplitCard({
    required this.form,
    required this.groups,
    required this.groupId,
    required this.onOpen,
  });

  final RecordFormModel form;
  final List<GroupRow> groups;
  final String groupId;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = _resolveSplit(ref, form, groupId);
    // Re-resolves when the app currency changes; the group one is fixed.
    ref.watch(currencyProvider);
    final currency = form.currency;
    final total = form.amountMinor;
    final res = s.draft.evaluate(
      total,
      stepMinor: splitStepMinor(currency),
    );
    final mine = s.myId == null ? null : res.shares?[s.myId];
    final name =
        groups.where((g) => g.id == groupId).map((g) => g.name).firstOrNull ??
            'group';
    return SplitSummaryCard(
      groupName: name,
      summary: splitModeSummary(s.draft, total, s.myId, currency,
          paidById: form.paidById),
      summaryIsProblem: !res.isOk && !res.needsAmount,
      editedBy: form.editedBy,
      notInSplitNote: res.isOk && (mine ?? 0) == 0
          ? "You're not in this split — it won't appear in your spending."
          : null,
      onOpen: onOpen,
      onRemove: form.isMirror ? null : () => form.setSplit(false),
    );
  }
}

/// Step 2 of the record drawer: group, payer, and how the bill is divided.
class RecordSplitStep extends ConsumerWidget {
  const RecordSplitStep({super.key, required this.form});
  final RecordFormModel form;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appCurrency = ref.watch(currencyProvider);
    final allGroups =
        ref.watch(groupsProvider).valueOrNull ?? const <GroupRow>[];
    // eligibleGroups reads the writable set; rebuild when it lands.
    ref.watch(writableGroupIdsProvider);
    return ListenableBuilder(
      listenable: form,
      builder: (context, _) {
        final groups = form.eligibleGroups(allGroups);
        final gid = form.effectiveGroup(groups);
        if (gid == null) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
            child: Text(
              'No group in ${appCurrency.code} to split with yet.',
              textAlign: TextAlign.center,
              style: AppTextStyles.rowTitle
                  .copyWith(color: context.palette.labelSecondary),
            ),
          );
        }
        return Consumer(
          builder: (context, ref, _) {
            final s = _resolveSplit(ref, form, gid);
            return SplitSection(
              key: ValueKey('split-$gid'),
              groups: groups,
              groupId: gid,
              locked: form.isMirror,
              onGroup: form.setGroup,
              members: s.members,
              myId: s.myId,
              paidById: form.paidById,
              onPaidBy: form.setPaidBy,
              totalMinor: form.amountMinor,
              currency: form.currency,
              draft: s.draft,
              onDraft: form.setDraft,
              editedBy: form.editedBy,
            );
          },
        );
      },
    );
  }
}

/// The pinned action row of step 2: [‹ Back] [Save split].
class RecordSplitActions extends ConsumerWidget {
  const RecordSplitActions({
    super.key,
    required this.form,
    required this.nav,
  });

  final RecordFormModel form;
  final RecordFormNav nav;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allGroups =
        ref.watch(groupsProvider).valueOrNull ?? const <GroupRow>[];
    // eligibleGroups reads the writable set; rebuild when it lands.
    ref.watch(writableGroupIdsProvider);
    return ListenableBuilder(
      listenable: form,
      builder: (context, _) => Consumer(
        builder: (context, ref, _) {
          final gid = form.effectiveGroup(form.eligibleGroups(allGroups));
          final ok = gid != null &&
              _resolveSplit(ref, form, gid)
                  .draft
                  .evaluate(
                    form.amountMinor,
                    stepMinor: splitStepMinor(form.currency),
                  )
                  .isOk;
          return Row(
            children: [
              Expanded(
                child: _SecondaryButton(
                  icon: AppIcons.back,
                  label: 'Back',
                  onPressed: nav.back,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _PrimaryButton(
                  label: form.isEdit ? 'Save changes' : 'Save split',
                  onPressed:
                      ok && form.canSave ? () => form.save(context, nav) : null,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────
// Pieces
// ─────────────────────────────────────────────────────────────────────────

/// Ink fill, card-coloured text (brief §1 primary button).
class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(AppSpacing.tapTarget),
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
        disabledBackgroundColor: p.fill,
        disabledForegroundColor: p.labelTertiary,
        textStyle: AppTextStyles.button,
      ),
      onPressed: onPressed,
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

/// Fill, ink text (brief §1 secondary button).
class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tooltip,
  });
  final String label;
  final IconData? icon;
  final String? tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final button = FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(AppSpacing.tapTarget),
        backgroundColor: p.fill,
        foregroundColor: p.label,
        textStyle: AppTextStyles.button,
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: AppIconSize.sm),
            const SizedBox(width: AppSpacing.tight),
          ],
          Flexible(
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
    if (tooltip == null) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

class _DeleteButton extends StatelessWidget {
  const _DeleteButton({required this.tooltip, required this.onPressed});
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: p.fill,
        minimumSize: const Size.square(AppSpacing.tapTarget),
      ),
      icon: Icon(AppIcons.delete, color: p.negative, size: AppIconSize.md),
    );
  }
}

/// A borderless note field that owns its controller (see [RecordFormModel]).
class _NoteField extends StatefulWidget {
  const _NoteField({required this.form});
  final RecordFormModel form;

  @override
  State<_NoteField> createState() => _NoteFieldState();
}

class _NoteFieldState extends State<_NoteField> {
  late final TextEditingController _c =
      TextEditingController(text: widget.form.note);
  late int _gen = widget.form.loadGeneration;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.form;
    if (f.loadGeneration != _gen) {
      _gen = f.loadGeneration;
      _c.text = f.note;
    }
    final p = context.palette;
    return TextField(
      controller: _c,
      onChanged: f.setNote,
      maxLines: 1,
      textCapitalization: TextCapitalization.sentences,
      style: AppTextStyles.rowTitle.copyWith(color: p.label),
      decoration: InputDecoration(
        hintText: 'Add a note',
        hintStyle: AppTextStyles.rowTitle.copyWith(color: p.labelTertiary),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      ),
    );
  }
}

class _CounterpartyField extends StatefulWidget {
  const _CounterpartyField({required this.form});
  final RecordFormModel form;

  @override
  State<_CounterpartyField> createState() => _CounterpartyFieldState();
}

class _CounterpartyFieldState extends State<_CounterpartyField> {
  late final TextEditingController _c =
      TextEditingController(text: widget.form.counterparty);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.form;
    return TextField(
      key: const ValueKey('record-counterparty'),
      controller: _c,
      onChanged: f.setCounterparty,
      textCapitalization: TextCapitalization.words,
      style: AppTextStyles.rowTitle.copyWith(color: context.palette.label),
      decoration: InputDecoration(
        hintText: f.type == RecordType.loanTaken ? 'From whom' : 'To whom',
        prefixIcon: const Icon(AppIcons.person, size: AppIconSize.dense),
      ),
    );
  }
}

/// "Today" / "5 Dec 2026" as a tappable chip that opens the date picker.
class _DateChip extends StatelessWidget {
  const _DateChip({
    required this.value,
    required this.onPick,
    required this.semanticPrefix,
    this.placeholder,
    this.onClear,
  });
  final DateTime? value;
  final ValueChanged<DateTime> onPick;
  final String semanticPrefix;
  final String? placeholder;
  final VoidCallback? onClear;

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final v = value;
    final text = v == null
        ? (placeholder ?? 'Pick a date')
        : (_sameDay(v, DateTime.now()) ? 'Today' : formatDate(v));
    Future<void> pick() async {
      final picked = await showDatePicker(
        context: context,
        initialDate: v ?? DateTime.now(),
        firstDate: DateTime(2000),
        lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
      );
      if (picked != null) onPick(picked);
    }

    // Drawn at chip height (like the category chips below it) inside a
    // 48dp hit layer, so it lines up with the note field instead of
    // standing a whole tap target tall.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: '$semanticPrefix, $text',
          excludeSemantics: true,
          onTap: pick,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: pick,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppSpacing.tapTarget),
              child: Center(
                widthFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.fill,
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.snug,
                      vertical: AppSpacing.tight,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(AppIcons.calendar,
                            size: AppIconSize.sm, color: p.labelSecondary),
                        const SizedBox(width: AppSpacing.tight),
                        Text(
                          text,
                          style: AppTextStyles.rowDetail.copyWith(
                            color: v == null ? p.labelSecondary : p.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (v != null && onClear != null)
          IconButton(
            tooltip: 'Clear date',
            icon: Icon(AppIcons.close,
                size: AppIconSize.dense, color: p.labelSecondary),
            onPressed: onClear,
          ),
      ],
    );
  }
}

class _CategoryChips extends ConsumerWidget {
  const _CategoryChips({required this.form});
  final RecordFormModel form;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cats = ref.watch(categoriesProvider).valueOrNull ?? const [];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final c in cats) ...[
            _CategoryChip(
              name: c.name,
              selected: form.categoryId == c.id,
              onTap: () =>
                  form.setCategory(form.categoryId == c.id ? null : c.id),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          AddPillChip(size: PillSize.compact, onTap: () => _add(context, ref)),
        ],
      ),
    );
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final cats = ref.read(categoriesProvider).valueOrNull ?? [];
    final db = ref.read(databaseProvider);
    final name = await promptForText(
      context,
      title: 'New category',
      hint: 'e.g. Food, Transport',
      confirmLabel: 'Add',
    );
    if (name == null || name.isEmpty) return;
    final existing =
        cats.where((c) => c.name.toLowerCase() == name.toLowerCase());
    if (existing.isNotEmpty) {
      form.setCategory(existing.first.id);
      return;
    }
    final row = await db.addCategory(name);
    form.setCategory(row.id);
  }
}

/// Category glyph + name. Selected = ink fill (brief §6); no colour per
/// category.
class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.name,
    required this.selected,
    required this.onTap,
  });
  final String name;
  final bool selected;
  final VoidCallback onTap;

  static const double _glyph = 26;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      excludeSemantics: true,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.tapTarget),
        child: Center(
          widthFactor: 1,
          child: Material(
            color: selected ? p.primary : p.fill,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xs, AppSpacing.xs, AppSpacing.md, AppSpacing.xs),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // The bare glyph, no tile: the chip is the tile. A
                    // tiled glyph's fill would sit as a light square inside
                    // the selected ink chip.
                    SizedBox.square(
                      dimension: _glyph,
                      child: Icon(
                        iconForCategory(name),
                        size: AppIconSize.dense,
                        color: selected ? p.onPrimary : p.label,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.tight),
                    Text(
                      name,
                      style: AppTextStyles.rowDetail.copyWith(
                        color: selected ? p.onPrimary : p.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
