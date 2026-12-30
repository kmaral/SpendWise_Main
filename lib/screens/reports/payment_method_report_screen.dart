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
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../utils/recently_deleted.dart';
import '../../utils/spending.dart';
import '../../utils/transaction_filter.dart';
import '../transactions/transaction_group_screen.dart';

class PaymentMethodReportScreen extends StatefulWidget {
  final String currency;

  /// Called after a transaction opened from here may have changed.
  final VoidCallback? onChanged;

  const PaymentMethodReportScreen({
    super.key,
    required this.currency,
    this.onChanged,
  });

  @override
  State<PaymentMethodReportScreen> createState() =>
      _PaymentMethodReportScreenState();
}

class _PaymentMethodReportScreenState extends State<PaymentMethodReportScreen>
    with PeriodPage, ReloadsRestored {
  @override
  void reloadRestored() => _loadData();

  @override
  PeriodArea get periodArea => PeriodArea.dashboard;

  TransactionFilter _filter = const TransactionFilter();
  List<Transaction> _transactions = [];
  List<PaymentMethod> _paymentMethods = [];
  List<Category> _categories = [];
  List<Account> _accounts = [];
  List<CreditCard> _cards = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final (transactions, methods, categories, accounts, cards) = await (
      DataManager.getTransactions(),
      DataManager.getPaymentMethods(),
      DataManager.getCategories(),
      DataManager.getAccounts(),
      DataManager.getCreditCards(),
    ).wait;
    if (mounted) {
      setState(() {
        // Firestore reads come back empty when they fail; keep what was shown.
        if (transactions.isNotEmpty || _transactions.length < 2) {
          _transactions = transactions;
        }
        _categories = categories;
        _paymentMethods = methods;
        _accounts = accounts;
        _cards = cards;
        _isLoading = false;
      });
    }
  }

  /// What [t] was paid with: a payment method, or a credit card it was put on
  /// without choosing one. Null for anything else.
  String? _paidWith(Transaction t) {
    if (t.type == 'transfer') return null;
    if (_paymentMethods.any((m) => m.id == t.paymentMethodId)) {
      return t.paymentMethodId;
    }
    return _cards.any((c) => 'card_${c.id}' == t.accountId)
        ? t.accountId
        : null;
  }

  /// Everything this page counts, before the filter.
  List<Transaction> get _unfiltered => _transactions
      .where((t) => period.contains(t.date) && _paidWith(t) != null)
      .toList();

  /// What was paid with each method and card, by kind, the most first.
  Map<String, List<_Paid>> _byType() {
    final byKey = <String, List<Transaction>>{};
    for (final t in _unfiltered.where(_filter.matches)) {
      byKey.putIfAbsent(_paidWith(t)!, () => []).add(t);
    }
    final paid = [
      for (final m in _paymentMethods)
        if (byKey[m.id] case final of?)
          _Paid(
            key: m.id,
            name: m.name.isEmpty ? m.displayInfo : m.name,
            type: m.type,
            brand: Brands.ofMethod(m, accounts: _accounts, cards: _cards),
            transactions: of,
          ),
      for (final c in _cards)
        if (byKey['card_${c.id}'] case final of?)
          _Paid(
            key: 'card_${c.id}',
            name: c.name,
            type: 'credit_card',
            brand: Brands.ofCard(c),
            transactions: of,
          ),
    ]..sort((a, b) => b.amount.compareTo(a.amount));
    return {
      for (final type in {..._kinds.keys, for (final p in paid) p.type})
        if (paid.where((p) => p.type == type).toList() case final of
            when of.isNotEmpty)
          type: of,
    };
  }

  static const _kinds = {
    'upi': ('UPI', Icons.qr_code, Color(0xFF338CED)),
    'credit_card': ('Credit Card', Icons.credit_card, Color(0xFFE76624)),
    'debit_card': ('Debit Card', Icons.credit_card, Color(0xFF00A888)),
    'cash': ('Cash', Icons.money, Color(0xFFD28E05)),
    'net_banking': ('Net Banking', Icons.account_balance, Color(0xFFE24D8B)),
  };

  static (String, IconData, Color) _kindOf(String type) =>
      _kinds[type] ??
      (type.replaceAll('_', ' '), Icons.payment, const Color(0xFFA5A1B8));

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: const LogoTitle('Payment Method Report')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final byType = _byType();
    final all = byType.values.expand((of) => of);
    final grandTotal = all.fold(0.0, (sum, p) => sum + p.amount);
    final grandCount = all.fold(0, (sum, p) => sum + p.transactions.length);

    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Payment Method Report'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      body: Column(
        children: [
          PeriodNavigator(
            selected: period,
            onChanged: setPeriod,
            trailing: TransactionFilterButton(
              currency: widget.currency,
              filter: _filter,
              transactions: _unfiltered,
              onChanged: (f) => setState(() => _filter = f),
            ),
          ),
          ActiveFilterChips(
            currency: widget.currency,
            filter: _filter,
            onChanged: (f) => setState(() => _filter = f),
          ),
          // Payment Method Breakdown
          Expanded(
            child: byType.isEmpty
                ? Center(
                    child: EmptyState(
                      icon: Icons.payment_outlined,
                      title: _filter.isActive
                          ? 'Nothing matches this filter'
                          : 'No payments ${period.inWords}',
                      subtitle: _filter.isActive
                          ? null
                          : 'Transactions with a payment method or a credit '
                                'card are counted here',
                    ),
                  )
                : ListView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      8,
                      16,
                      16 + MediaQuery.paddingOf(context).bottom,
                    ),
                    children: [
                      GlassCard(
                        label: 'Total paid',
                        count: '$grandCount txn${grandCount == 1 ? '' : 's'}',
                        amount: formatMoney(grandTotal, widget.currency),
                        parts: [
                          if (grandTotal > 0)
                            for (final MapEntry(key: type, value: of)
                                in byType.entries)
                              (
                                label: _kindOf(type).$1,
                                share:
                                    of.fold(0.0, (s, p) => s + p.amount) /
                                    grandTotal,
                                color: _kindOf(type).$3,
                              ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      for (final MapEntry(key: type, value: of)
                          in byType.entries)
                        _buildType(type, of, grandTotal),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// One kind of payment, and below it each app or card of that kind.
  Widget _buildType(String type, List<_Paid> of, double grandTotal) {
    final (title, icon, color) = _kindOf(type);
    final amount = of.fold(0.0, (sum, p) => sum + p.amount);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SoftPanel(
          margin: const EdgeInsets.only(bottom: 12),
          child: Column(
            children: [
              SoftRow(
                logo: BrandLogo(null, icon: icon, color: color, size: 42),
                title: title,
                caption: paymentsIn(of.expand((p) => p.transactions)),
                amount: AmountAndNote(
                  formatMoney(amount, widget.currency),
                  note: grandTotal > 0
                      ? '${(amount / grandTotal * 100).toStringAsFixed(1)}%'
                      : null,
                ),
                onTap: () => _openTransactions(title, icon, of),
              ),
              for (final p in of)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: SoftRow(
                    logo: BrandLogo(
                      p.brand,
                      icon: icon,
                      color: color,
                      size: 34,
                    ),
                    title: p.name,
                    caption: paymentsIn(p.transactions),
                    amount: Text(
                      formatMoney(p.amount, widget.currency),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    onTap: () =>
                        _openTransactions(p.name, icon, [p], brand: p.brand),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Lists what was paid in this period with [paid].
  Future<void> _openTransactions(
    String title,
    IconData icon,
    List<_Paid> paid, {
    String? brand,
  }) async {
    final (shownPeriod, filter) = (period, _filter);
    final keys = {for (final p in paid) p.key};
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TransactionGroupScreen(
          title: title,
          periodLabel: shownPeriod.label,
          transactions: _transactions,
          belongs: (t) =>
              keys.contains(_paidWith(t)) &&
              shownPeriod.contains(t.date) &&
              filter.matches(t),
          categories: _categories,
          currency: widget.currency,
          icon: icon,
          brand: brand,
          spentOnly: true,
          onChanged: widget.onChanged,
        ),
      ),
    );
    await _loadData();
  }
}

/// What was paid with one payment method or credit card.
class _Paid {
  /// The payment method's id, or a transaction's account id for a card.
  final String key;
  final String name;
  final String type;
  final String? brand;
  final List<Transaction> transactions;

  /// Without money that came in: that belongs to the account.
  final double amount;

  _Paid({
    required this.key,
    required this.name,
    required this.type,
    required this.brand,
    required this.transactions,
  }) : amount = totalOf(transactions, 'expense');
}
