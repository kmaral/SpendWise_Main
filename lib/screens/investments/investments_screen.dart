import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/investment.dart';
import '../../theme/app_colors.dart';
import '../../utils/copy_item.dart';
import '../../utils/deposit_math.dart';
import '../../utils/excel_helper.dart';
import '../../utils/form_validators.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/bank_field.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/soft_panel.dart';
import '../../utils/money_format.dart';
import 'add_amount_sheet.dart';
import 'deposit_growth.dart';
import 'investment_details.dart';
import 'investment_filter.dart';
import 'investment_groups.dart';
import 'portfolio_card.dart';

// ── Main screen ───────────────────────────────────────────────────────────────

class InvestmentsScreen extends StatefulWidget {
  final String currency;
  final VoidCallback? onChanged;

  /// Shown until the latest have loaded.
  final List<Investment> investments;

  /// Shows only this kind of investment. Null shows them all.
  final String? type;

  const InvestmentsScreen({
    super.key,
    required this.currency,
    this.onChanged,
    this.type,
    this.investments = const [],
  });

  @override
  State<InvestmentsScreen> createState() => _InvestmentsScreenState();
}

class _InvestmentsScreenState extends State<InvestmentsScreen> {
  List<Investment> _investments = [];
  StreamSubscription<List<Investment>>? _sub;

  /// A tab chooses one type; the filter sheet can choose several.
  InvestmentFilter _filter = const InvestmentFilter();
  InvestmentGrouping _by = InvestmentGrouping.type;

  /// Groups the user opened or closed, by filter, grouping and name.
  final Map<String, bool> _opened = {};

