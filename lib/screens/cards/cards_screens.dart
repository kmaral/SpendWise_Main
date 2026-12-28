import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/copy_item.dart';
import '../../utils/excel_helper.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/bank_field.dart';
import '../../widgets/bank_groups.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/soft_panel.dart';
import '../../utils/money_format.dart';
import '../../utils/save_once.dart';
import 'card_details.dart';

class CreditCardsScreen extends StatefulWidget {
  final List<CreditCard> cards;
  final String currency;
  final VoidCallback onChanged;

  const CreditCardsScreen({
    super.key,
    required this.cards,
    required this.currency,
    required this.onChanged,
  });

  @override
  State<CreditCardsScreen> createState() => _CreditCardsScreenState();
}

class _CreditCardsScreenState extends State<CreditCardsScreen> {
  // Kept here rather than read from the widget: this is a pushed route, so
  // the list it was opened with never refreshes on its own.
  late List<CreditCard> cards = widget.cards;
  StreamSubscription<List<CreditCard>>? _subscription;

  String get currency => widget.currency;

  /// The bank to show, by its group's key; null for all.
  String? _bank;

  /// Banks whose cards are folded away.
  final Set<String> _folded = {};

  @override
  void initState() {
    super.initState();
    _subscription = DataManager.watchCreditCards()?.listen((latest) {
      if (mounted) setState(() => cards = latest);
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    widget.onChanged();
    final latest = await DataManager.getCreditCards();
    if (mounted) setState(() => cards = latest);
  }

  Future<void> _open(CreditCard card) async {
    if (await openCreditCard(context, card, currency)) await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final banks = BankGroup.of(cards, (c) => c.bank);
    // The last card of the chosen bank may just have been deleted.
    final chosen = banks.where((b) => b.key == _bank).firstOrNull;
    final shown = chosen?.items ?? cards;
    final headed =
        chosen == null && (banks.length > 1 || banks.any((b) => b.hasBank));
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Credit Cards'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        actions: [
          if (cards.isNotEmpty)
            IconButton(
              tooltip: 'Download Excel',
              icon: const Icon(Icons.download),
              onPressed: () => _exportExcel(context, shown),
            ),
        ],
      ),
      body: Column(
        children: [
          BankFilterChips(
            groups: banks,
            selected: chosen?.key,
            onChanged: (key) => setState(() => _bank = key),
          ),
          Expanded(
            child: cards.isEmpty
                ? const Center(
                    child: EmptyState(
                      icon: Icons.credit_card_outlined,
                      title: 'No credit cards yet',
                      subtitle: 'Tap + to track its limit, dues and payments',
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                    children: [
                      _summary(shown),
                      const SizedBox(height: 14),
                      if (!headed)
                        for (final c in shown)
                          SoftPanel(child: _row(c, showBank: true))
                      else
                        for (final b in banks)
                          FoldingPanel(
                            logo: BrandLogo(
                              b.hasBank ? Brands.named(b.title) : null,
                              icon: Icons.account_balance,
                              color: Theme.of(context).colorScheme.primary,
                              size: 42,
                            ),
                            title: b.title,
                            caption:
                                '${b.items.length} card${b.items.length == 1 ? '' : 's'}',
                            amount: AmountAndNote(
                              formatMoney(
                                b.items.fold(
                                  0,
                                  (sum, c) => sum + c.outstanding,
                                ),
                                currency,
                                decimals: 0,
                              ),
                              note: 'to pay',
                            ),
                            open: !_folded.contains(b.key),
                            onToggle: () => setState(
                              () => _folded.remove(b.key) || _folded.add(b.key),
                            ),
                            rows: () => [for (final c in b.items) _row(c)],
                          ),
                    ],
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => AddCreditCardScreen(currency: currency),
            ),
          );
          await _refresh();
        },
        icon: const Icon(Icons.add),
        label: const Text('Add Card'),
      ),
    );
  }

