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
import '../../utils/recently_deleted.dart';
import '../../utils/spending.dart';
import '../transactions/transaction_days.dart';
import '../transactions/transaction_details.dart';
import '../transactions/transaction_group_screen.dart';

/// What was paid with each UPI app, and the transactions themselves. A UPI app
/// has no balance or income of its own: those are its bank account's.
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

class _UpiReportsScreenState extends State<UpiReportsScreen>
    with PeriodPage, ReloadsRestored {
  @override
  void reloadRestored() => _loadTransactions();

  @override
  PeriodArea get periodArea => PeriodArea.dashboard;

  TransactionFilter _filter = const TransactionFilter();
  // Kept here rather than read from the widget: this is a pushed route, so
  // the list it was opened with never refreshes on its own.
  late List<Transaction> _transactions = widget.transactions;
  late List<Category> _categories = widget.categories;
  List<Account> _accounts = [];
  List<CreditCard> _cards = [];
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
    final (methods, categories, accounts, cards) = await (
      DataManager.getPaymentMethods(),
      DataManager.getCategories(),
      DataManager.getAccounts(),
      DataManager.getCreditCards(),
    ).wait;
    if (!mounted) return;
    setState(() {
      // Firestore reads come back empty when they fail; keep what was shown.
      if (methods.isNotEmpty) _paymentMethods = methods;
      if (categories.isNotEmpty) _categories = categories;
      if (accounts.isNotEmpty) _accounts = accounts;
      if (cards.isNotEmpty) _cards = cards;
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
          spentOnly: true,
          onChanged: widget.onChanged,
        ),
      ),
    );
    await _loadTransactions();
  }

  Future<void> _loadTransactions() async {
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

    final shown = unfiltered.where(_filter.matches).toList();
    final byApp = [
      for (final m in upiPaymentMethods)
        if (shown.where((t) => t.paymentMethodId == m.id).toList() case final of
            when of.isNotEmpty)
          (method: m, transactions: of, paid: totalOf(of, 'expense')),
    ]..sort((a, b) => b.paid.compareTo(a.paid));
    final (totalLabel, total) = spentTotal(shown, filtered: _filter.isActive);
    final days = transactionsByDay(shown);
    final sources = MoneySources(
      accounts: _accounts,
      cards: _cards,
      loans: const [],
      methods: _paymentMethods,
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
            currency: widget.currency,
            filter: _filter,
            onChanged: (f) => setState(() => _filter = f),
          ),
          Expanded(
            child: CustomScrollView(
              slivers: [
                if (byApp.isEmpty) ...[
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
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                    sliver: SliverList.list(
                      children: [
                        GlassCard(
                          label: totalLabel == 'Spent'
                              ? 'Paid by UPI'
                              : totalLabel,
                          count:
                              '${shown.length} txn${shown.length == 1 ? '' : 's'} · '
                              '${byApp.length} app${byApp.length == 1 ? '' : 's'}',
                          amount: formatMoney(total, widget.currency),
                        ),
                        const SizedBox(height: 20),
                        const ListTitle('By app'),
                        SoftPanel(
                          child: Column(
                            children: [
                              for (final app in byApp)
                                _appRow(
                                  app.method,
                                  app.transactions,
                                  app.paid,
                                  totalOf(shown, 'expense'),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        const ListTitle('Transactions'),
                      ],
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      0,
                      16,
                      16 + MediaQuery.paddingOf(context).bottom,
                    ),
                    sliver: SliverList.builder(
                      itemCount: days.length,
                      itemBuilder: (_, i) => TransactionDay(
                        transactions: days[i],
                        categories: _categories,
                        sources: sources,
                        currency: widget.currency,
                        spentOnly: true,
                        onChanged: () {
                          widget.onChanged?.call();
                          _loadTransactions();
                        },
                      ),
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

  Widget _appRow(
    PaymentMethod app,
    List<Transaction> of,
    double paid,
    double total,
  ) {
    final brand = Brands.ofMethod(app, accounts: _accounts);
    final upiId = app.upiId ?? '';
    // Each app pays from an account, which has the balance.
    final account = _accounts
        .where((a) => a.id == app.linkedAccountId)
        .firstOrNull;
    return SoftRow(
      logo: BrandLogo(
        brand,
        icon: Icons.qr_code,
        color: const Color(0xFF4CAF50),
        size: 42,
      ),
      title: app.name,
      caption: [
        if (account != null) account.name else if (upiId.isNotEmpty) upiId,
        paymentsIn(of),
      ].join(' · '),
      progress: total > 0 ? paid / total : null,
      amount: AmountAndNote(
        formatMoney(paid, widget.currency, decimals: 0),
        note: total > 0 && paid > 0
            ? '${percent(paid / total)} of spending'
            : null,
      ),
      onTap: () =>
          _open(app.name, (t) => t.paymentMethodId == app.id, brand: brand),
    );
  }
}