  @override
  void initState() {
    super.initState();
    _investments = _ofThisType(widget.investments);
    _load();
    final stream = DataManager.watchInvestments();
    if (stream != null) {
      _sub = stream.listen((list) {
        _show(list);
      });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await DataManager.getInvestments();
    // Firestore reads come back empty when they fail; keep what was shown.
    if (list.isEmpty && _investments.length > 1) return;
    _show(list);
  }

  void _show(List<Investment> list) {
    if (!mounted) return;
    setState(() => _investments = _ofThisType(list));
  }

  List<Investment> _ofThisType(List<Investment> list) => [
    for (final i in list)
      if (widget.type == null || i.type == widget.type) i,
  ];

  Future<void> _delete(Investment inv) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Investment'),
        content: Text('Delete "${inv.name}"?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.expense(context)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await DataManager.deleteInvestment(inv.id);
    await _load();
    widget.onChanged?.call();
  }

  Future<void> _addAmount(Investment inv) async {
    final after = await showAddAmount(context, inv, widget.currency);
    if (after == null) return;
    await DataManager.saveInvestment(after);
    await _load();
    widget.onChanged?.call();
  }

  Future<void> _open(Investment inv) async {
    final action = await showInvestmentDetails(
      context,
      inv,
      widget.currency,
      // Opened for one kind, the page doesn't know the rest.
      portfolio: widget.type != null
          ? 0
          : _investments.fold(0.0, (s, i) => s + i.currentValue),
    );
    if (!mounted) return;
    switch (action) {
      case InvestmentAction.addAmount:
        await _addAmount(inv);
      case InvestmentAction.edit:
        _openForm(inv);
      case InvestmentAction.buyAgain:
        _openForm(null, inv);
      case InvestmentAction.copy:
        _openForm(null, null, inv);
      case InvestmentAction.delete:
        await _delete(inv);
      case null:
    }
  }

  Future<void> _exportExcel(List<Investment> investments) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    final filePath = await ExcelHelper.exportInvestments(
        investments, widget.currency);
    if (!mounted) return;
    Navigator.pop(context);

    if (filePath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to export investments')),
      );
      return;
    }

    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export Successful'),
        content: Text(
          'Exported ${investments.length} investment${investments.length == 1 ? '' : 's'}.\n\n$filePath',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Open File'),
          ),
        ],
      ),
    );
    if (open == true) await ExcelHelper.openExcelFile(filePath);
  }

  void _openForm([
    Investment? existing,
    Investment? prefill,
    Investment? copyFrom,
  ]) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => InvestmentFormScreen(
          currency: widget.currency,
          existing: existing,
          prefill: prefill,
          copyFrom: copyFrom,
          type:
              widget.type ??
              (_filter.types.length == 1 ? _filter.types.single : null),
        ),
      ),
    );
    await _load();
    widget.onChanged?.call();
  }

  /// The kinds held, in the order of the form.
  List<String> get _types => [
    for (final type in {...InvestmentMeta.all.keys, ..._investments.map((i) => i.type)})
      if (_investments.any((i) => i.type == type)) type,
  ];

  @override
  Widget build(BuildContext context) {
    final types = _types;
    // The last one of a kind or bank may just have been deleted.
    final filter = _filter.keeping(_investments);
    final now = DateTime.now();
    final shown = _investments.where((i) => filter.matches(i, now)).toList();
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(widget.type == null
            ? 'Investments'
            : Investment.typeLabel(widget.type!)),
        centerTitle: false,
        elevation: 0,
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: HeaderColors.gradientOf(context),
          ),
        ),
        actions: [
          if (shown.isNotEmpty)
            IconButton(
              tooltip: 'Export to Excel',
              icon: const Icon(Icons.download),
              onPressed: () => _exportExcel(shown),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: _investments.isEmpty
          ? _emptyState()
          : Column(
              children: [
                if (_investments.length > 1)
                  Row(
                    children: [
                      Expanded(
                        child: types.length > 1
                            ? _tabs(types, filter)
                            : const SizedBox.shrink(),
                      ),
                      InvestmentFilterButton(
                        filter: filter,
                        investments: _investments,
                        currency: widget.currency,
                        onChanged: (f) => setState(() => _filter = f),
                      ),
                      const SizedBox(width: 4),
                    ],
                  ),
                ActiveInvestmentFilters(
                  filter: filter,
                  investments: _investments,
                  onChanged: (f) => setState(() => _filter = f),
                ),
                Expanded(
                  child: shown.isEmpty
                      ? Center(
                          child: EmptyState(
                            icon: Icons.filter_list_off,
                            title: 'Nothing matches this filter',
                            actionLabel: 'Clear filter',
                            onAction: () => setState(
                              () => _filter = const InvestmentFilter(),
                            ),
                          ),
                        )
                      : _portfolio(shown, filter),
                ),
              ],
            ),
    );
  }

  Widget _tabs(List<String> types, InvestmentFilter filter) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          for (final type in [null, ...types])
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                showCheckmark: false,
                avatar: type == null
                    ? null
                    : Icon(
                        InvestmentMeta.of(type).icon,
                        size: 18,
                        color: InvestmentMeta.of(type).color,
                      ),
                label: Text(
                  type == null
                      ? 'All (${_investments.length})'
                      : '${Investment.typeLabel(type)} (${_investments.where((i) => i.type == type).length})',
                ),
                selected: type == null
                    ? filter.types.isEmpty
                    : filter.types.contains(type),
                onSelected: (_) => setState(
                  () => _filter = filter.withTypes({?type}),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _portfolio(List<Investment> shown, InvestmentFilter filter) {
    final tab = filter.types.length == 1 ? filter.types.single : null;
    final all = tab == null && widget.type == null;
    final by = all ? _by : InvestmentGrouping.within(shown);
    final groups = InvestmentGroup.of(shown, by);
    final folding = groups.where((g) => !g.isSingle).toList();
    final total = groups.fold(0.0, (s, g) => s + g.value);
    final narrowed = filter.isNarrowed;
    String key(InvestmentGroup g) =>
        '$tab|$narrowed|${by.name}|${g.key}';
    // Nothing to choose between when there is only one, and whoever filters
    // wants to see what it found.
    bool isOpen(InvestmentGroup g) =>
        _opened[key(g)] ?? (groups.length == 1 || narrowed);
    final allOpen = folding.every(isOpen);
    return ListView(
      key: PageStorageKey('$tab'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
      children: [
        PortfolioCard(
          label: tab != null
              ? Investment.typeLabel(tab)
              : narrowed
              ? 'Filtered investments'
              : 'Portfolio value',
          shown: shown,
          all: _investments,
          currency: widget.currency,
        ),
        const SizedBox(height: 14),
        if ((all && shown.length > 1) || folding.length > 1) ...[
          Row(
            children: [
              Expanded(
                child: all && shown.length > 1
                    ? SegmentedButton<InvestmentGrouping>(
                        showSelectedIcon: false,
                        style: const ButtonStyle(
                          visualDensity: VisualDensity.compact,
                        ),
                        segments: const [
                          ButtonSegment(
                            value: InvestmentGrouping.type,
                            label: FittedBox(child: Text('By type')),
                          ),
                          ButtonSegment(
                            value: InvestmentGrouping.holder,
                            label: FittedBox(child: Text('By bank / broker')),
                          ),
                        ],
                        selected: {_by},
                        onSelectionChanged: (s) =>
                            setState(() => _by = s.single),
                      )
                    : const Text(
                        'Holdings',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
              if (folding.length > 1)
                IconButton(
                  tooltip: allOpen ? 'Collapse all' : 'Expand all',
                  onPressed: () => setState(() {
                    for (final g in folding) {
                      _opened[key(g)] = !allOpen;
                    }
                  }),
                  icon: Icon(allOpen ? Icons.unfold_less : Icons.unfold_more),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        for (final g in groups)
          if (g.isSingle)
            SoftPanel(
              child: InvestmentRow(
                investment: g.items.single,
                currency: widget.currency,
                onOpen: _open,
              ),
            )
          else
            InvestmentGroupCard(
              key: ValueKey(key(g)),
              group: g,
              total: total,
              currency: widget.currency,
              open: isOpen(g),
              showKind: all,
              onToggle: () =>
                  setState(() => _opened[key(g)] = !isOpen(g)),
              onOpen: _open,
            ),
      ],
    );
  }

  Widget _emptyState() {
    return Center(
      child: EmptyState(
        icon: Icons.show_chart,
        title: 'No investments yet',
        subtitle: 'Tap + to add mutual funds, SIPs, stocks, FDs and more',
        actionLabel: 'Add Investment',
        onAction: _openForm,
      ),
    );
  }
}

// ── Add / Edit form ───────────────────────────────────────────────────────────

/// Adds an investment, or edits [existing].
class InvestmentFormScreen extends StatefulWidget {
  final String currency;
  final Investment? existing;
  /// When set, pre-fills static details (name, type, symbol, fund, etc.)
  /// but leaves financial/date fields blank for a new purchase lot.
  final Investment? prefill;

  /// Fills the whole form in from this one, for a new investment.
  final Investment? copyFrom;

  /// What a brand new investment starts as.
  final String? type;

  const InvestmentFormScreen({
    super.key,
    required this.currency,
    this.existing,
    this.prefill,
    this.copyFrom,
    this.type,
  });

  @override
  State<InvestmentFormScreen> createState() => _InvestmentFormScreenState();
}

class _InvestmentFormScreenState extends State<InvestmentFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late String _type;
  late TextEditingController _name;
  late TextEditingController _invested;
  late TextEditingController _current;
  late TextEditingController _fundName;
  late TextEditingController _folio;
  late TextEditingController _heldWith;
  late TextEditingController _units;
  late TextEditingController _nav;
  late TextEditingController _sipAmount;
  late TextEditingController _sipDate;
  late TextEditingController _rate;
  late Compounding _compounding;
  late TextEditingController _symbol;
  late TextEditingController _avgPrice;
  late TextEditingController _notes;
  late DateTime _startDate;
  DateTime? _maturityDate;
  List<AddedAmount> _added = [];
  bool _sipActive = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing ?? widget.copyFrom;
    // p is the prefill source (static details from an existing lot)
    final p = widget.prefill;

    _type = e?.type ?? p?.type ?? widget.type ?? 'mutual_fund';
    _name = TextEditingController(text: e?.name ?? p?.name ?? '');

    // Financial fields: filled only when editing, blank for a new lot
    _invested = TextEditingController(
        text: e != null ? editableNumber(e.investedAmount) : '');
    _current = TextEditingController(
        text: e != null ? editableNumber(e.currentValue) : '');
    _units = TextEditingController(
        text: e?.units != null ? e!.units!.toString() : '');
    _nav = TextEditingController(
        text: e?.nav != null ? e!.nav!.toString() : '');

    // Static details: copied from existing or prefill
    _fundName =
        TextEditingController(text: e?.fundName ?? p?.fundName ?? '');
    _heldWith =
        TextEditingController(text: e?.heldWith ?? p?.heldWith ?? '');
    _folio =
        TextEditingController(text: e?.folioNumber ?? p?.folioNumber ?? '');
    _sipAmount = TextEditingController(
        text: (e?.sipAmount ?? p?.sipAmount) != null
            ? editableNumber(e?.sipAmount ?? p!.sipAmount)
            : '');
    _rate = TextEditingController(
        text: editableNumber(e?.interestRate ?? p?.interestRate));
    _compounding =
        e?.compounding ?? p?.compounding ?? Compounding.quarterly;
    for (final c in [_invested, _sipAmount, _rate]) {
      c.addListener(_recalculate);
    }
    _sipDate = TextEditingController(
        text: (e?.sipDate ?? p?.sipDate)?.toString() ?? '');
    _symbol =
        TextEditingController(text: e?.symbol ?? p?.symbol ?? '');
    _avgPrice = TextEditingController(
        text: e?.avgBuyPrice != null ? e!.avgBuyPrice!.toString() : '');
    _notes = TextEditingController(text: e?.notes ?? p?.notes ?? '');

    // Date: today for a new purchase lot, preserved when editing
    _startDate = e?.startDate ?? DateTime.now();
    _maturityDate = e?.maturityDate ?? p?.maturityDate;
    _added = e?.added ?? [];
    _sipActive = e?.isSipActive ?? p?.isSipActive ?? true;
    _recalculate();
  }

  @override
  void dispose() {
    for (final c in [
      _name, _invested, _current, _fundName, _folio,
      _units, _nav, _sipAmount, _sipDate, _symbol, _avgPrice, _notes, _rate,
      _heldWith
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The deposit as typed so far, or null while something is missing.
  Deposit? get _deposit => _typed.deposit;

  /// Fills in the amounts that follow from the rest of the form.
  void _recalculate() {
    final deposit = _deposit;
    if (deposit != null) {
      final today = DateTime.now();
      void set(TextEditingController c, double amount) {
        final text = editableNumber(amount);
        if (c.text != text) c.text = text;
      }

      set(_current, deposit.valueOn(today));
      if (deposit.recurring) set(_invested, deposit.investedOn(today));
    }
    if (mounted) setState(() {});
  }

  Future<void> _addAmount() async {
    final after = await showAddAmount(context, _typed, widget.currency);
    if (after != null && mounted) _fillAmounts(after);
  }

  /// Shows the amounts of [after], which had one added or removed.
  void _fillAmounts(Investment after) {
    _added = after.added;
    _invested.text = editableNumber(after.investedAmount);
    _current.text = editableNumber(after.currentValue);
    _units.text = after.units?.toString() ?? '';
    _avgPrice.text = after.avgBuyPrice?.toString() ?? '';
    _recalculate();
  }

  Investment get _typed {
    return Investment(
      id: widget.existing?.id ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      name: _name.text.trim(),
      type: _type,
      investedAmount: double.tryParse(_invested.text) ?? 0,
      currentValue: double.tryParse(_current.text) ?? 0,
      startDate: _startDate,
      maturityDate: _maturityDate,
      added: _added,
      fundName: _fundName.text.trim().isEmpty ? null : _fundName.text.trim(),
      heldWith: _heldWith.text.trim().isEmpty ? null : _heldWith.text.trim(),
      folioNumber: _folio.text.trim().isEmpty ? null : _folio.text.trim(),
      units: double.tryParse(_units.text),
      nav: double.tryParse(_nav.text),
      sipAmount: double.tryParse(_sipAmount.text),
      sipDate: int.tryParse(_sipDate.text),
      isSipActive: _sipActive,
      symbol: _symbol.text.trim().isEmpty ? null : _symbol.text.trim().toUpperCase(),
      avgBuyPrice: double.tryParse(_avgPrice.text),
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      profileId: widget.existing?.profileId,
      createdAt: widget.existing?.createdAt,
      interestRate: double.tryParse(_rate.text),
      compounding: _compounding,
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_saving) return;
    setState(() => _saving = true);
    final inv = _typed;
    if (widget.copyFrom != null &&
        (await DataManager.getInvestments()).any(
          (o) => investmentKey(o) == investmentKey(inv),
        )) {
      if (!mounted) return;
      setState(() => _saving = false);
      showSameItem(
        context,
        inv.name,
        'name, amount, dates or who it is held with',
      );
      return;
    }
    await DataManager.saveInvestment(inv);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final isNewLot = widget.prefill != null && !isEdit;
    final label = Investment.heldWithLabel(_type);
    final showFund = _type == 'mutual_fund' || _type == 'sip';
    final showSip = _type == 'sip';
    final showMaturity = _type == 'fd' || _type == 'rd' || _type == 'bonds';
    final isDeposit = _type == 'fd' || _type == 'rd';
    final deposit = _deposit;
    final showStock = _type == 'stocks' || _type == 'crypto';
    final totalAdded = _added.fold(0.0, (s, a) => s + a.amount);

    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(isEdit
            ? 'Edit Investment'
            : widget.copyFrom != null
            ? 'Copy Investment'
            : isNewLot
                ? 'Add Purchase — ${widget.prefill!.name}'
                : 'Add Investment'),
        centerTitle: false,
        elevation: 0,
        flexibleSpace: Builder(
          builder: (ctx) => Container(
            decoration: BoxDecoration(
              gradient: HeaderColors.gradientOf(ctx),
            ),
          ),
        ),
        actions: [
          if (isEdit)
            CopyButton(
              onPressed: () => openCopy(
                context,
                InvestmentFormScreen(
                  currency: widget.currency,
                  copyFrom: widget.existing,
                ),
              ),
            ),
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18, height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Text('Save',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white)),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          // Keeps every field built, so validate() checks scrolled-off ones.
          cacheExtent: 10000,
          padding: const EdgeInsets.all(16),
          children: [
            // ── Type picker ──────────────────────────────────────────────
            _label('Investment Type'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: InvestmentMeta.all.entries.map((e) {
                final selected = _type == e.key;
                return ChoiceChip(
                  label: Text(e.value.label),
                  avatar: Icon(e.value.icon,
                      size: 14,
                      color: selected ? Colors.white : e.value.color),
                  selected: selected,
                  selectedColor: e.value.color,
                  labelStyle: TextStyle(
                      color: selected ? Colors.white : null,
                      fontWeight: selected ? FontWeight.bold : null,
                      fontSize: 12),
                  onSelected: (_) {
                    _type = e.key;
                    _recalculate();
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 20),

            // ── Basic info ───────────────────────────────────────────────
            _label('Basic Details'),
            const SizedBox(height: 8),
            _field(_name, 'Name *', validator: (v) =>
                v == null || v.trim().isEmpty ? 'Required' : null),
            const SizedBox(height: 12),
              if (Investment.heldWithBank(_type))
                BankField(
                  controller: _heldWith,
                  decoration: InputDecoration(
                    labelText: label,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.account_balance, size: 18),
                    isDense: true,
                  ),
                )
              else if (Investment.heldWithBroker(_type))
                BankField.broker(
                  controller: _heldWith,
                  decoration: InputDecoration(
                    labelText: label,
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.storefront, size: 18),
                    isDense: true,
                  ),
                )
              else
                _field(_heldWith, label),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                    child: _field(_invested,
                        _type == 'rd' ? 'Invested So Far *' : 'Invested Amount *',
                        readOnly: deposit?.recurring ?? false,
                        prefix: widget.currency,
                        keyboardType: TextInputType.number,
                        helper: totalAdded > 0
                            ? 'With ${formatMoney(totalAdded, widget.currency, decimals: 0)} added later'
                            : null,
                        validator: (v) => switch (double.tryParse(v ?? '')) {
                              null => 'Required',
                              final all when all < totalAdded =>
                                'Less than was added later',
                              _ => null,
                            })),
                const SizedBox(width: 12),
                Expanded(
                    child: _field(_current, 'Current Value *',
                        readOnly: deposit != null,
                        prefix: widget.currency,
                        keyboardType: TextInputType.number,
                        validator: (v) =>
                            double.tryParse(v ?? '') == null ? 'Required' : null)),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: _startDate,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.now(),
                      );
                      if (d == null) return;
                      _startDate = d;
                      _recalculate();
                    },
                    child: InputDecorator(
                      decoration: const InputDecoration(
                          labelText: 'Start Date',
                          border: OutlineInputBorder(),
                          prefixIcon: Icon(Icons.calendar_today, size: 18)),
                      child: Text(DateFormat('dd MMM yyyy').format(_startDate)),
                    ),
                  ),
                ),
                if (showMaturity) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: InkWell(
                      onTap: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _maturityDate ?? DateTime.now().add(const Duration(days: 365)),
                          // From the start date, so an already matured
                          // deposit can still be opened and corrected.
                          firstDate: (_maturityDate?.isBefore(_startDate) ?? false)
                              ? _maturityDate!
                              : _startDate,
                          lastDate: DateTime(2100),
                        );
                        if (d == null) return;
                        _maturityDate = d;
                        _recalculate();
                      },
                      child: InputDecorator(
                        decoration: const InputDecoration(
                            labelText: 'Maturity Date',
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.lock_clock, size: 18)),
                        child: Text(_maturityDate != null
                            ? DateFormat('dd MMM yyyy').format(_maturityDate!)
                            : 'Select'),
                      ),
                    ),
                  ),
                ],
              ],
            ),

            // ── Extra amounts ───────────────────────────────────────────────
            if (isEdit || _added.isNotEmpty) ...[
              const SizedBox(height: 20),
              _label('Extra Amounts'),
              const SizedBox(height: 8),
              AddedAmounts(
                added: _added,
                currency: widget.currency,
                onAdd: _addAmount,
                onRemove: (a) => _fillAmounts(_typed.removing(a)),
              ),
            ],

            // ── FD / RD interest ────────────────────────────────────────────
            if (isDeposit) ...[
              const SizedBox(height: 20),
              _label('Interest'),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (_type == 'rd') ...[
                    Expanded(
                      child: _field(_sipAmount, 'Monthly Deposit',
                          prefix: widget.currency,
                          keyboardType: TextInputType.number,
                          validator: validateOptionalNotNegative),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: _field(_rate, 'Interest Rate (% a year)',
                        keyboardType: TextInputType.number,
                        validator: validateOptionalNotNegative),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text('Interest is added', style: TextStyle(fontSize: 12)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                children: [
                  for (final c in Compounding.values)
                    ChoiceChip(
                      label: Text(c.label),
                      selected: _compounding == c,
                      onSelected: (_) {
                        _compounding = c;
                        _recalculate();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (deposit != null)
                DepositGrowth(deposit: deposit, currency: widget.currency)
              else
                Text(
                  _type == 'rd'
                      ? 'Fill in the monthly deposit, rate and maturity date to '
                          'work out the amounts.'
                      : 'Fill in the invested amount, rate and maturity date '
                          'to work out the amounts.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.65),
                  ),
                ),
            ],

            // ── Fund details ─────────────────────────────────────────────
            if (showFund) ...[
              const SizedBox(height: 20),
              _label('Fund Details'),
              const SizedBox(height: 8),
              _field(_fundName, 'Fund / AMC Name'),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _field(_folio, 'Folio Number')),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(_units, 'Units',
                          keyboardType: TextInputType.number)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(_nav, 'NAV',
                          prefix: widget.currency,
                          keyboardType: TextInputType.number)),
                ],
              ),
            ],

            // ── SIP details ──────────────────────────────────────────────
            if (showSip) ...[
              const SizedBox(height: 20),
              _label('SIP Details'),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                      child: _field(_sipAmount, 'Monthly SIP Amount',
                          prefix: widget.currency,
                          keyboardType: TextInputType.number)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(_sipDate, 'Deduction Date (1–28)',
                          keyboardType: TextInputType.number)),
                ],
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                value: _sipActive,
                onChanged: (v) => setState(() => _sipActive = v),
                title: const Text('SIP is Active',
                    style: TextStyle(fontSize: 14)),
                contentPadding: EdgeInsets.zero,
              ),
            ],

            // ── Stock / Crypto details ───────────────────────────────────
            if (showStock) ...[
              const SizedBox(height: 20),
              _label(_type == 'crypto' ? 'Crypto Details' : 'Stock Details'),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _field(_symbol, 'Ticker Symbol (e.g. INFY)')),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(_units, 'Quantity / Shares',
                          keyboardType: TextInputType.number)),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _field(_avgPrice, 'Avg Buy Price',
                          prefix: widget.currency,
                          keyboardType: TextInputType.number)),
                ],
              ),
            ],

            // ── Notes ────────────────────────────────────────────────────
            const SizedBox(height: 20),
            _field(_notes, 'Notes (optional)', maxLines: 2),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }

  Widget _label(String text) => Text(text,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13));

  Widget _field(
    TextEditingController ctrl,
    String label, {
    String? prefix,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
    int maxLines = 1,
    bool readOnly = false,
    String? helper,
  }) {
    return TextFormField(
      controller: ctrl,
      keyboardType: keyboardType,
      maxLines: maxLines,
      readOnly: readOnly,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        prefixText: prefix,
        isDense: true,
        helperText: helper ?? (readOnly ? 'Worked out below' : null),
        helperMaxLines: 2,
        errorMaxLines: 2,
      ),
    );
  }
}
