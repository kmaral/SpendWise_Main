import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../data/data_manager.dart';
import '../../models/models.dart';

class PaymentMethodReportScreen extends StatefulWidget {
  final String currency;

  const PaymentMethodReportScreen({super.key, required this.currency});

  @override
  State<PaymentMethodReportScreen> createState() =>
      _PaymentMethodReportScreenState();
}

class _PaymentMethodReportScreenState extends State<PaymentMethodReportScreen> {
  DateTime _selectedMonth = DateTime.now();
  List<Transaction> _transactions = [];
  List<PaymentMethod> _paymentMethods = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    final transactions = await DataManager.getTransactions();
    final methods = await DataManager.getPaymentMethods();
    if (mounted) {
      setState(() {
        _transactions = transactions;
        _paymentMethods = methods;
        _isLoading = false;
      });
    }
  }

  Map<String, dynamic> _getPaymentMethodStats() {
    final filtered = _transactions.where((t) {
      return t.date.year == _selectedMonth.year &&
          t.date.month == _selectedMonth.month &&
          t.type != 'transfer';
    }).toList();

    // Group by payment method type
    final Map<String, List<Transaction>> groupedByType = {};
    final Map<String, double> totalByType = {};
    final Map<String, int> countByType = {};

    // UPI breakdown by payment method labels
    final Map<String, double> upiBreakdown = {};
    final Map<String, int> upiCount = {};
    final Map<String, String> upiNameByMethod = {};
    final Map<String, List<Transaction>> upiTransactionsByMethod = {};

    // Initialize with common types
    final types = ['debit_card', 'credit_card', 'upi', 'cash', 'net_banking'];
    for (var type in types) {
      groupedByType[type] = [];
      totalByType[type] = 0.0;
      countByType[type] = 0;
    }

    for (var transaction in filtered) {
      if (transaction.paymentMethodId != null) {
        final method = _paymentMethods.firstWhere(
          (m) => m.id == transaction.paymentMethodId,
          orElse: () => PaymentMethod(id: '', name: '', type: 'cash'),
        );

        if (method.id.isNotEmpty) {
          final type = method.type;
          groupedByType[type] = groupedByType[type] ?? [];
          groupedByType[type]!.add(transaction);
          totalByType[type] = (totalByType[type] ?? 0) + transaction.amount;
          countByType[type] = (countByType[type] ?? 0) + 1;

          if (type == 'upi') {
            final methodKey = method.id;
            final methodName = method.name.isNotEmpty
                ? method.name
                : transaction.upiId ?? 'UPI';
            upiBreakdown[methodKey] =
                (upiBreakdown[methodKey] ?? 0) + transaction.amount;
            upiCount[methodKey] = (upiCount[methodKey] ?? 0) + 1;
            upiNameByMethod[methodKey] = methodName;
            upiTransactionsByMethod
                .putIfAbsent(methodKey, () => [])
                .add(transaction);
          }
        }
      }
    }

    return {
      'groupedByType': groupedByType,
      'totalByType': totalByType,
      'countByType': countByType,
      'upiBreakdown': upiBreakdown,
      'upiCount': upiCount,
      'upiNameByMethod': upiNameByMethod,
      'upiTransactionsByMethod': upiTransactionsByMethod,
    };
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Payment Method Report')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final stats = _getPaymentMethodStats();
    final totalByType = stats['totalByType'] as Map<String, double>;
    final countByType = stats['countByType'] as Map<String, int>;
    final groupedByType =
        stats['groupedByType'] as Map<String, List<Transaction>>;
    final upiBreakdown = stats['upiBreakdown'] as Map<String, double>;
    final upiCount = stats['upiCount'] as Map<String, int>;
    final upiNameByMethod = stats['upiNameByMethod'] as Map<String, String>;
    final upiTransactionsByMethod =
        stats['upiTransactionsByMethod'] as Map<String, List<Transaction>>;

    // Calculate grand total
    final grandTotal = totalByType.values.fold<double>(
      0,
      (sum, amount) => sum + amount,
    );
    final grandCount = countByType.values.fold<int>(
      0,
      (sum, count) => sum + count,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Payment Method Report'), elevation: 0),
      body: Column(
        children: [
          // Month Selector
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: InkWell(
              onTap: () async {
                final date =
                    await _showMonthYearPicker(context, _selectedMonth);
                if (date != null) setState(() => _selectedMonth = date);
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.calendar_month,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 8),
                    Text(
                      DateFormat('MMMM yyyy').format(_selectedMonth),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.arrow_drop_down,
                        color: Theme.of(context).colorScheme.primary),
                  ],
                ),
              ),
            ),
          ),

          // Summary Card
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Card(
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(
                    colors: [Color(0xFF6366F1), Color(0xFF8B5CF6)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Total Transactions',
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${widget.currency}${grandTotal.toStringAsFixed(2)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$grandCount transactions',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Payment Method Breakdown
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildPaymentMethodCard(
                  'Debit Card',
                  Icons.credit_card,
                  const Color(0xFF3B82F6),
                  totalByType['debit_card'] ?? 0,
                  countByType['debit_card'] ?? 0,
                  grandTotal,
                  transactions: groupedByType['debit_card'],
                ),
                const SizedBox(height: 12),
                _buildPaymentMethodCard(
                  'Credit Card',
                  Icons.credit_card,
                  const Color(0xFF9C27B0),
                  totalByType['credit_card'] ?? 0,
                  countByType['credit_card'] ?? 0,
                  grandTotal,
                  transactions: groupedByType['credit_card'],
                ),
                const SizedBox(height: 12),
                _buildPaymentMethodCard(
                  'UPI',
                  Icons.phone_android,
                  const Color(0xFF10B981),
                  totalByType['upi'] ?? 0,
                  countByType['upi'] ?? 0,
                  grandTotal,
                  upiBreakdown: upiBreakdown,
                  upiCount: upiCount,
                  upiNameByMethod: upiNameByMethod,
                  upiTransactionsByMethod: upiTransactionsByMethod,
                ),
                const SizedBox(height: 12),
                _buildPaymentMethodCard(
                  'Cash',
                  Icons.money,
                  const Color(0xFFFF9800),
                  totalByType['cash'] ?? 0,
                  countByType['cash'] ?? 0,
                  grandTotal,
                  transactions: groupedByType['cash'],
                ),
                const SizedBox(height: 12),
                _buildPaymentMethodCard(
                  'Net Banking',
                  Icons.account_balance,
                  const Color(0xFF06B6D4),
                  totalByType['net_banking'] ?? 0,
                  countByType['net_banking'] ?? 0,
                  grandTotal,
                  transactions: groupedByType['net_banking'],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPaymentMethodCard(
    String title,
    IconData icon,
    Color color,
    double amount,
    int count,
    double grandTotal, {
    List<Transaction>? transactions,
    Map<String, double>? upiBreakdown,
    Map<String, int>? upiCount,
    Map<String, String>? upiNameByMethod,
    Map<String, List<Transaction>>? upiTransactionsByMethod,
  }) {
    final hasUpiBreakdown = upiBreakdown != null && upiBreakdown.isNotEmpty;
    final hasTransactions = transactions != null && transactions.isNotEmpty;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: color.withOpacity(0.3), width: 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: hasUpiBreakdown
            ? () {
                _showUpiBreakdownDialog(
                  upiBreakdown!,
                  upiCount!,
                  upiNameByMethod!,
                  upiTransactionsByMethod!,
                );
              }
            : hasTransactions
            ? () {
                _showTransactionsDialog(title, transactions!);
              }
            : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: color, size: 24),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (hasUpiBreakdown || hasTransactions) ...[
                              const SizedBox(width: 8),
                              Icon(
                                Icons.arrow_forward_ios,
                                size: 14,
                                color: Colors.grey[600],
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$count transactions',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${widget.currency}${amount.toStringAsFixed(2)}',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                      if (amount > 0 && grandTotal > 0)
                        Text(
                          '${((amount / grandTotal) * 100).toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[600],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showTransactionsDialog(String title, List<Transaction> transactions) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$title Transactions'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: transactions.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final transaction = transactions[index];
              return ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 8,
                  horizontal: 0,
                ),
                title: Text(transaction.description),
                subtitle: Text(
                  '${DateFormat('d MMM yyyy').format(transaction.date)} • ${transaction.category}',
                ),
                trailing: Text(
                  '${widget.currency}${transaction.amount.toStringAsFixed(2)}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  void _showUpiBreakdownDialog(
    Map<String, double> upiBreakdown,
    Map<String, int> upiCount,
    Map<String, String> upiNameByMethod,
    Map<String, List<Transaction>> upiTransactionsByMethod,
  ) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('UPI Breakdown'),
        content: SizedBox(
          width: double.maxFinite,
          child: upiBreakdown.isEmpty
              ? const Text('No UPI transactions this month')
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: upiBreakdown.length,
                  itemBuilder: (context, index) {
                    final methodKey = upiBreakdown.keys.elementAt(index);
                    final amount = upiBreakdown[methodKey]!;
                    final count = upiCount[methodKey] ?? 0;
                    final methodName = upiNameByMethod[methodKey] ?? 'UPI';

                    return ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFF10B981),
                        child: Icon(Icons.account_circle, color: Colors.white),
                      ),
                      title: Text(
                        methodName,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      subtitle: Text('$count transactions'),
                      trailing: Text(
                        '${widget.currency}${amount.toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      onTap: () {
                        final transactions =
                            upiTransactionsByMethod[methodKey] ?? [];
                        Navigator.pop(context);
                        _showTransactionsDialog(methodName, transactions);
                      },
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<DateTime?> _showMonthYearPicker(
    BuildContext context,
    DateTime initialDate,
  ) async {
    final date = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 10),
      initialDatePickerMode: DatePickerMode.year,
    );
    if (date == null) return null;
    return DateTime(date.year, date.month, 1);
  }
}