  Widget _row(CreditCard card, {bool showBank = false}) => CreditCardRow(
    card: card,
    currency: currency,
    onTap: () => _open(card),
    showBank: showBank,
  );

  Widget _summary(List<CreditCard> shown) {
    final active = shown.where((c) => c.isActive);
    final owed = active.fold(0.0, (s, c) => s + c.outstanding);
    final limit = active.fold(0.0, (s, c) => s + c.creditLimit);
    final overdue = active.where((c) => c.isOverdue).length;
    final used = limit > 0 ? (owed / limit).clamp(0.0, 1.0) : 0.0;
    return GlassCard(
      label: 'To pay',
      count: '${shown.length} card${shown.length == 1 ? '' : 's'}',
      amount: formatMoney(owed, currency),
      note: overdue == 0
          ? null
          : Text(
              '$overdue overdue',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.expenseDark,
              ),
            ),
      stats: [
        ('Available', formatMoney(limit - owed, currency, decimals: 0), null),
        ('Credit limit', formatMoney(limit, currency, decimals: 0), null),
      ],
      parts: [
        if (limit > 0) ...[
          (label: 'Used', share: used, color: GlassCard.orange),
          (label: 'Free', share: 1 - used, color: GlassCard.aqua),
        ],
      ],
    );
  }

  Future<void> _exportExcel(
    BuildContext context,
    List<CreditCard> cards,
  ) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    final filePath = await ExcelHelper.exportCreditCards(cards, currency);
    if (!context.mounted) return;
    Navigator.pop(context);

    if (filePath == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Failed to export credit cards')),
      );
      return;
    }

    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export Successful'),
        content: Text(
          'Exported ${cards.length} card${cards.length == 1 ? '' : 's'}.\n\n$filePath',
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
}

/// Credit limit, outstanding and available limit, kept consistent while the
/// user types: outstanding + available = credit limit. Entering either one
/// works out the other.
mixin _CardBalanceFields<T extends StatefulWidget> on State<T> {
  TextEditingController get _creditLimitCtrl;
  TextEditingController get _outstandingCtrl;
  final _availableCtrl = TextEditingController();

  // Which one the user typed last; that one stays put if the limit changes.
  bool _availableEntered = false;

  @override
  void dispose() {
    _availableCtrl.dispose();
    super.dispose();
  }

  void _outstandingChanged() {
    _availableEntered = false;
    _fill(_availableCtrl, from: _outstandingCtrl);
  }

  void _availableChanged() {
    _availableEntered = true;
    _fill(_outstandingCtrl, from: _availableCtrl);
  }

  void _creditLimitChanged() => _availableEntered
      ? _fill(_outstandingCtrl, from: _availableCtrl)
      : _fill(_availableCtrl, from: _outstandingCtrl);

  void _fill(
    TextEditingController target, {
    required TextEditingController from,
  }) {
    final limit = double.tryParse(_creditLimitCtrl.text);
    final known = double.tryParse(from.text.isEmpty ? '0' : from.text);
    if (limit == null || known == null) return;
    target.text = editableNumber(limit - known);
  }

  static String? _requiredNumber(String? v) =>
      double.tryParse(v ?? '') == null ? 'Enter a number' : null;
  static String? _optionalNumber(String? v) =>
      v == null || v.isEmpty ? null : _requiredNumber(v);
  static String? _wholeDays(String? v) =>
      (int.tryParse(v ?? '') ?? 0) <= 0 ? 'Enter a number of days' : null;

  Widget _buildAvailableField(String currency) => TextFormField(
    controller: _availableCtrl,
    decoration: InputDecoration(
      labelText: 'Available Limit',
      helperText: 'Enter this or the outstanding amount',
      border: const OutlineInputBorder(),
      prefixText: currency,
      prefixIcon: Icon(Icons.check_circle, color: AppColors.income(context)),
      filled: true,
      fillColor: AppColors.income(context).withValues(alpha: 0.1),
    ),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    validator: _optionalNumber,
    onChanged: (_) => _availableChanged(),
  );
}

