import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/gradient_hero_card.dart';
import '../../widgets/period_navigator.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';

class PaymentMethodReportScreen extends StatefulWidget {
  final String currency;

  const PaymentMethodReportScreen({super.key, required this.currency});

  @override
  State<PaymentMethodReportScreen> createState() =>
      _PaymentMethodReportScreenState();
}

class _PaymentMethodReportScreenState extends State<PaymentMethodReportScreen>
    with PeriodPage {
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
      return period.contains(t.date) && t.type != 'transfer';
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
      appBar: AppBar(
        title: const Text('Payment Method Report'),
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: HeaderColors.gradientOf(context),
          ),
        ),
      ),
      body: Column(
        children: [
          PeriodNavigator(selected: period, onChanged: setPeriod),
          const SizedBox(height: 8),

          // Summary Card
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GradientHeroCard(
              label: 'TOTAL TRANSACTIONS',
              icon: Icons.receipt_long_outlined,
              amount: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  formatMoney(grandTotal, widget.currency),
                ),
              ),
              trailing: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$grandCount txns',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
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
                  const Color(0xFF16A34A),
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
        side: BorderSide(color: color.withValues(alpha: 0.3), width: 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: hasUpiBreakdown
            ? () {
                _showUpiBreakdownDialog(
                  upiBreakdown,
                  upiCount!,
                  upiNameByMethod!,
                  upiTransactionsByMethod!,
                );
              }
            : hasTransactions
            ? () {
                _showTransactionsDialog(title, transactions);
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
                      color: color.withValues(alpha: 0.1),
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
                            Flexible(
                              child: Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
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
                          '$count transaction${count == 1 ? '' : 's'}',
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
                        formatMoney(amount, widget.currency),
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
    showAppBottomSheet<void>(
      context,
      title: '$title Transactions',
      subtitle: '${transactions.length} transaction${transactions.length == 1 ? '' : 's'}',
      builder: (_) => ListView.separated(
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
              '${DateFormat('d MMM yyyy').format(transaction.date)} • ${transaction.labels.join(' · ')}',
            ),
            trailing: Text(
              formatMoney(transaction.amount, widget.currency),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          );
        },
      ),
    );
  }

  void _showUpiBreakdownDialog(
    Map<String, double> upiBreakdown,
    Map<String, int> upiCount,
    Map<String, String> upiNameByMethod,
    Map<String, List<Transaction>> upiTransactionsByMethod,
  ) {
    showAppBottomSheet<void>(
      context,
      title: 'UPI Breakdown',
      builder: (_) => upiBreakdown.isEmpty
          ? Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Text('No UPI transactions ${period.inWords}'),
            )
          : ListView.builder(
              shrinkWrap: true,
              itemCount: upiBreakdown.length,
              itemBuilder: (context, index) {
                final methodKey = upiBreakdown.keys.elementAt(index);
                final amount = upiBreakdown[methodKey]!;
                final count = upiCount[methodKey] ?? 0;
                final methodName = upiNameByMethod[methodKey] ?? 'UPI';

                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.secondary,
                    child: const Icon(Icons.account_circle, color: Colors.white),
                  ),
                  title: Text(
                    methodName,
                    style: const TextStyle(fontWeight: FontWeight.w500),
                  ),
                  subtitle: Text('$count transaction${count == 1 ? '' : 's'}'),
                  trailing: Text(
                    formatMoney(amount, widget.currency),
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
    );
  }
}
