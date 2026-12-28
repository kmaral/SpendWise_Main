import 'dart:async';
import 'package:flutter/material.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/glass_card.dart';
import '../../widgets/soft_panel.dart';
import '../../widgets/period_navigator.dart';
import '../../theme/app_customization.dart';
import '../../widgets/transaction_filter_bar.dart';
import '../../utils/period.dart';
import '../../utils/transaction_filter.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../transactions/transaction_group_screen.dart';

class UpiReportsScreen extends StatefulWidget {
  final List<Transaction> transactions;
  final String currency;

  /// Shown until the latest have loaded.
  final List<PaymentMethod> paymentMethods;
  final List<Category> categories;

  /// What to show first. Null shows the present one.
  final Period? period;

  /// Called after a transaction opened from here may have changed.
  final VoidCallback? onChanged;

  const UpiReportsScreen({
    super.key,
    required this.transactions,
    required this.currency,
    this.paymentMethods = const [],
    this.categories = const [],
    this.period,
    this.onChanged,
  });

  @override
  State<UpiReportsScreen> createState() => _UpiReportsScreenState();
}

class _UpiReportsScreenState extends State<UpiReportsScreen> with PeriodPage {
  @override
  PeriodArea get periodArea => PeriodArea.dashboard;

  TransactionFilter _filter = const TransactionFilter();
  // Kept here rather than read from the widget: this is a pushed route, so
  // the list it was opened with never refreshes on its own.
  late List<Transaction> _transactions = widget.transactions;
  late List<Category> _categories = widget.categories;
  List<Account> _accounts = [];
  late List<PaymentMethod> _paymentMethods = widget.paymentMethods;
  StreamSubscription<List<PaymentMethod>>? _paymentMethodsSubscription;

  @override
  void initState() {
    super.initState();
    if (widget.period case final shown?) period = shown;
    _loadData();
    _setupRealtimeListeners();
  }

  @override
  void dispose() {
    _paymentMethodsSubscription?.cancel();
    super.dispose();
  }

  void _setupRealtimeListeners() {
    final methodsStream = DataManager.watchPaymentMethods();
    if (methodsStream != null) {
      _paymentMethodsSubscription = methodsStream.listen((methods) {
        if (mounted) setState(() => _paymentMethods = methods);
      });
    }
  }

  Future<void> _loadData() async {
    final (methods, categories, accounts) = await (
      DataManager.getPaymentMethods(),
      DataManager.getCategories(),
      DataManager.getAccounts(),
    ).wait;
    if (!mounted) return;
    setState(() {
      // Firestore reads come back empty when they fail; keep what was shown.
      if (methods.isNotEmpty) _paymentMethods = methods;
      if (categories.isNotEmpty) _categories = categories;
      if (accounts.isNotEmpty) _accounts = accounts;
    });
  }