class AddCreditCardScreen extends StatefulWidget {
  final String currency;

  /// Fills the form in from this one.
  final CreditCard? copyFrom;

  const AddCreditCardScreen({super.key, required this.currency, this.copyFrom});

  @override
  State<AddCreditCardScreen> createState() => _AddCreditCardScreenState();
}

class _AddCreditCardScreenState extends State<AddCreditCardScreen>
    with _CardBalanceFields, SaveOnce {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _bankCtrl = TextEditingController();
  final _cardNumberCtrl = TextEditingController();
  @override
  final _creditLimitCtrl = TextEditingController();
  @override
  final _outstandingCtrl = TextEditingController(text: '0');
  final _minimumDueCtrl = TextEditingController();
  final _rewardPointsCtrl = TextEditingController(text: '0');
  final _billingCycleCtrl = TextEditingController(text: '45');
  DateTime _dueDate = DateTime.now().add(const Duration(days: 30));
  String _status = 'active';

  @override
  void initState() {
    super.initState();
    _outstandingCtrl.addListener(_updateMinimumDue);
    final from = widget.copyFrom;
    if (from == null) return;
    // Nothing owed and no points: those belong to the other card.
    _nameCtrl.text = from.name;
    _bankCtrl.text = from.bank ?? '';
    _cardNumberCtrl.text = from.cardNumber ?? '';
    _creditLimitCtrl.text = editableNumber(from.creditLimit);
    _billingCycleCtrl.text = '${from.billingCycle}';
    _dueDate = from.dueDate;
  }

  void _updateMinimumDue() {
    final outstanding = double.tryParse(_outstandingCtrl.text) ?? 0;
    final minPayment = outstanding * 0.05;
    _minimumDueCtrl.text = editableNumber(minPayment);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(
          widget.copyFrom == null ? 'Add Credit Card' : 'Copy Credit Card',
        ),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          // Keeps every field built, so validate() checks scrolled-off ones.
          cacheExtent: 10000,
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: 'Card Name',
                hintText: 'e.g., HDFC Regalia, SBI Card',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.credit_card),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            BankField(
              controller: _bankCtrl,
              decoration: InputDecoration(
                labelText: 'Bank Name (Optional)',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.account_balance),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _cardNumberCtrl,
              decoration: InputDecoration(
                labelText: 'Last 4 Digits (Optional)',
                hintText: 'XXXX',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.numbers),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              maxLength: 4,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _creditLimitCtrl,
              decoration: InputDecoration(
                labelText: 'Credit Limit',
                border: const OutlineInputBorder(),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.account_balance_wallet),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: _CardBalanceFields._requiredNumber,
              onChanged: (_) => _creditLimitChanged(),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _outstandingCtrl,
              decoration: InputDecoration(
                labelText: 'Outstanding Amount',
                border: const OutlineInputBorder(),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.payments),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: _CardBalanceFields._optionalNumber,
              onChanged: (_) => _outstandingChanged(),
            ),
            const SizedBox(height: 16),
            _buildAvailableField(widget.currency),
            const SizedBox(height: 16),
            TextFormField(
              controller: _minimumDueCtrl,
              decoration: InputDecoration(
                labelText: 'Minimum Due',
                border: const OutlineInputBorder(),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.money),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: _CardBalanceFields._optionalNumber,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _billingCycleCtrl,
              decoration: InputDecoration(
                labelText: 'Billing Cycle (Days)',
                hintText: 'e.g., 30, 45',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.calendar_month),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              validator: _CardBalanceFields._wholeDays,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _status,
              decoration: InputDecoration(
                labelText: 'Status',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.info),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              items: const [
                DropdownMenuItem(value: 'active', child: Text('Active')),
                DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
                DropdownMenuItem(value: 'blocked', child: Text('Blocked')),
              ],
              onChanged: (v) => setState(() => _status = v!),
            ),
            const SizedBox(height: 16),
            ListTile(
              title: const Text('Due Date'),
              subtitle: Text(DateFormat('dd MMM yyyy').format(_dueDate)),
              trailing: const Icon(Icons.calendar_today),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              tileColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              onTap: () async {
                final now = DateTime.now();
                final date = await showDatePicker(
                  context: context,
                  initialDate: _dueDate.isBefore(now) ? now : _dueDate,
                  firstDate: now,
                  lastDate: DateTime(now.year + 10),
                );
                if (date != null) setState(() => _dueDate = date);
              },
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => saveOnce(_save),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text(
                'Add Credit Card',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final creditLimit = double.parse(_creditLimitCtrl.text);
    final outstandingAmount = double.tryParse(_outstandingCtrl.text) ?? 0;

    final card = CreditCard(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameCtrl.text,
      bank: _bankCtrl.text.isEmpty ? null : _bankCtrl.text,
      cardNumber: _cardNumberCtrl.text.isEmpty ? null : _cardNumberCtrl.text,
      creditLimit: creditLimit,
      outstandingAmount: outstandingAmount,
      minimumDue: double.tryParse(_minimumDueCtrl.text) ?? 0,
      billingCycle: int.parse(_billingCycleCtrl.text),
      dueDate: _dueDate,
      rewardPoints: int.parse(_rewardPointsCtrl.text),
      status: _status,
    );

    if (widget.copyFrom != null &&
        (await DataManager.getCreditCards()).any(
          (o) => cardKey(o) == cardKey(card),
        )) {
      if (mounted) {
        showSameItem(context, card.name, 'name, bank or last 4 digits');
      }
      return;
    }

    await DataManager.saveCreditCard(card);

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Credit Card added')));
      Navigator.pop(context, true);
    }
  }
}

