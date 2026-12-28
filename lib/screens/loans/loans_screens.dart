import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/copy_item.dart';
import '../../utils/form_validators.dart';
import '../../utils/excel_helper.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/bank_field.dart';
import '../../widgets/bank_groups.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/soft_panel.dart';
import '../../utils/loan_math.dart';
import '../../utils/money_format.dart';
import '../../utils/save_once.dart';
import 'loan_details.dart';
import 'loan_report_screen.dart';

/// The loan as typed into a form, to show how the money paid splits up.
Loan _typedLoan({
  required String principal,
  required String paid,
  required String principalPaid,
  required String emi,
  required String rate,
  required String tenure,
  required String status,
  List<LoanPayment> history = const [],
}) {
  final now = DateTime.now();
  double number(String text) => double.tryParse(text.trim()) ?? 0;
  return Loan(
    id: '',
    name: '',
    principalAmount: number(principal),
    totalPaid: number(paid),
    principalPaid: double.tryParse(principalPaid.trim()),
    remainingAmount: 0,
    emiAmount: number(emi),
    interestRate: double.tryParse(rate.trim()),
    tenureMonths: int.tryParse(tenure.trim()) ?? 0,
    status: status,
    startDate: now,
    endDate: now,
    nextDueDate: now,
    paymentHistory: history,
  )..refreshRemaining();
}

String? _validatePrincipalPaid(String? value, String paid, String principal) {
  final problem = validateOptionalNotNegative(value);
  final amount = double.tryParse(value?.trim() ?? '');
  if (problem != null || amount == null) return problem;
  if (amount > (double.tryParse(paid) ?? 0)) {
    return "Can't be more than the total paid";
  }
  return amount > (double.tryParse(principal) ?? 0)
      ? "Can't be more than the loan"
      : null;
}

/// Ways to order the loans. Month and year are those the loan started in.
enum _LoanSort {
  name('Name'),
  month('Month'),
  year('Year'),
  amount('Loan amount'),
  tenure('Tenure');

  const _LoanSort(this.label);
  final String label;

  /// Whether the biggest or newest is the more useful one to see first.
  bool get startsDescending => this == year || this == amount || this == tenure;

  /// Ascending; equal loans fall back to the date they started.
  int compare(Loan a, Loan b) {
    final order = switch (this) {
      name => a.name.trim().toLowerCase().compareTo(
        b.name.trim().toLowerCase(),
      ),
      // January to December, whatever the year.
      month => a.startDate.month.compareTo(b.startDate.month),
      // The start date below then puts each year's loans in month order.
      year => a.startDate.year.compareTo(b.startDate.year),
      amount => a.principalAmount.compareTo(b.principalAmount),
      tenure => a.tenureMonths.compareTo(b.tenureMonths),
    };
    return order != 0 ? order : a.startDate.compareTo(b.startDate);
  }

  String directionLabel(bool descending) => switch (this) {
    name => descending ? 'Z to A' : 'A to Z',
    month => descending ? 'Dec to Jan' : 'Jan to Dec',
    year => descending ? 'Newest first' : 'Oldest first',
    amount => descending ? 'Highest first' : 'Lowest first',
    tenure => descending ? 'Longest first' : 'Shortest first',
  };
}

class LoansScreen extends StatefulWidget {
  final List<Loan> loans;
  final String currency;
  final VoidCallback onChanged;

  const LoansScreen({
    super.key,
    required this.loans,
    required this.currency,
    required this.onChanged,
  });

