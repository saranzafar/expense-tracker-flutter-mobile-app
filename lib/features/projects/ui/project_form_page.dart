import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import '../../../core/money_input.dart';
import '../../../core/currency.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/formatters.dart';
import '../../../core/theme.dart';
import '../../../data/database.dart';
import '../../../data/providers.dart';
import '../../../data/settings_repo.dart';
import '../../shared/pill_chip.dart';
import '../../shared/app_dialogs.dart';
import '../../shared/app_list_row.dart';
import '../../shared/grouped_section.dart';
import '../../shared/large_title_scaffold.dart';
import '../../money/ui/money_common.dart';
import '../../../core/icons.dart';
import '../../../core/widgets/tap_target.dart';

const _uuid = Uuid();

class ProjectFormPage extends ConsumerStatefulWidget {
  const ProjectFormPage({super.key, this.existing});
  final ProjectRow? existing;

  @override
  ConsumerState<ProjectFormPage> createState() => _ProjectFormPageState();
}

class _ProjectFormPageState extends ConsumerState<ProjectFormPage> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _name;
  late TextEditingController _description;
  late TextEditingController _totalAmount;
  late TextEditingController _advance;
  late DateTime _startDate;
  DateTime? _endDate;
  String? _selectedCategoryId;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _description = TextEditingController(text: e?.description ?? '');
    _totalAmount = TextEditingController(
      text: e == null
          ? ''
          : minorToInputText(e.totalAmountMinor, ref.read(currencyProvider)),
    );
    _advance = TextEditingController();
    _startDate = e?.startDate ?? DateTime.now();
    _endDate = e?.endDate;
    _selectedCategoryId = e?.categoryId;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _totalAmount.dispose();
    _advance.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool isStart}) async {
    final initial = isStart ? _startDate : (_endDate ?? _startDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: DateTime(2040),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
      } else {
        _endDate = picked;
      }
    });
  }

  Future<void> _addCategory() async {
    final cats = ref.read(categoriesProvider).valueOrNull ?? [];
    final name = await promptForText(
      context,
      title: 'New category',
      hint: 'e.g. Construction, IT',
      confirmLabel: 'Add',
    );
    if (name == null || name.isEmpty || !mounted) return;
    final existing = cats.where(
      (c) => c.name.toLowerCase() == name.toLowerCase(),
    );
    if (existing.isNotEmpty) {
      setState(() => _selectedCategoryId = existing.first.id);
      return;
    }
    final row = await ref.read(databaseProvider).addCategory(name);
    if (!mounted) return;
    setState(() => _selectedCategoryId = row.id);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final currency = ref.read(currencyProvider);
    final total = parseMoneyMinor(_totalAmount.text, currency)!;
    final advanceText = _advance.text.trim();
    final advanceMinor = advanceText.isEmpty
        ? 0
        : (parseMoneyMinor(advanceText, currency) ?? 0);
    final id = widget.existing?.id ?? _uuid.v4();

    final db = ref.read(databaseProvider);
    await db.upsertProject(
      ProjectsCompanion(
        id: Value(id),
        name: Value(_name.text.trim()),
        description: Value(
          _description.text.trim().isEmpty ? null : _description.text.trim(),
        ),
        categoryId: Value(_selectedCategoryId),
        totalAmountMinor: Value(total),
        startDate: Value(_startDate),
        endDate: Value(_endDate),
      ),
    );

    // If this is a new project and advance is provided, add first payment.
    // This also creates an income record so the advance lands in the balance.
    if (!_isEdit && advanceMinor > 0) {
      await db.addProjectPayment(
        projectId: id,
        projectName: _name.text.trim(),
        projectCategoryId: _selectedCategoryId,
        amountMinor: advanceMinor,
        note: 'Advance',
        paidAt: _startDate,
      );
    }

    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final currency = ref.watch(currencyProvider);
    final cats = ref.watch(categoriesProvider).valueOrNull ?? [];
    final label = AppTextStyles.sectionHeader.copyWith(color: p.labelSecondary);

    Widget field(String title, Widget child) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Text(title, style: label),
          ),
          const SizedBox(height: AppSpacing.sm),
          child,
        ],
      ),
    );

    // The Save bar lives in the outer Scaffold's bottomNavigationBar, so it
    // stays above the keyboard and the gesture bar however long the form is
    // (the same fix as audit #4 for the record form).
    return Form(
      key: _formKey,
      child: Scaffold(
        backgroundColor: p.canvas,
        bottomNavigationBar: _SaveBar(
          label: _isEdit ? 'Save changes' : 'Create project',
          onPressed: _save,
        ),
        body: LargeTitleScaffold(
          title: _isEdit ? 'Edit project' : 'New project',
          bottomPadding: AppSpacing.xl,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              sliver: SliverList.list(
                children: [
                  field(
                    'Project name',
                    TextFormField(
                      controller: _name,
                      autofocus: !_isEdit,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        hintText: 'e.g. Home renovation',
                      ),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Required' : null,
                    ),
                  ),
                  field(
                    'Description (optional)',
                    TextFormField(
                      controller: _description,
                      decoration: const InputDecoration(hintText: 'Short note'),
                      maxLines: 2,
                    ),
                  ),
                  field(
                    'Total amount (${currency.code})',
                    TextFormField(
                      controller: _totalAmount,
                      style: AppTextStyles.amountInput.copyWith(color: p.label),
                      decoration: InputDecoration(
                        prefixText: '${currency.symbol}  ',
                        hintText: '0',
                      ),
                      keyboardType: moneyKeyboard(currency),
                      inputFormatters: moneyInputFormatters(currency),
                      validator: moneyValidator(currency),
                    ),
                  ),
                  if (!_isEdit)
                    field(
                      'Advance received (optional)',
                      TextFormField(
                        controller: _advance,
                        decoration: InputDecoration(
                          prefixText: '${currency.symbol}  ',
                          hintText: '0',
                          helperText:
                              'Recorded as the first payment and as '
                              'income on the start date.',
                        ),
                        keyboardType: moneyKeyboard(currency),
                        inputFormatters: moneyInputFormatters(currency),
                        validator: (v) {
                          if (v == null || v.trim().isEmpty) return null;
                          return parseMoneyMinor(v, currency) == null
                              ? 'Enter a valid amount'
                              : null;
                        },
                      ),
                    ),
                  field(
                    'Category (optional)',
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        for (final cat in cats)
                          PillChip(
                            size: PillSize.compact,
                            label: cat.name,
                            selected: _selectedCategoryId == cat.id,
                            onTap: () => setState(
                              () => _selectedCategoryId =
                                  _selectedCategoryId == cat.id ? null : cat.id,
                            ),
                          ),
                        AddPillChip(
                          size: PillSize.compact,
                          onTap: _addCategory,
                        ),
                      ],
                    ),
                  ),
                  field(
                    'Dates',
                    GroupedSection(
                      margin: EdgeInsets.zero,
                      dividerIndent: AppSpacing.md,
                      children: [
                        _DateRow(
                          title: 'Start',
                          value: _startDate,
                          onTap: () => _pickDate(isStart: true),
                        ),
                        _DateRow(
                          title: 'End',
                          value: _endDate,
                          placeholder: 'No end date',
                          onTap: () => _pickDate(isStart: false),
                          onClear: _endDate != null
                              ? () => setState(() => _endDate = null)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  const _SaveBar({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.canvas,
        border: Border(
          top: BorderSide(color: p.hairline, width: kHairlineWidth),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.md,
          ),
          child: MoneyButton(label: label, onPressed: onPressed),
        ),
      ),
    );
  }
}

class _DateRow extends StatelessWidget {
  const _DateRow({
    required this.title,
    required this.onTap,
    this.value,
    this.placeholder,
    this.onClear,
  });

  final String title;
  final DateTime? value;
  final String? placeholder;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final text = value != null
        ? formatDate(value!)
        : (placeholder ?? 'Select date');
    return AppListRow(
      title: title,
      semanticLabel: '$title date, $text',
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.rowTitle.copyWith(
                color: value != null ? p.label : p.labelSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (onClear != null)
            TapTarget(
              onTap: onClear,
              label: 'Clear $title date',
              child: Icon(
                AppIcons.close,
                size: AppIconSize.dense,
                color: p.labelSecondary,
              ),
            ),
        ],
      ),
    );
  }
}
