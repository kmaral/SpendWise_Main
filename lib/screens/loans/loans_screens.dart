import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/form_validators.dart';
import '../../utils/excel_helper.dart';
import '../../widgets/empty_state.dart';
import '../../utils/money_format.dart';

/// [date] moved on by [months], staying on the last day of a shorter month
/// (31 Jan + 1 month is 28 Feb, not 3 Mar).
DateTime _addMonths(DateTime date, int months) {
  final lastDay = DateTime(date.year, date.month + months + 1, 0);
  return DateTime(
    lastDay.year,
    lastDay.month,
    date.day < lastDay.day ? date.day : lastDay.day,
  );
}

double _remaining(String principal, String paid) {
  final left = (double.tryParse(principal) ?? 0) - (double.tryParse(paid) ?? 0);
  return left > 0 ? left : 0;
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

  double _progress(Loan loan) =>
      loan.principal > 0 ? loan.paidAmount / loan.principal : 0;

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

    return Scaffold(
      appBar: AppBar(
        title: const Text('Loans'),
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
                const SizedBox(height: 16),
                // Summary Cards
                if (!closedTab)
                  Row(
                    children: [
                      Expanded(
                        child: _LoanStatCard(
                          icon: Icons.account_balance_wallet,
                          label: 'Outstanding',
                          value: formatMoney(
                            filtered.fold<double>(
                              0,
                              (sum, loan) => sum + loan.remainingAmount,
                            ),
                            widget.currency,
                            decimals: 0,
                          ),
                          subtitle: switch (filtered
                              .where((l) => l.status == 'active')
                              .length) {
                            1 => '1 active loan',
                            final n => '$n active loans',
                          },
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _LoanStatCard(
                          icon: Icons.receipt_long,
                          label: 'Total EMI',
                          value: formatMoney(
                            filtered
                                .where((l) => l.status == 'active')
                                .fold<double>(
                                  0,
                                  (sum, loan) => sum + loan.emiAmount,
                                ),
                            widget.currency,
                            decimals: 0,
                          ),
                          subtitle: 'per month',
                          color: AppColors.warning(context),
                        ),
                      ),
                    ],
                  )
                else if (filtered.isNotEmpty)
                  SizedBox(
                    width: double.infinity,
                    child: _LoanStatCard(
                      icon: Icons.account_balance,
                      label: 'Total Loan Amount Taken',
                      value: formatMoney(
                        filtered.fold<double>(
                          0,
                          (sum, loan) => sum + loan.principalAmount,
                        ),
                        widget.currency,
                        decimals: 0,
                      ),
                      subtitle: filtered.length == 1
                          ? '1 closed loan'
                          : '${filtered.length} closed loans',
                      color: AppColors.income(context),
                    ),
                  ),
              ],
            ),
          ),
          if (filtered.isNotEmpty) _buildSortBar(sort, descending),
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
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 96),
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final loan = filtered[index];
                      return Card(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: ListTile(
                          title: Text(
                            loan.name,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              Text(
                                'Principal: ${formatMoney(loan.principal, widget.currency, decimals: 0)}',
                              ),
                              Text(
                                'Paid: ${formatMoney(loan.paidAmount, widget.currency, decimals: 0)}',
                                style: TextStyle(
                                  color: AppColors.income(context),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Remaining: ${formatMoney(loan.remainingAmount, widget.currency, decimals: 0)}',
                                style: TextStyle(
                                  color: AppColors.warning(context),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'EMI: ${formatMoney(loan.emiAmount, widget.currency, decimals: 0)}/month',
                              ),
                              const Divider(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Start: ${DateFormat('dd MMM yy').format(loan.startDate)}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  Expanded(
                                    child: Text(
                                      'End: ${DateFormat('dd MMM yy').format(loan.endDate)}',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                              if (loan.paymentHistory.isNotEmpty)
                                Container(
                                  margin: const EdgeInsets.only(top: 4),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    gradient: HeaderColors.gradientOf(context),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    'Payments: ${loan.paymentsCompleted}/${loan.tenureMonths}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          'Repayment Progress',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '${(_progress(loan) * 100).toStringAsFixed(1)}%',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.bold,
                                          color:
                                              loan.paidAmount >= loan.principal
                                              ? AppColors.income(context)
                                              : Theme.of(
                                                  context,
                                                ).colorScheme.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: LinearProgressIndicator(
                                      value: _progress(loan).clamp(0.0, 1.0),
                                      minHeight: 8,
                                      backgroundColor: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.1),
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        loan.paidAmount >= loan.principal
                                            ? AppColors.income(context)
                                            : Theme.of(
                                                context,
                                              ).colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: loan.status == 'active'
                                    ? [
                                        AppColors.income(context),
                                        AppColors.income(
                                          context,
                                        ).withValues(alpha: 0.8),
                                      ]
                                    : [
                                        Theme.of(context).colorScheme.onSurface
                                            .withValues(alpha: 0.35),
                                        Theme.of(context).colorScheme.onSurface
                                            .withValues(alpha: 0.25),
                                      ],
                              ),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              loan.status.toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => EditLoanScreen(
                                  loan: loan,
                                  currency: widget.currency,
                                ),
                              ),
                            );
                            await _refresh();
                          },
                        ),
                      );
                    },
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

  Widget _buildSortBar(_LoanSort sort, bool descending) {
    final cs = Theme.of(context).colorScheme;
    final style = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: cs.primary,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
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

  const AddLoanScreen({super.key, required this.currency});

  @override
  State<AddLoanScreen> createState() => _AddLoanScreenState();
}

class _AddLoanScreenState extends State<AddLoanScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _lenderCtrl = TextEditingController();
  final _principalCtrl = TextEditingController();
  final _emiCtrl = TextEditingController();
  final _paidCtrl = TextEditingController(text: '0');
  final _tenureCtrl = TextEditingController();
  final _interestRateCtrl = TextEditingController();
  String _status = 'active';
  String _type = 'personal';
  DateTime _startDate = DateTime.now();

  double get _calculatedRemaining =>
      _remaining(_principalCtrl.text, _paidCtrl.text);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Add Loan'),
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
              validator: (v) => v?.isEmpty ?? true ? 'Required' : null,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _lenderCtrl,
              decoration: InputDecoration(
                labelText: 'Lender / Bank Name',
                hintText: 'e.g., HDFC Bank, IDFC First Bank',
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
                labelText: 'Paid Amount',
                hintText: 'Amount already paid',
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
            _InfoRow(
              label: 'Remaining Amount',
              value: formatMoney(_calculatedRemaining, widget.currency),
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _tenureCtrl,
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
              onPressed: _save,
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
    final endDate = _addMonths(_startDate, tenureMonths);
    final nextPaymentDate = _addMonths(_startDate, 1);

    final loan = Loan(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameCtrl.text,
      lender: _lenderCtrl.text.isEmpty ? null : _lenderCtrl.text,
      type: _type,
      principalAmount: double.parse(_principalCtrl.text),
      totalPaid: double.parse(_paidCtrl.text),
      remainingAmount: _calculatedRemaining,
      emiAmount: double.parse(_emiCtrl.text),
      interestRate: _interestRateCtrl.text.isEmpty
          ? null
          : double.parse(_interestRateCtrl.text),
      tenureMonths: tenureMonths,
      status: _status,
      startDate: _startDate,
      endDate: endDate,
      nextDueDate: nextPaymentDate,
    );

    await DataManager.saveLoan(loan);

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Loan added successfully')));
      Navigator.pop(context);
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

class _EditLoanScreenState extends State<EditLoanScreen> {
  final _formKey = GlobalKey<FormState>();

  /// The loan as last saved; recording a payment replaces it.
  late Loan _loan = widget.loan;
  late TextEditingController _nameCtrl;
  late TextEditingController _lenderCtrl;
  late TextEditingController _principalCtrl;
  late TextEditingController _paidCtrl;
  late TextEditingController _emiCtrl;
  late TextEditingController _tenureCtrl;
  late TextEditingController _interestRateCtrl;
  late String _status;
  late String _type;
  late DateTime _startDate;
  late DateTime _endDate;
  late DateTime _nextPaymentDate;

  double get _calculatedRemaining =>
      _remaining(_principalCtrl.text, _paidCtrl.text);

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
    _nextPaymentDate = widget.loan.nextPaymentDate;
  }

  void _recalculateEndDate() {
    final tenure = int.tryParse(_tenureCtrl.text) ?? 0;
    if (tenure <= 0) return;
    _endDate = _addMonths(_startDate, tenure);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit Loan'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        actions: [
          IconButton(icon: const Icon(Icons.delete), onPressed: _delete),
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
            TextFormField(
              controller: _lenderCtrl,
              decoration: InputDecoration(
                labelText: 'Lender / Bank Name',
                hintText: 'e.g., HDFC Bank, IDFC First Bank',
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
                labelText: 'Paid Amount',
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
            _InfoRow(
              label: 'Remaining Amount',
              value: formatMoney(_calculatedRemaining, widget.currency),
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
            //const SizedBox(height: 16),
            // ListTile(
            //   title: const Text('Next Payment Date'),
            //   subtitle: Text(DateFormat('dd MMM yyyy').format(_nextPaymentDate)),
            //   trailing: const Icon(Icons.calendar_today),
            //   shape: RoundedRectangleBorder(
            //     borderRadius: BorderRadius.circular(8),
            //     side: BorderSide(color: Colors.grey.shade400),
            //   ),
            //   onTap: () async {
            //     final date = await showDatePicker(
            //       context: context,
            //       initialDate: _nextPaymentDate,
            //       firstDate: DateTime.now(),
            //       lastDate: DateTime(2050),
            //     );
            //     if (date != null) setState(() => _nextPaymentDate = date);
            //   },
            // ),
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
                                    ).format(payment.date),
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
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.add),
                    label: const Text('Record Payment'),
                    onPressed: _recordPayment,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.all(16),
                    ),
                  ),
                ),
              ],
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
            onPressed: _update,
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

  Future<void> _recordPayment() async {
    final amountCtrl = TextEditingController(
      text: _loan.emiAmount > 0 ? editableNumber(_loan.emiAmount) : '',
    );
    final notesCtrl = TextEditingController();
    final paymentFormKey = GlobalKey<FormState>();
    DateTime paymentDate = DateTime.now();

    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Record Payment'),
          scrollable: true,
          content: Form(
            key: paymentFormKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: amountCtrl,
                  validator: validateAmount,
                  decoration: InputDecoration(
                    labelText: 'Amount',
                    border: const OutlineInputBorder(),
                    prefixText: widget.currency,
                  ),
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: 16),
                ListTile(
                  title: const Text('Payment Date'),
                  subtitle: Text(DateFormat('dd MMM yyyy').format(paymentDate)),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: paymentDate,
                      firstDate: DateTime(2000),
                      lastDate: DateTime.now(),
                    );
                    if (date != null) setState(() => paymentDate = date);
                  },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Notes (Optional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (paymentFormKey.currentState!.validate()) {
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (result == true && mounted) {
      final payment = LoanPayment(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        amount: double.parse(amountCtrl.text),
        date: paymentDate,
        notes: notesCtrl.text.isNotEmpty ? notesCtrl.text : null,
      );

      // Saved right away, on top of the stored loan, so the payment is kept
      // even if the form is closed without pressing Update.
      final stored =
          (await DataManager.getLoans())
              .where((l) => l.id == _loan.id)
              .firstOrNull ??
          _loan;
      final paid = stored.paidAmount + payment.amount;
      final left = stored.principal - paid;
      final saved = stored.copyWith(
        totalPaid: paid,
        remainingAmount: left > 0 ? left : 0,
        nextDueDate: _addMonths(stored.nextPaymentDate, 1),
        paymentHistory: [...stored.paymentHistory, payment],
      );
      await DataManager.saveLoan(saved);
      if (!mounted) return;

      setState(() {
        _loan = saved;
        // Other edits still in the form stay as typed.
        _paidCtrl.text = editableNumber(saved.paidAmount);
        _nextPaymentDate = saved.nextPaymentDate;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Payment recorded successfully')),
      );
    }
  }

  Future<void> _update() async {
    if (!_formKey.currentState!.validate()) return;

    final tenureMonths = int.parse(_tenureCtrl.text);

    final updated = _loan.copyWith(
      name: _nameCtrl.text,
      type: _type,
      principalAmount: double.parse(_principalCtrl.text),
      totalPaid: double.parse(_paidCtrl.text),
      remainingAmount: _calculatedRemaining,
      emiAmount: double.parse(_emiCtrl.text),
      tenureMonths: tenureMonths,
      status: _status,
      startDate: _startDate,
      endDate: _endDate,
      nextDueDate: _nextPaymentDate,
    );
    // Set directly: copyWith treats null as "unchanged", so a cleared field
    // would silently come back.
    updated
      ..lender = _lenderCtrl.text.trim().isEmpty
          ? null
          : _lenderCtrl.text.trim()
      ..interestRate = double.tryParse(_interestRateCtrl.text);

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

/// Icon + label + big value + subtitle stat card for the Loans list header
/// (Outstanding / Total EMI) — theme-aware tint instead of a hardcoded
/// `Colors.orange`/`Colors.blue` pastel card, so it stays legible in dark mode.
class _LoanStatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String subtitle;
  final Color color;

  const _LoanStatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.subtitle,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: color.withValues(alpha: 0.25)),
      ),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 12,
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11,
                color: color.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A label/value banner for a derived, read-only figure (remaining amount,
/// computed end date) inside the add/edit loan forms — a tinted-and-bordered
/// container rather than a hardcoded `Colors.blue.shade50` card, so it stays
/// legible in dark mode instead of glowing pastel on a near-black background.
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