  @override
  State<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends State<LoansScreen> {
  String _statusFilter = 'active';

  /// The bank to show, by its group's key; null for all.
  String? _bank;

  /// Banks whose loans are folded away.
  final Set<String> _folded = {};

  /// Each tab's order, and whether it's descending.
  final Map<String, (_LoanSort, bool)> _sorting = {
    for (final tab in ['all', 'active', 'closed']) tab: (_LoanSort.year, true),
  };

  // Kept here rather than read from the widget: this is a pushed route, so
  // the list it was opened with never refreshes on its own.
  late List<Loan> _loans = widget.loans;
  StreamSubscription<List<Loan>>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscription = DataManager.watchLoans()?.listen((latest) {
      if (mounted) setState(() => _loans = latest);
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    widget.onChanged();
    final latest = await DataManager.getLoans();
    if (mounted) setState(() => _loans = latest);
  }

  @override
  Widget build(BuildContext context) {
    final closedTab = _statusFilter == 'closed';
    var filtered = [..._loans];
    if (_statusFilter != 'all') {
      filtered = filtered.where((l) => l.status == _statusFilter).toList();
    }
    final (sort, descending) = _sorting[_statusFilter]!;
    filtered.sort((a, b) {
      final order = sort.compare(a, b);
      return descending ? -order : order;
    });
    final banks = BankGroup.of(filtered, (l) => l.lender);
    // The chosen bank may have no loans in this tab.
    final chosen = banks.where((b) => b.key == _bank).firstOrNull;
    if (chosen != null) filtered = chosen.items;
    final headed =
        chosen == null && (banks.length > 1 || banks.any((b) => b.hasBank));

    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Loans'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        actions: [
          if (filtered.isNotEmpty)
            IconButton(
              tooltip: 'Download Excel',
              icon: const Icon(Icons.download),
              onPressed: () => _exportExcel(filtered),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Column(
              children: [
                // Full width and no tick, so it keeps its size when the
                // selection changes.
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'all', label: Text('All')),
                      ButtonSegment(value: 'active', label: Text('Active')),
                      ButtonSegment(value: 'closed', label: Text('Closed')),
                    ],
                    selected: {_statusFilter},
                    onSelectionChanged: (v) =>
                        setState(() => _statusFilter = v.first),
                  ),
                ),
              ],
            ),
          ),
          BankFilterChips(
            groups: banks,
            selected: chosen?.key,
            onChanged: (key) => setState(() => _bank = key),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: EmptyState(
                      icon: Icons.account_balance_outlined,
                      title: _loans.isEmpty
                          ? 'No loans yet'
                          : 'No $_statusFilter loans',
                      subtitle: _statusFilter == 'closed'
                          ? 'Loans you mark as closed appear here'
                          : 'Tap + to track EMIs and what is left to pay',
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    children: [
                      _summary(filtered),
                      _buildSortBar(sort, descending),
                      if (!headed)
                        for (final l in filtered) SoftPanel(child: _row(l))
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
                                '${b.items.length} loan${b.items.length == 1 ? '' : 's'}',
                            amount: AmountAndNote(
                              formatMoney(
                                b.items.fold(
                                  0,
                                  (sum, l) =>
                                      sum +
                                      (closedTab
                                          ? l.principalAmount
                                          : l.remainingAmount),
                                ),
                                widget.currency,
                                decimals: 0,
                              ),
                              note: closedTab ? 'borrowed' : 'left to pay',
                            ),
                            open: !_folded.contains(b.key),
                            onToggle: () => setState(
                              () => _folded.remove(b.key) || _folded.add(b.key),
                            ),
                            rows: () => [
                              for (final l in b.items) _row(l, headed: true),
                            ],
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
              builder: (context) => AddLoanScreen(currency: widget.currency),
            ),
          );
          await _refresh();
        },
        icon: const Icon(Icons.add),
        label: const Text('Add Loan'),
      ),
    );
  }

  Widget _row(Loan loan, {bool headed = false}) => LoanRow(
    loan: loan,
    currency: widget.currency,
    showLender: !headed,
    onTap: () async {
      if (await openLoan(context, loan, widget.currency)) await _refresh();
    },
  );

  /// What is left to pay on the active loans shown, or what the closed ones
  /// came to.
  Widget _summary(List<Loan> shown) {
    String money(double v) => formatMoney(v, widget.currency, decimals: 0);
    double sum(Iterable<Loan> loans, double Function(Loan) of) =>
        loans.fold(0.0, (s, l) => s + of(l));
    String count(int n, String kind) => '$n $kind loan${n == 1 ? '' : 's'}';
    if (_statusFilter == 'closed') {
      return GlassCard(
        label: 'Total borrowed',
        count: count(shown.length, 'closed'),
        amount: money(sum(shown, (l) => l.principalAmount)),
      );
    }
    final active = shown.where((l) => l.isActive);
    final borrowed = sum(active, (l) => l.principalAmount);
    final repaid = sum(active, (l) => l.principalRepaid);
    final share = borrowed > 0 ? (repaid / borrowed).clamp(0.0, 1.0) : 0.0;
    return GlassCard(
      label: 'Outstanding',
      count: count(active.length, 'active'),
      amount: money(sum(shown, (l) => l.remainingAmount)),
      stats: [
        ('EMI a month', money(sum(active, (l) => l.emiAmount)), null),
        ('Borrowed', money(borrowed), null),
      ],
      parts: [
        if (borrowed > 0) ...[
          (label: 'Repaid', share: share, color: GlassCard.aqua),
          (label: 'Left', share: 1 - share, color: GlassCard.orange),
        ],
      ],
    );
  }

  Widget _buildSortBar(_LoanSort sort, bool descending) {
    final cs = Theme.of(context).colorScheme;
    final style = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: cs.primary,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: PopupMenuButton<_LoanSort>(
              tooltip: 'Sort loans',
              initialValue: sort,
              onSelected: (v) => setState(
                () => _sorting[_statusFilter] = (v, v.startsDescending),
              ),
              itemBuilder: (_) => [
                for (final s in _LoanSort.values)
                  PopupMenuItem(value: s, child: Text(s.label)),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.sort, size: 18, color: cs.primary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Sort: ${sort.label}',
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
                    ),
                    Icon(Icons.arrow_drop_down, color: cs.primary),
                  ],
                ),
              ),
            ),
          ),
          TextButton.icon(
            onPressed: () =>
                setState(() => _sorting[_statusFilter] = (sort, !descending)),
            icon: Icon(
              descending ? Icons.arrow_downward : Icons.arrow_upward,
              size: 16,
            ),
            label: Text(sort.directionLabel(descending), style: style),
          ),
        ],
      ),
    );
  }

  Future<void> _exportExcel(List<Loan> loans) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    final filePath = await ExcelHelper.exportLoans(loans, widget.currency);
    if (!mounted) return;
    Navigator.pop(context);

    if (filePath == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Failed to export loans')));
      return;
    }

    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export Successful'),
        content: Text(
          'Exported ${loans.length} loan${loans.length == 1 ? '' : 's'}.\n\n$filePath',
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

class AddLoanScreen extends StatefulWidget {
  final String currency;

  /// Fills the form in from this one.
  final Loan? copyFrom;

  const AddLoanScreen({super.key, required this.currency, this.copyFrom});

  @override
  State<AddLoanScreen> createState() => _AddLoanScreenState();
}

class _AddLoanScreenState extends State<AddLoanScreen> with SaveOnce {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _lenderCtrl = TextEditingController();
  final _principalCtrl = TextEditingController();
  final _emiCtrl = TextEditingController();
  final _paidCtrl = TextEditingController(text: '0');
  final _principalPaidCtrl = TextEditingController();
  final _tenureCtrl = TextEditingController();
  final _interestRateCtrl = TextEditingController();
  String _status = 'active';
  String _type = 'personal';
  DateTime _startDate = DateTime.now();

  @override
  void initState() {
    super.initState();
    final from = widget.copyFrom;
    if (from == null) return;
    // Nothing paid yet: the payments belong to the other loan.
    _nameCtrl.text = from.name;
    _lenderCtrl.text = from.lender ?? '';
    _principalCtrl.text = editableNumber(from.principalAmount);
    _emiCtrl.text = editableNumber(from.emiAmount);
    _tenureCtrl.text = '${from.tenureMonths}';
    _interestRateCtrl.text = editableNumber(from.interestRate);
    _type = from.type ?? 'personal';
    _startDate = from.startDate;
  }

  Loan get _typed => _typedLoan(
    principal: _principalCtrl.text,
    paid: _paidCtrl.text,
    principalPaid: _principalPaidCtrl.text,
    emi: _emiCtrl.text,
    rate: _interestRateCtrl.text,
    tenure: _tenureCtrl.text,
    status: _status,
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle(widget.copyFrom == null ? 'Add Loan' : 'Copy Loan'),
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
                labelText: 'Loan Name',
                hintText: 'e.g., Home Loan, Car Loan',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.label),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            BankField(
              controller: _lenderCtrl,
              decoration: InputDecoration(
                labelText: 'Lender / Bank Name',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.account_balance),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: InputDecoration(
                labelText: 'Loan Type',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.category),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'personal',
                  child: Text('Personal Loan'),
                ),
                DropdownMenuItem(value: 'home', child: Text('Home Loan')),
                DropdownMenuItem(value: 'car', child: Text('Car Loan')),
                DropdownMenuItem(
                  value: 'education',
                  child: Text('Education Loan'),
                ),
                DropdownMenuItem(
                  value: 'business',
                  child: Text('Business Loan'),
                ),
                DropdownMenuItem(value: 'other', child: Text('Other')),
              ],
              onChanged: (v) => setState(() => _type = v!),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _principalCtrl,
              decoration: InputDecoration(
                labelText: 'Principal Amount (Total Loan)',
                hintText: 'Total loan amount taken',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.account_balance_wallet),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              validator: validateAmount,
              onChanged: (v) => setState(() {}),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _emiCtrl,
              onChanged: (v) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'EMI Amount',
                hintText: 'Monthly installment amount',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.payments),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              validator: validateNotNegative,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _interestRateCtrl,
              onChanged: (v) => setState(() {}),
              validator: validateOptionalNotNegative,
              decoration: InputDecoration(
                labelText: 'Interest Rate (% per annum)',
                hintText: 'e.g., 12.5',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                suffixText: '%',
                prefixIcon: const Icon(Icons.percent),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _paidCtrl,
              decoration: InputDecoration(
                labelText: 'Total Paid So Far',
                hintText: 'EMIs and extra payments, interest included',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.check_circle),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              validator: validateNotNegative,
              onChanged: (v) => setState(() {}),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _principalPaidCtrl,
              validator: (v) => _validatePrincipalPaid(
                v,
                _paidCtrl.text,
                _principalCtrl.text,
              ),
              decoration: InputDecoration(
                labelText: 'Principal Paid (optional)',
                helperText:
                    'From your bank statement. Left empty, it is worked out '
                    'from the rate and EMI.',
                helperMaxLines: 3,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.pie_chart),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              onChanged: (v) => setState(() {}),
            ),
            const SizedBox(height: 16),
            _InfoRow(
              label: 'Interest paid',
              value: formatMoney(_typed.interestPaid, widget.currency),
              color: AppColors.warning(context),
            ),
            const SizedBox(height: 8),
            _InfoRow(
              label: 'Principal remaining',
              value: formatMoney(_typed.remainingAmount, widget.currency),
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _tenureCtrl,
              onChanged: (v) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Tenure (Months)',
                hintText: 'e.g., 60 for 5 years',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.schedule),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              validator: validateWholeNumber,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _status,
              decoration: InputDecoration(
                labelText: 'Status',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.info),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              items: const [
                DropdownMenuItem(value: 'active', child: Text('Active')),
                DropdownMenuItem(value: 'closed', child: Text('Closed')),
              ],
              onChanged: (v) => setState(() => _status = v!),
            ),
            const SizedBox(height: 16),
            ListTile(
              title: const Text('Start Date'),
              subtitle: Text(DateFormat('dd MMM yyyy').format(_startDate)),
              trailing: const Icon(Icons.calendar_today),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              onTap: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: _startDate,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2050),
                );
                if (date != null) setState(() => _startDate = date);
              },
            ),
            const SizedBox(height: 8),
            _InfoRow(
              label: 'End Date',
              value: DateFormat('dd MMM yyyy').format(
                DateTime(
                  _startDate.year,
                  _startDate.month + (int.tryParse(_tenureCtrl.text) ?? 0),
                  _startDate.day,
                ),
              ),
              color: Theme.of(context).colorScheme.primary,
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
              ),
              child: const Text('Add Loan', style: TextStyle(fontSize: 16)),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    final tenureMonths = int.parse(_tenureCtrl.text);
    final endDate = addMonths(_startDate, tenureMonths);

    final loan = Loan(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameCtrl.text,
      lender: _lenderCtrl.text.isEmpty ? null : _lenderCtrl.text,
      type: _type,
      principalAmount: double.parse(_principalCtrl.text),
      totalPaid: double.parse(_paidCtrl.text),
      principalPaid: double.tryParse(_principalPaidCtrl.text),
      remainingAmount: _typed.remainingAmount,
      emiAmount: double.parse(_emiCtrl.text),
      interestRate: _interestRateCtrl.text.isEmpty
          ? null
          : double.parse(_interestRateCtrl.text),
      tenureMonths: tenureMonths,
      status: _status,
      startDate: _startDate,
      endDate: endDate,
      nextDueDate: _startDate,
    )..refreshDueDate();

    if (widget.copyFrom != null &&
        (await DataManager.getLoans()).any(
          (o) => loanKey(o) == loanKey(loan),
        )) {
      if (mounted) {
        showSameItem(context, loan.name, 'name, lender, amount or start date');
      }
      return;
    }

    await DataManager.saveLoan(loan);

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Loan added successfully')));
      Navigator.pop(context, true);
    }
  }
}