class EditCreditCardScreen extends StatefulWidget {
  final CreditCard card;
  final String currency;

  const EditCreditCardScreen({
    super.key,
    required this.card,
    required this.currency,
  });

  @override
  State<EditCreditCardScreen> createState() => _EditCreditCardScreenState();
}

class _EditCreditCardScreenState extends State<EditCreditCardScreen>
    with _CardBalanceFields, SaveOnce {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late TextEditingController _bankCtrl;
  late TextEditingController _cardNumberCtrl;
  @override
  late TextEditingController _creditLimitCtrl;
  @override
  late TextEditingController _outstandingCtrl;
  late TextEditingController _minimumDueCtrl;
  late TextEditingController _rewardPointsCtrl;
  late TextEditingController _billingCycleCtrl;
  late DateTime _dueDate;
  late String _status;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.card.name);
    _bankCtrl = TextEditingController(text: widget.card.bank ?? '');
    _cardNumberCtrl = TextEditingController(text: widget.card.cardNumber ?? '');
    _creditLimitCtrl = TextEditingController(
      text: editableNumber(widget.card.creditLimit),
    );
    _outstandingCtrl = TextEditingController(
      text: editableNumber(widget.card.outstandingAmount),
    );
    _minimumDueCtrl = TextEditingController(
      text: editableNumber(widget.card.minimumDue),
    );
    _rewardPointsCtrl = TextEditingController(
      text: widget.card.rewardPoints.toString(),
    );
    _billingCycleCtrl = TextEditingController(
      text: widget.card.billingCycle.toString(),
    );
    _dueDate = widget.card.dueDate;
    _status = widget.card.status;
    _outstandingChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Edit Credit Card'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        actions: [
          CopyButton(
            onPressed: () => saveOnce(
              () => openCopy(
                context,
                AddCreditCardScreen(
                  currency: widget.currency,
                  copyFrom: widget.card,
                ),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            onPressed: () => saveOnce(_delete),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          // Keeps every field built, so validate() checks scrolled-off ones.
          cacheExtent: 10000,
          padding: const EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: 100,
          ),
          children: [
            TextFormField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: 'Card Name',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.credit_card),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            BankField(
              controller: _bankCtrl,
              decoration: InputDecoration(
                labelText: 'Bank Name (Optional)',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.account_balance),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _cardNumberCtrl,
              decoration: InputDecoration(
                labelText: 'Last 4 Digits (Optional)',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.numbers),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              maxLength: 4,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _creditLimitCtrl,
              decoration: InputDecoration(
                labelText: 'Credit Limit',
                border: const OutlineInputBorder(),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.account_balance_wallet),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: _CardBalanceFields._requiredNumber,
              onChanged: (_) => _creditLimitChanged(),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _outstandingCtrl,
              decoration: InputDecoration(
                labelText: 'Outstanding Amount',
                border: const OutlineInputBorder(),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.payments),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: _CardBalanceFields._optionalNumber,
              onChanged: (_) => _outstandingChanged(),
            ),
            const SizedBox(height: 16),
            _buildAvailableField(widget.currency),
            const SizedBox(height: 16),
            TextFormField(
              controller: _minimumDueCtrl,
              decoration: InputDecoration(
                labelText: 'Minimum Due',
                border: const OutlineInputBorder(),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.money),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: _CardBalanceFields._optionalNumber,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _billingCycleCtrl,
              decoration: InputDecoration(
                labelText: 'Billing Cycle (Days)',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.calendar_month),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              validator: _CardBalanceFields._wholeDays,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _status,
              decoration: InputDecoration(
                labelText: 'Status',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.info),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              items: const [
                DropdownMenuItem(value: 'active', child: Text('Active')),
                DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
                DropdownMenuItem(value: 'blocked', child: Text('Blocked')),
              ],
              onChanged: (v) => setState(() => _status = v!),
            ),
            const SizedBox(height: 16),
            ListTile(
              title: const Text('Due Date'),
              subtitle: Text(DateFormat('dd MMM yyyy').format(_dueDate)),
              trailing: const Icon(Icons.calendar_today),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              tileColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              onTap: () async {
                final now = DateTime.now();
                final date = await showDatePicker(
                  context: context,
                  initialDate: _dueDate.isBefore(now) ? now : _dueDate,
                  firstDate: now,
                  lastDate: DateTime(now.year + 10),
                );
                if (date != null) setState(() => _dueDate = date);
              },
            ),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 10,
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: SafeArea(
          child: ElevatedButton.icon(
            onPressed: () => saveOnce(_update),
            icon: const Icon(Icons.save),
            label: const Text('Update Credit Card'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.all(16),
              elevation: 0,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _update() async {
    if (!_formKey.currentState!.validate()) return;

    final creditLimit = double.parse(_creditLimitCtrl.text);
    final outstandingAmount = double.tryParse(_outstandingCtrl.text) ?? 0;

    final updated = CreditCard(
      id: widget.card.id,
      name: _nameCtrl.text,
      bank: _bankCtrl.text.isEmpty ? null : _bankCtrl.text,
      cardNumber: _cardNumberCtrl.text.isEmpty ? null : _cardNumberCtrl.text,
      creditLimit: creditLimit,
      outstandingAmount: outstandingAmount,
      minimumDue: double.tryParse(_minimumDueCtrl.text) ?? 0,
      billingCycle: int.parse(_billingCycleCtrl.text),
      dueDate: _dueDate,
      rewardPoints: int.parse(_rewardPointsCtrl.text),
      status: _status,
      createdAt: widget.card.createdAt,
      profileId: widget.card.profileId,
      groupId: widget.card.groupId,
    );

    await DataManager.saveCreditCard(updated);

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Credit Card updated')));
      Navigator.pop(context);
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Credit Card'),
        content: const Text(
          'Are you sure you want to delete this credit card? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'Delete',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await DataManager.deleteCreditCard(widget.card.id);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Credit Card deleted')));
        Navigator.pop(context);
      }
    }
  }
}