  /// Lists the UPI transactions of this period that [belongs] picks.
  Future<void> _open(
    String title,
    bool Function(Transaction) belongs, {
    String? brand,
  }) async {
    final (shownPeriod, filter) = (period, _filter);
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TransactionGroupScreen(
          title: title,
          periodLabel: shownPeriod.label,
          transactions: _transactions,
          belongs: (t) =>
              belongs(t) && shownPeriod.contains(t.date) && filter.matches(t),
          categories: _categories,
          currency: widget.currency,
          icon: Icons.qr_code,
          brand: brand,
          onChanged: widget.onChanged,
        ),
      ),
    );
    final latest = await DataManager.getTransactions();
    // Firestore reads come back empty when they fail; keep what was shown.
    if (!mounted || (latest.isEmpty && _transactions.length > 1)) return;
    setState(() => _transactions = latest);
  }

  @override
  Widget build(BuildContext context) {
    final upiPaymentMethods = _paymentMethods
        .where((m) => m.type == 'upi')
        .toList();

    final unfiltered = _transactions
        .where(
          (t) =>
              period.contains(t.date) &&
              t.paymentMethodId != null &&
              upiPaymentMethods.any((m) => m.id == t.paymentMethodId),
        )
        .toList();

    final monthTransAll = unfiltered.where(_filter.matches).toList();

    final paymentMethodData = <String, Map<String, dynamic>>{};
    for (var method in upiPaymentMethods) {
      final methodTrans = monthTransAll
          .where((t) => t.paymentMethodId == method.id)
          .toList();
      if (methodTrans.isNotEmpty) {
        final income = methodTrans
            .where((t) => t.type == 'income')
            .fold(0.0, (s, t) => s + t.amount);
        final expense = methodTrans
            .where((t) => t.type == 'expense')
            .fold(0.0, (s, t) => s + t.amount);
        paymentMethodData[method.id] = {
          'name': method.name,
          'brand': Brands.ofMethod(method, accounts: _accounts),
          'upiId': method.upiId,
          'income': income,
          'expense': expense,
          'count': methodTrans.length,
          'net': income - expense,
        };
      }
    }

    final totalIncome = paymentMethodData.values.fold(
      0.0,
      (s, e) => s + (e['income'] as double),
    );
    final totalExpense = paymentMethodData.values.fold(
      0.0,
      (s, e) => s + (e['expense'] as double),
    );
    final totalCount = paymentMethodData.values.fold(
      0,
      (s, e) => s + (e['count'] as int),
    );

    final methodIds = {for (final m in upiPaymentMethods) m.id};
    void openAll(String title, String type) => _open(
      title,
      (t) => t.type == type && methodIds.contains(t.paymentMethodId),
    );

    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('UPI Reports'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        centerTitle: false,
      ),
      body: Column(
        children: [
          PeriodNavigator(
            selected: period,
            onChanged: setPeriod,
            trailing: TransactionFilterButton(
              currency: widget.currency,
              filter: _filter,
              transactions: unfiltered,
              onChanged: (f) => setState(() => _filter = f),
            ),
          ),
          ActiveFilterChips(
            filter: _filter,
            onChanged: (f) => setState(() => _filter = f),
          ),
          Expanded(
            child: CustomScrollView(
              slivers: [
                if (paymentMethodData.isEmpty) ...[
                  SliverFillRemaining(
                    child: Center(
                      child: EmptyState(
                        icon: Icons.qr_code_scanner,
                        title: _filter.isActive
                            ? 'Nothing matches this filter'
                            : 'No UPI transactions ${period.inWords}',
                      ),
                    ),
                  ),
                ] else ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    sliver: SliverList.list(
                      children: [
                        GlassCard(
                          label: 'UPI summary',
                          count:
                              '$totalCount txn${totalCount == 1 ? '' : 's'} · '
                              '${paymentMethodData.length} app${paymentMethodData.length == 1 ? '' : 's'}',
                          amount: formatMoney(
                            totalIncome - totalExpense,
                            widget.currency,
                          ),
                          stats: [
                            (
                              'Income',
                              formatMoney(
                                totalIncome,
                                widget.currency,
                                decimals: 0,
                              ),
                              AppColors.incomeDark,
                            ),
                            (
                              'Expense',
                              formatMoney(
                                totalExpense,
                                widget.currency,
                                decimals: 0,
                              ),
                              AppColors.expenseDark,
                            ),
                          ],
                          onStat: (i) => i == 0
                              ? openAll('UPI Income', 'income')
                              : openAll('UPI Expense', 'expense'),
                        ),
                        const SizedBox(height: 20),
                        const ListTitle('By app'),
                        SoftPanel(
                          child: Column(
                            children: [
                              for (final MapEntry(key: id, value: data)
                                  in paymentMethodData.entries.toList()..sort(
                                    (a, b) => _moved(
                                      b.value,
                                    ).compareTo(_moved(a.value)),
                                  ))
                                _appRow(id, data, totalExpense),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// What went out and came in, for the biggest app first.
  static double _moved(Map<String, dynamic> data) =>
      (data['expense'] as double) + (data['income'] as double);

  Widget _appRow(String id, Map<String, dynamic> data, double totalExpense) {
    final name = data['name'] as String, brand = data['brand'] as String?;
    final income = data['income'] as double;
    final expense = data['expense'] as double;
    final count = data['count'] as int;
    String money(double v) => formatMoney(v, widget.currency, decimals: 0);
    final upiId = data['upiId'] as String? ?? '';
    return SoftRow(
      logo: BrandLogo(
        brand,
        icon: Icons.qr_code,
        color: const Color(0xFF4CAF50),
        size: 42,
      ),
      title: name,
      caption: [
        if (upiId.isNotEmpty) upiId,
        '$count txn${count == 1 ? '' : 's'}',
        if (income > 0) ...['in ${money(income)}', 'out ${money(expense)}'],
      ].join(' · '),
      progress: totalExpense > 0 ? expense / totalExpense : null,
      amount: AmountAndNote(
        money(data['net'] as double),
        amountColor: income > expense ? AppColors.income(context) : null,
        note: totalExpense > 0 && expense > 0
            ? '${percent(expense / totalExpense)} of spending'
            : null,
      ),
      onTap: () => _open(name, (t) => t.paymentMethodId == id, brand: brand),
    );
  }
}