class EditLoanScreen extends StatefulWidget {
  final Loan loan;
  final String currency;
  const EditLoanScreen({super.key, required this.loan, required this.currency});

  @override
  State<EditLoanScreen> createState() => _EditLoanScreenState();
}

class _EditLoanScreenState extends State<EditLoanScreen> with SaveOnce {
  final _formKey = GlobalKey<FormState>();

  Loan get _loan => widget.loan;
  late TextEditingController _nameCtrl;
  late TextEditingController _lenderCtrl;
  late TextEditingController _principalCtrl;
  late TextEditingController _paidCtrl;
  late TextEditingController _principalPaidCtrl;
  late TextEditingController _emiCtrl;
  late TextEditingController _tenureCtrl;
  late TextEditingController _interestRateCtrl;
  late String _status;
  late String _type;
  late DateTime _startDate;
  late DateTime _endDate;

  Loan get _typed => _typedLoan(
    principal: _principalCtrl.text,
    paid: _paidCtrl.text,
    principalPaid: _principalPaidCtrl.text,
    emi: _emiCtrl.text,
    rate: _interestRateCtrl.text,
    tenure: _tenureCtrl.text,
    status: _status,
    history: _loan.paymentHistory,
  );

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.loan.name);
    _lenderCtrl = TextEditingController(text: widget.loan.lender ?? '');
    _principalCtrl = TextEditingController(
      text: editableNumber(widget.loan.principal),
    );
    _paidCtrl = TextEditingController(
      text: editableNumber(widget.loan.paidAmount),
    );
    _principalPaidCtrl = TextEditingController(
      text: editableNumber(widget.loan.principalPaid),
    );
    _emiCtrl = TextEditingController(
      text: editableNumber(widget.loan.emiAmount),
    );
    _interestRateCtrl = TextEditingController(
      text: editableNumber(widget.loan.interestRate),
    );
    _tenureCtrl = TextEditingController(
      text: widget.loan.tenureMonths.toString(),
    );
    _status = widget.loan.status;
    _type = widget.loan.type ?? 'personal';
    _startDate = widget.loan.startDate;
    _endDate = widget.loan.endDate;
  }

  void _recalculateEndDate() {
    final tenure = int.tryParse(_tenureCtrl.text) ?? 0;
    if (tenure <= 0) return;
    _endDate = addMonths(_startDate, tenure);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Edit Loan'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        actions: [
          IconButton(
            tooltip: 'Report & calculator',
            icon: const Icon(Icons.calculate),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) =>
                    LoanReportScreen(loan: _loan, currency: widget.currency),
              ),
            ),
          ),
          CopyButton(
            onPressed: () => saveOnce(
              () => openCopy(
                context,
                AddLoanScreen(currency: widget.currency, copyFrom: _loan),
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
              validator: (v) => v?.trim().isEmpty ?? true ? 'Required' : null,
              decoration: InputDecoration(
                labelText: 'Loan Name',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.label),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
            ),
            const SizedBox(height: 16),
            BankField(
              controller: _lenderCtrl,
              decoration: InputDecoration(
                labelText: 'Lender / Bank Name',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.account_balance),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: InputDecoration(
                labelText: 'Loan Type',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.category),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'personal',
                  child: Text('Personal Loan'),
                ),
                DropdownMenuItem(value: 'home', child: Text('Home Loan')),
                DropdownMenuItem(value: 'car', child: Text('Car Loan')),
                DropdownMenuItem(
                  value: 'education',
                  child: Text('Education Loan'),
                ),
                DropdownMenuItem(
                  value: 'business',
                  child: Text('Business Loan'),
                ),
                DropdownMenuItem(value: 'other', child: Text('Other')),
              ],
              onChanged: (v) => setState(() => _type = v!),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _principalCtrl,
              validator: validateAmount,
              decoration: InputDecoration(
                labelText: 'Principal Amount (Total Loan)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.account_balance_wallet),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              onChanged: (v) => setState(() {}),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _emiCtrl,
              onChanged: (v) => setState(() {}),
              validator: validateNotNegative,
              decoration: InputDecoration(
                labelText: 'EMI Amount',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.payments),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _interestRateCtrl,
              onChanged: (v) => setState(() {}),
              validator: validateOptionalNotNegative,
              decoration: InputDecoration(
                labelText: 'Interest Rate (% per annum)',
                hintText: 'e.g., 12.5',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                suffixText: '%',
                prefixIcon: const Icon(Icons.percent),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _paidCtrl,
              validator: validateNotNegative,
              decoration: InputDecoration(
                labelText: 'Total Paid So Far',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.check_circle),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              onChanged: (v) => setState(() {}),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _principalPaidCtrl,
              validator: (v) => _validatePrincipalPaid(
                v,
                _paidCtrl.text,
                _principalCtrl.text,
              ),
              decoration: InputDecoration(
                labelText: 'Principal Paid (optional)',
                helperText:
                    'From your bank statement. Left empty, it is worked out '
                    'from the rate and EMI.',
                helperMaxLines: 3,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixText: widget.currency,
                prefixIcon: const Icon(Icons.pie_chart),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              onChanged: (v) => setState(() {}),
            ),
            const SizedBox(height: 16),
            _InfoRow(
              label: 'Interest paid',
              value: formatMoney(_typed.interestPaid, widget.currency),
              color: AppColors.warning(context),
            ),
            const SizedBox(height: 8),
            _InfoRow(
              label: 'Principal remaining',
              value: formatMoney(_typed.remainingAmount, widget.currency),
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _tenureCtrl,
              validator: validateWholeNumber,
              decoration: InputDecoration(
                labelText: 'Tenure (Months)',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.schedule),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(_recalculateEndDate),
            ),
            const SizedBox(height: 16),
            ListTile(
              title: const Text('Start Date'),
              subtitle: Text(DateFormat('dd MMM yyyy').format(_startDate)),
              trailing: const Icon(Icons.calendar_today),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              onTap: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: _startDate,
                  firstDate: DateTime(2000),
                  lastDate: DateTime(2050),
                );
                if (date != null) {
                  setState(() {
                    _startDate = date;
                    _recalculateEndDate();
                  });
                }
              },
            ),
            const SizedBox(height: 16),
            ListTile(
              title: const Text('End Date'),
              subtitle: Text(DateFormat('dd MMM yyyy').format(_endDate)),
              trailing: const Icon(Icons.calendar_today),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              onTap: () async {
                final date = await showDatePicker(
                  context: context,
                  initialDate: _endDate.isBefore(_startDate)
                      ? _startDate
                      : _endDate,
                  firstDate: _startDate,
                  lastDate: DateTime(2060),
                );
                if (date != null) setState(() => _endDate = date);
              },
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _status,
              decoration: InputDecoration(
                labelText: 'Status',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                prefixIcon: const Icon(Icons.info),
                filled: true,
                fillColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              ),
              items: ['active', 'closed']
                  .map(
                    (s) => DropdownMenuItem(
                      value: s,
                      child: Text(s.toUpperCase()),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _status = v!),
            ),
            const SizedBox(height: 16),
            if (_loan.paymentHistory.isNotEmpty)
              Card(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Payment History (${_loan.paymentsCompleted} payments)',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      ..._loan.paymentHistory.reversed
                          .take(3)
                          .map(
                            (payment) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    DateFormat(
                                          'dd MMM yy',
                                        ).format(payment.date) +
                                        (payment.isExtra ? ' · Extra' : ''),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  Text(
                                    formatMoney(
                                      payment.amount,
                                      widget.currency,
                                      decimals: 0,
                                    ),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      if (_loan.paymentHistory.length > 3)
                        Text(
                          '... and ${_loan.paymentHistory.length - 3} more',
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Text(
              'To record a payment, add it in Transactions and choose this '
              'loan. Its balance and next EMI date update by themselves.',
              style: fadedText(context, size: 13),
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
            label: const Text('Update Loan Details'),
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

    final tenureMonths = int.parse(_tenureCtrl.text);

    final updated = _loan.copyWith(
      name: _nameCtrl.text,
      type: _type,
      principalAmount: double.parse(_principalCtrl.text),
      totalPaid: double.parse(_paidCtrl.text),
      remainingAmount: _typed.remainingAmount,
      emiAmount: double.parse(_emiCtrl.text),
      tenureMonths: tenureMonths,
      status: _status,
      startDate: _startDate,
      endDate: _endDate,
    );
    // Set directly: copyWith treats null as "unchanged", so a cleared field
    // would silently come back.
    updated
      ..lender = _lenderCtrl.text.trim().isEmpty
          ? null
          : _lenderCtrl.text.trim()
      ..interestRate = double.tryParse(_interestRateCtrl.text)
      ..principalPaid = double.tryParse(_principalPaidCtrl.text)
      ..refreshDueDate();

    await DataManager.saveLoan(updated);

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Loan updated')));
      Navigator.pop(context);
    }
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Loan'),
        content: const Text('Are you sure?'),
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
      await DataManager.deleteLoan(widget.loan.id);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Loan deleted')));
        Navigator.pop(context);
      }
    }
  }
}

/// A figure that follows from what is typed in the form.
class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _InfoRow({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 16,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
