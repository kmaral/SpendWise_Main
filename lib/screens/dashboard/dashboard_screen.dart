import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../widgets/online_store.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/gradient_hero_card.dart';
import '../../widgets/period_navigator.dart';
import '../../theme/app_customization.dart';
import 'net_worth_screen.dart';
import '../../utils/budget.dart';
import '../../utils/money_format.dart';
import '../../utils/online_orders.dart';
import '../../utils/period.dart';
import '../../utils/uncategorized.dart';
import '../cards/cards_screens.dart';
import '../budget/budget_screen.dart';
import '../categories/uncategorized_screen.dart';
import '../investments/investment_groups.dart';
import '../investments/investments_screen.dart';
import '../loans/loans_screens.dart';
import '../online/online_orders_screen.dart';
import '../transactions/transaction_group_screen.dart';
import '../upi/upi_reports_screen.dart';

// ─── Widget config ────────────────────────────────────────────────────────────

class _WCfg {
  final String id;
  final String title;
  final IconData icon;
  bool visible;

  _WCfg(this.id, this.title, this.icon, {this.visible = true});

  _WCfg copy() => _WCfg(id, title, icon, visible: visible);
  Map<String, dynamic> toJson() => {'id': id, 'visible': visible};
}

/// What a new dashboard shows, in this order. The rest wait in Customize until
/// someone adds them.
List<_WCfg> _defaultCfg() => [
  _WCfg('monthly_summary', 'Income & Expense', Icons.calendar_today_outlined),
  _WCfg('online_orders', 'Online Orders', Icons.shopping_bag_outlined),
  _WCfg('upi_breakdown', 'UPI', Icons.qr_code_scanner),
  _WCfg(
    'spending_by_category',
    'Spending & Budget',
    Icons.pie_chart_rounded,
    visible: false,
  ),
  _WCfg(
    'account_balance',
    'Account Balance & Net Worth',
    Icons.account_balance_wallet,
    visible: false,
  ),
  _WCfg(
    'assets_liabilities',
    'Assets & Liabilities',
    Icons.savings,
    visible: false,
  ),
  _WCfg(
    'loans_cards',
    'Loans & Credit Cards',
    Icons.credit_card,
    visible: false,
  ),
  _WCfg('investments', 'Investments', Icons.show_chart, visible: false),
];

const _kDashPrefs = 'dashboard_widget_order';

/// "1 order", "2 orders".
String _counted(int n, String what) => '$n $what${n == 1 ? '' : 's'}';

/// Sections that are now part of another one, for layouts saved with them.
const _mergedInto = {
  'upi_summary': 'upi_breakdown',
  'budget_overview': 'spending_by_category',
};

// ─── DashboardScreen ──────────────────────────────────────────────────────────

class DashboardScreen extends StatefulWidget {
  final List<Transaction> transactions;
  final List<Category> categories;
  final List<PaymentMethod> paymentMethods;
  final List<CreditCard> creditCards;
  final List<Loan> loans;
  final List<Account> accounts;
  final List<Investment> investments;
  final String currency;

  /// Called after a page opened from here may have changed transactions.
  final VoidCallback? onChanged;

  /// Shows the accounts tab.
  final VoidCallback? onOpenAccounts;

  /// Shows the category report of a period.
  final ValueChanged<Period>? onOpenCategories;

  const DashboardScreen({
    super.key,
    required this.transactions,
    required this.categories,
    required this.paymentMethods,
    required this.creditCards,
    required this.loans,
    required this.accounts,
    required this.investments,
    required this.currency,
    this.onChanged,
    this.onOpenAccounts,
    this.onOpenCategories,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> with PeriodPage {
  @override
  PeriodArea get periodArea => PeriodArea.dashboard;

  List<_WCfg> _widgets = _defaultCfg();

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_kDashPrefs);
    if (saved == null) return;

    final raw = jsonDecode(saved) as List;
    final defaults = _defaultCfg();
    final loaded = <_WCfg>[];

    for (final item in raw) {
      final visible = item['visible'] as bool? ?? true;
      final id = _mergedInto[item['id']] ?? item['id'];
      final section = defaults.where((d) => d.id == id).firstOrNull;
      if (section == null) continue;
      if (loaded.contains(section)) {
        section.visible |= visible;
        continue;
      }
      section.visible = visible;
      loaded.add(section);
    }
    for (final d in defaults) {
      if (!loaded.contains(d)) loaded.add(d);
    }

    if (mounted) setState(() => _widgets = loaded);
  }

  Future<void> _saveConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kDashPrefs,
      jsonEncode(_widgets.map((w) => w.toJson()).toList()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final monthTrans = widget.transactions
        .where((t) => period.contains(t.date))
        .toList();

    final income = monthTrans
        .where((t) => t.type == 'income')
        .fold(0.0, (sum, t) => sum + t.amount);
    final expense = monthTrans
        .where((t) => t.type == 'expense')
        .fold(0.0, (sum, t) => sum + t.amount);

    final activeCreditCards = widget.creditCards
        .where((c) => c.isActive)
        .toList();
    final totalCreditLimit = activeCreditCards.fold(
      0.0,
      (s, c) => s + c.creditLimit,
    );
    final totalCreditUsed = activeCreditCards.fold(
      0.0,
      (s, c) => s + c.outstandingAmount,
    );
    final activeLoans = widget.loans
        .where((l) => l.status == 'active')
        .toList();
    final totalLoanAmount = activeLoans.fold(
      0.0,
      (s, l) => s + l.remainingAmount,
    );
    final totalAccountBalance = widget.accounts.fold(
      0.0,
      (s, a) => s + a.balance,
    );
    final totalInvestmentValue = widget.investments.fold(
      0.0,
      (s, i) => s + i.currentValue,
    );
    final totalAssets = totalAccountBalance + totalInvestmentValue;
    final totalLiabilities = totalLoanAmount + totalCreditUsed;

    Widget widgetFor(String id) {
      switch (id) {
        case 'monthly_summary':
          return period.isShort
              ? _buildSpent(
                  expense,
                  monthTrans.where((t) => t.type == 'expense').length,
                )
              : _buildMonthlySummary(context, income, expense);
        case 'account_balance':
          return _buildAccountBalanceRow(
            context,
            totalAccountBalance,
            totalAssets,
            totalLiabilities,
          );
        case 'assets_liabilities':
          return _buildAssetsLiabilitiesRow(
            context,
            totalAssets,
            totalLiabilities,
          );
        case 'loans_cards':
          return _buildLoansCardsRow(
            context,
            totalLoanAmount,
            activeLoans,
            totalCreditUsed,
            activeCreditCards,
            totalCreditLimit,
          );
        case 'spending_by_category':
          return _buildSpending(context, expense);
        case 'online_orders':
          return _buildOnlineOrders(context);
        case 'investments':
          return _buildInvestments(context);
        case 'upi_breakdown':
          return _buildUpi(context);
        default:
          return const SizedBox.shrink();
      }
    }

    final visible = _widgets.where((w) => w.visible).toList();

    // The period navigator sits outside the scroll view so it stays reachable
    // while looking at period-based widgets further down the page.
    return Column(
      children: [
        PeriodNavigator(
          selected: period,
          onChanged: setPeriod,
          trailing: IconButton(
            tooltip: 'Customize dashboard',
            onPressed: () => _openCustomize(context),
            color: Theme.of(context).colorScheme.primary,
            icon: const Icon(Icons.dashboard_customize_outlined, size: 22),
          ),
        ),
        Expanded(
          child: RepaintBoundary(
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  // Room for the Add button below the last section.
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => Padding(
                        padding: EdgeInsets.only(
                          bottom: i < visible.length - 1 ? 12 : 0,
                        ),
                        child: widgetFor(visible[i].id),
                      ),
                      childCount: visible.length,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _openCustomize(BuildContext context) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _CustomizeScreen(
          widgets: _widgets,
          onSave: (updated) {
            setState(() => _widgets = updated);
            _saveConfig();
          },
        ),
      ),
    );
  }

  // ── what a tap opens ────────────────────────────────────────────────────────

  Future<void> _open(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
    widget.onChanged?.call();
  }

  /// The transactions behind a number: those of [during], or of all time,
  /// that [belongs] picks.
  void _openTransactions(
    String title,
    bool Function(Transaction) belongs, {
    Period? during,
    IconData icon = Icons.receipt_long,
    Color? color,
    String? brand,
    Widget? logo,
  }) => _open(
    TransactionGroupScreen(
      title: title,
      periodLabel: during?.label ?? 'All time',
      transactions: widget.transactions,
      belongs: (t) => (during?.contains(t.date) ?? true) && belongs(t),
      categories: widget.categories,
      currency: widget.currency,
      icon: icon,
      color: color,
      brand: brand,
      logo: logo,
      onChanged: widget.onChanged,
    ),
  );

  void _openNetWorth() => _open(
    NetWorthScreen(
      accounts: widget.accounts,
      investments: widget.investments,
      loans: widget.loans,
      creditCards: widget.creditCards,
      currency: widget.currency,
      onChanged: widget.onChanged,
    ),
  );

  // ── widget builders ─────────────────────────────────────────────────────────

  /// The first card for a day or a week, where only the spending matters.
  Widget _buildSpent(double expense, int count) => GestureDetector(
    onTap: () => _openTransactions(
      'Expenses',
      (t) => t.type == 'expense',
      during: period,
      icon: Icons.arrow_upward_rounded,
    ),
    child: GradientHeroCard(
      label: 'Spent',
      padding: const EdgeInsets.all(20),
      glow: false,
      trailing: Icon(
        Icons.chevron_right,
        size: 20,
        color: Colors.white.withValues(alpha: 0.85),
      ),
      amount: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(formatMoney(expense, widget.currency, decimals: 0)),
      ),
      footer: [
        Expanded(
          child: Text(
            count == 0
                ? 'No expenses ${period.inWords}'
                : _counted(count, 'expense'),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildMonthlySummary(
    BuildContext context,
    double income,
    double expense,
  ) {
    final balance = income - expense;
    Widget stat(IconData icon, String label, double amount, String type) =>
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openTransactions(
              label,
              (t) => t.type == type,
              during: period,
              icon: icon,
            ),
            child: _buildHeroStat(icon, label, amount),
          ),
        );
    final card = GradientHeroCard(
      label: 'Balance',
      padding: const EdgeInsets.all(20),
      glow: false,
      trailing: Icon(
        Icons.chevron_right,
        size: 20,
        color: Colors.white.withValues(alpha: 0.85),
      ),
      bottom: income > 0 ? _buildSpentOfIncome(expense / income) : null,
      amount: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          '${balance >= 0 ? '' : '-'}${formatMoney(balance.abs(), widget.currency, decimals: 0)}',
        ),
      ),
      footer: [
        stat(Icons.arrow_downward_rounded, 'Income', income, 'income'),
        const SizedBox(width: 16),
        stat(Icons.arrow_upward_rounded, 'Expense', expense, 'expense'),
      ],
    );
    return GestureDetector(
      onTap: () =>
          _openTransactions('Transactions', (_) => true, during: period),
      child: card,
    );
  }

  Widget _buildSpentOfIncome(double spent) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      LinearProgressIndicator(
        value: spent.clamp(0, 1),
        minHeight: 6,
        color: Colors.white,
        backgroundColor: Colors.white.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(6),
      ),
      const SizedBox(height: 6),
      Text(
        spent > 1
            ? 'You spent more than you earned'
            : '${(spent * 100).round()}% of your income spent',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Colors.white.withValues(alpha: 0.9),
        ),
      ),
    ],
  );

  Widget _buildHeroStat(IconData icon, String label, double amount) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 12, color: Colors.white.withValues(alpha: 0.8)),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.8),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            formatMoney(amount, widget.currency, decimals: 0),
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAccountBalanceRow(
    BuildContext context,
    double balance,
    double assets,
    double liabilities,
  ) {
    return _buildPairCard(
      context,
      _Figure(
        label: 'Account Balance',
        amount: formatMoney(balance, widget.currency, decimals: 0),
        icon: Icons.account_balance_wallet,
        color: Theme.of(context).colorScheme.primary,
        subtitle: _counted(widget.accounts.length, 'account'),
        onTap: widget.onOpenAccounts,
      ),
      _Figure(
        label: 'Net Worth',
        amount: formatMoney(assets - liabilities, widget.currency, decimals: 0),
        icon: Icons.trending_up,
        color: Theme.of(context).colorScheme.primary,
        amountColor: assets < liabilities ? AppColors.expense(context) : null,
        subtitle: 'Assets less liabilities',
        onTap: _openNetWorth,
      ),
    );
  }

  Widget _buildAssetsLiabilitiesRow(
    BuildContext context,
    double assets,
    double liabilities,
  ) {
    final green = AppColors.income(context), red = AppColors.expense(context);
    // Overdrawn accounts can make the assets negative.
    final own = (assets < 0 ? 0 : assets).round(), owe = liabilities.round();
    return _buildPairCard(
      context,
      _Figure(
        label: 'Total Assets',
        amount: formatMoney(assets, widget.currency, decimals: 0),
        icon: Icons.savings,
        color: green,
        subtitle: 'What you own',
        onTap: _openNetWorth,
      ),
      _Figure(
        label: 'Total Liabilities',
        amount: formatMoney(liabilities, widget.currency, decimals: 0),
        icon: Icons.request_page_outlined,
        color: red,
        subtitle: 'What you owe',
        onTap: _openNetWorth,
      ),
      bottom: own + owe <= 0
          ? null
          : Row(
              spacing: 2,
              children: [
                for (final (part, color) in [(own, green), (owe, red)])
                  if (part > 0)
                    Expanded(
                      flex: part,
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
              ],
            ),
    );
  }

  Widget _buildLoansCardsRow(
    BuildContext context,
    double loanAmount,
    List<Loan> activeLoans,
    double creditUsed,
    List<CreditCard> activeCards,
    double creditLimit,
  ) {
    return _buildPairCard(
      context,
      _Figure(
        label: 'Active Loans',
        amount: formatMoney(loanAmount, widget.currency, decimals: 0),
        icon: Icons.request_quote,
        color: AppColors.warning(context),
        subtitle: _counted(activeLoans.length, 'loan'),
        onTap: () => _open(
          LoansScreen(
            loans: widget.loans,
            currency: widget.currency,
            onChanged: () => widget.onChanged?.call(),
          ),
        ),
      ),
      _Figure(
        label: 'Credit Cards',
        amount: formatMoney(creditUsed, widget.currency, decimals: 0),
        icon: Icons.credit_card,
        color: AppColors.warning(context),
        subtitle: [
          _counted(activeCards.length, 'card'),
          if (creditLimit > 0)
            '${(creditUsed / creditLimit * 100).round()}% of limit',
        ].join(' • '),
        onTap: () => _open(
          CreditCardsScreen(
            cards: widget.creditCards,
            currency: widget.currency,
            onChanged: () => widget.onChanged?.call(),
          ),
        ),
      ),
    );
  }

  /// Two figures that belong together, side by side in one card.
  Widget _buildPairCard(
    BuildContext context,
    _Figure left,
    _Figure right, {
    Widget? bottom,
  }) => _card(
    context,
    Column(
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: left),
              VerticalDivider(
                width: 1,
                indent: 16,
                endIndent: 16,
                color: Theme.of(
                  context,
                ).colorScheme.outline.withValues(alpha: 0.2),
              ),
              Expanded(child: right),
            ],
          ),
        ),
        if (bottom != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: bottom,
          ),
      ],
    ),
  );

  Widget _card(BuildContext context, Widget child) => Card(
    margin: EdgeInsets.zero,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    child: child,
  );

  /// Where the money went, a line for each of the biggest categories. Those
  /// over their budget come first.
  Widget _buildSpending(BuildContext context, double expense) {
    // A day or week shows how its whole month is doing.
    final whole = period.budgetMonths == null
        ? period.withUnit(PeriodUnit.month)
        : period;
    // Tags don't count here: every expense belongs to one category.
    Map<String, double> spentIn(Period during) {
      final spent = <String, double>{};
      for (final t in widget.transactions) {
        if (t.type != 'expense' || !during.contains(t.date)) continue;
        final name = t.category.isEmpty ? kUncategorized : t.category;
        spent[name] = (spent[name] ?? 0) + t.amount;
      }
      return spent;
    }

    final spent = spentIn(period);
    final uses = <String, BudgetUse>{
      for (final c in widget.categories)
        if (!c.isIncome) c.name: ?budgetUse(c, period, widget.transactions),
    };
    bool isOver(String name) =>
        (uses[name]?.spent ?? 0) > (uses[name]?.limit ?? double.infinity);
    final names = {...spent.keys, ...uses.keys.where(isOver)}.toList()
      ..sort((a, b) {
        if (isOver(a) != isOver(b)) return isOver(a) ? -1 : 1;
        return (spent[b] ?? 0).compareTo(spent[a] ?? 0);
      });
    final over = names.where(isOver).length;
    String money(double v) => formatMoney(v, widget.currency, decimals: 0);

    _BriefLine line(String name) {
      final category = widget.categories.firstWhere(
        (c) => c.name == name,
        orElse: () => Category(
          id: '0',
          name: name,
          icon: 'Category',
          color: '#607D8B',
          iconCode: 0xe3af,
          colorValue: 0xFF607D8B,
        ),
      );
      final amount = spent[name] ?? 0, use = uses[name];
      final elsewhere = use != null && use.period != period;
      return _BriefLine(
        name: name,
        leading: CategoryLogo.small(category),
        color: category.colorData,
        text: use == null || elsewhere
            ? money(amount)
            : '${money(amount)} / ${money(use.limit)}',
        used: use == null ? null : use.spent / use.limit,
        note: elsewhere
            ? '${money(use.spent)} of ${money(use.limit)} in ${use.period.label}'
            : null,
        onTap: () => name == kUncategorized
            ? _open(UncategorizedScreen(currency: widget.currency))
            : _openTransactions(
                name,
                (t) => t.type == 'expense' && t.category == name,
                during: amount > 0 ? period : use?.period ?? period,
                logo: CategoryLogo(category),
                color: category.colorData,
              ),
      );
    }

    final limit = BudgetPlans.limit(whole);
    final inAll = whole == period
        ? expense
        : spentIn(whole).values.fold(0.0, (a, b) => a + b);
    return _buildBriefCard(
      context,
      title: 'Spending & Budget',
      icon: Icons.pie_chart_rounded,
      subtitle: [
        spent.isEmpty
            ? 'No expenses ${period.inWords}'
            : '${spent.length} ${spent.length == 1 ? 'category' : 'categories'}',
        if (over > 0) '$over over budget',
      ].join(' • '),
      amount: spent.isEmpty ? null : expense,
      onTap: () => widget.onOpenCategories?.call(period),
      lines: [
        if (limit != null)
          _BriefLine(
            name: 'Budget',
            icon: Icons.donut_large_outlined,
            color: Theme.of(context).colorScheme.primary,
            text: '${money(inAll)} / ${money(limit)}',
            used: inAll / limit,
            note: whole == period ? null : 'In ${whole.label}',
            onTap: () =>
                _open(BudgetScreen(currency: widget.currency, period: period)),
          ),
        for (final name in names.take(5)) line(name),
      ],
    );
  }

  Widget _buildOnlineOrders(BuildContext context) {
    final data = OnlineSpending.during(widget.transactions, period);
    return _buildBriefCard(
      context,
      title: 'Online Orders',
      icon: Icons.shopping_bag_outlined,
      subtitle: data.orders == 0
          ? 'No orders ${period.inWords}'
          : _counted(data.orders, 'order'),
      amount: data.orders == 0 ? null : data.spent,
      onTap: () => _open(
        OnlineOrdersScreen(
          currency: widget.currency,
          transactions: widget.transactions,
          categories: widget.categories,
          period: period,
        ),
      ),
      lines: [
        for (final s in data.stores.where((s) => s.orders > 0).take(3))
          _BriefLine(
            name: s.store.name,
            leading: StoreLogo.small(s.store),
            count: _counted(s.orders, 'order'),
            text: formatMoney(s.spent, widget.currency, decimals: 0),
            onTap: () => _openTransactions(
              s.store.name,
              (t) => t.type == 'expense' && OnlineStores.of(t) == s.store,
              during: period,
              logo: StoreLogo(s.store),
            ),
          ),
      ],
    );
  }

  /// UPI spending in brief; UPI Reports has the rest.
  Widget _buildUpi(BuildContext context) {
    final apps = {
      for (final m in widget.paymentMethods)
        if (m.type == 'upi') m.id: m.name,
    };
    final brands = {
      for (final m in widget.paymentMethods)
        if (m.type == 'upi')
          m.name: Brands.ofMethod(m, accounts: widget.accounts),
    };
    final spent = <String, double>{};
    final payments = <String, int>{};
    for (final t in widget.transactions) {
      final app = apps[t.paymentMethodId];
      if (app == null || t.type != 'expense' || !period.contains(t.date)) {
        continue;
      }
      payments[app] = (payments[app] ?? 0) + 1;
      spent[app] = (spent[app] ?? 0) + t.amount;
    }
    final count = payments.values.fold(0, (s, n) => s + n);
    final most = spent.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return _buildBriefCard(
      context,
      title: 'UPI',
      icon: Icons.qr_code_scanner,
      subtitle: count == 0
          ? 'No UPI payments ${period.inWords}'
          : _counted(count, 'payment'),
      amount: count == 0 ? null : spent.values.fold(0.0, (s, v) => s! + v),
      onTap: () => _open(
        UpiReportsScreen(
          transactions: widget.transactions,
          currency: widget.currency,
          paymentMethods: widget.paymentMethods,
          categories: widget.categories,
          period: period,
          onChanged: widget.onChanged,
        ),
      ),
      lines: [
        for (final MapEntry(key: app, value: amount) in most.take(3))
          _BriefLine(
            name: app,
            leading: BrandLogo.small(
              brands[app],
              icon: Icons.qr_code,
              color: Theme.of(context).colorScheme.primary,
            ),
            count: _counted(payments[app]!, 'payment'),
            text: formatMoney(amount, widget.currency, decimals: 0),
            onTap: () => _openTransactions(
              app,
              (t) => t.type == 'expense' && apps[t.paymentMethodId] == app,
              during: period,
              icon: Icons.qr_code_scanner,
              brand: brands[app],
            ),
          ),
      ],
    );
  }

  /// A total and what it is mostly made of, a line each. Tapping it
  /// opens the page with the details.
  Widget _buildBriefCard(
    BuildContext context, {
    required String title,
    required IconData icon,
    required String subtitle,
    required double? amount,
    required VoidCallback onTap,
    required List<_BriefLine> lines,
  }) {
    final cs = Theme.of(context).colorScheme;
    return _card(
      context,
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _IconTile(icon, cs.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (amount != null)
                    Text(
                      formatMoney(amount, widget.currency, decimals: 0),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  Icon(
                    Icons.chevron_right,
                    color: cs.onSurface.withValues(alpha: 0.5),
                  ),
                ],
              ),
              if (lines.isNotEmpty) const SizedBox(height: 4),
              for (final line in lines)
                // Level with the title.
                Padding(padding: const EdgeInsets.only(left: 48), child: line),
            ],
          ),
        ),
      ),
    );
  }

  /// What the investments are worth in all, and each kind of them.
  Widget _buildInvestments(BuildContext context) {
    final all = widget.investments;
    final value = all.fold(0.0, (s, i) => s + i.currentValue);
    final invested = all.fold(0.0, (s, i) => s + i.investedAmount);
    final gain = value - invested;
    final kinds = InvestmentGroup.of(all, InvestmentGrouping.type);
    return _buildBriefCard(
      context,
      title: 'Investments',
      icon: Icons.show_chart,
      subtitle: [
        all.isEmpty ? 'None added yet' : _counted(all.length, 'investment'),
        if (invested > 0)
          '${gain >= 0 ? '+' : ''}${(gain / invested * 100).toStringAsFixed(1)}%',
      ].join(' • '),
      amount: all.isEmpty ? null : value,
      onTap: () => _openInvestments(),
      lines: [
        for (final kind in kinds)
          _BriefLine(
            name: kind.titleOrMissing,
            count: '${kind.items.length}',
            icon: InvestmentMeta.of(kind.items.first.type).icon,
            color: InvestmentMeta.of(kind.items.first.type).color,
            text: formatMoney(kind.value, widget.currency, decimals: 0),
            onTap: () => _openInvestments(kind.items.first.type),
          ),
      ],
    );
  }

  void _openInvestments([String? type]) => _open(
    InvestmentsScreen(
      currency: widget.currency,
      type: type,
      investments: widget.investments,
    ),
  );
}

class _IconTile extends StatelessWidget {
  final IconData icon;
  final Color color;

  const _IconTile(this.icon, this.color);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(8),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(icon, color: color, size: 20),
  );
}

/// One amount on the dashboard, with what it is.
class _Figure extends StatelessWidget {
  final String label;
  final String amount;
  final IconData icon;
  final Color color;
  final Color? amountColor;
  final String subtitle;
  final VoidCallback? onTap;

  const _Figure({
    required this.label,
    required this.amount,
    required this.icon,
    required this.color,
    required this.subtitle,
    required this.onTap,
    this.amountColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _IconTile(icon, color),
            const SizedBox(height: 12),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: cs.onSurface.withValues(alpha: 0.7),
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                amount,
                style: TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: amountColor ?? cs.onSurface,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 12,
                color: cs.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line of a card on the dashboard.
class _BriefLine extends StatelessWidget {
  final String name;

  /// How many there are of it, such as "3 orders".
  final String? count;
  final IconData? icon;
  final Color? color;

  /// Shown instead of [icon].
  final Widget? leading;
  final String text;

  /// How much of a budget is used: 1 is all of it. Null shows no bar.
  final double? used;
  final String? note;
  final VoidCallback onTap;

  const _BriefLine({
    required this.name,
    required this.text,
    required this.onTap,
    this.icon,
    this.leading,
    this.count,
    this.color,
    this.used,
    this.note,
  });

  @override
  Widget build(BuildContext context) {
    final faded = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.6);
    final used = this.used;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 8),
                ] else if (icon != null) ...[
                  Icon(icon, size: 16, color: color ?? faded),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: name,
                      children: [
                        if (count != null)
                          TextSpan(
                            text: ' · $count',
                            style: TextStyle(fontSize: 12, color: faded),
                          ),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ),
            if (used != null) ...[
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: used.clamp(0, 1),
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.1),
                color: used > 0.9
                    ? AppColors.expense(context)
                    : used > 0.7
                    ? AppColors.warning(context)
                    : AppColors.income(context),
                borderRadius: BorderRadius.circular(10),
              ),
            ],
            if (note != null) ...[
              const SizedBox(height: 4),
              Text(note!, style: TextStyle(fontSize: 11, color: faded)),
            ],
          ],
        ),
      ),
    );
  }
}

// ─── Customize Screen ─────────────────────────────────────────────────────────

class _CustomizeScreen extends StatefulWidget {
  final List<_WCfg> widgets;
  final void Function(List<_WCfg>) onSave;

  const _CustomizeScreen({required this.widgets, required this.onSave});

  @override
  State<_CustomizeScreen> createState() => _CustomizeScreenState();
}

class _CustomizeScreenState extends State<_CustomizeScreen> {
  late List<_WCfg> _visible;
  late List<_WCfg> _hidden;

  @override
  void initState() {
    super.initState();
    _fill(widget.widgets);
  }

  void _fill(List<_WCfg> widgets) {
    _visible = [
      for (final w in widgets)
        if (w.visible) w.copy(),
    ];
    _hidden = [
      for (final w in widgets)
        if (!w.visible) w.copy(),
    ];
  }

  void _reset() {
    final before = [..._visible, ..._hidden];
    setState(() => _fill(_defaultCfg()));
    _persist();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Dashboard reset to default'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              if (!mounted) return;
              setState(() => _fill(before));
              _persist();
            },
          ),
        ),
      );
  }

  // Every mutation persists immediately via widget.onSave — not just the
  // explicit "Save" button. Previously a change only lived in this screen's
  // local state until Save was tapped, so leaving any other way (system
  // back gesture, the AppBar back arrow) silently discarded it and made it
  // look like "removing a widget reverts to the original state." Calling
  // onSave on every toggle/reorder closes that gap entirely.
  void _persist() => widget.onSave([..._visible, ..._hidden]);

  void _hide(int index) {
    setState(() {
      final w = _visible.removeAt(index);
      w.visible = false;
      _hidden.add(w);
    });
    _persist();
  }

  void _show(int index) {
    setState(() {
      final w = _hidden.removeAt(index);
      w.visible = true;
      _visible.add(w);
    });
    _persist();
  }

  void _save() {
    _persist();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Customize Dashboard'),
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text(
              'Save',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
      // Built on CustomScrollView + SliverReorderableList rather than
      // nesting a plain ReorderableListView inside a ListView — that
      // combination is a well-known Flutter footgun: the drag proxy tracks
      // against the wrong scroll offset once the outer list has scrolled,
      // and the whole-row drag recognizer can swallow taps meant for the
      // "remove" button. SliverReorderableList is built to compose inside
      // a CustomScrollView, so both problems go away, and wrapping only
      // the handle icon in ReorderableDragStartListener means dragging is
      // opt-in from the handle rather than "anywhere on the row."
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: _sectionHeader(
              context,
              'Active Widgets',
              'Drag the handle to reorder • tap − to remove',
            ),
          ),
          SliverReorderableList(
            itemCount: _visible.length,
            proxyDecorator: (child, index, animation) => Material(
              elevation: 6,
              borderRadius: BorderRadius.circular(12),
              shadowColor: Colors.black26,
              child: child,
            ),
            itemBuilder: (context, index) {
              final w = _visible[index];
              return ListTile(
                key: ValueKey(w.id),
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(w.icon, size: 20, color: cs.primary),
                ),
                title: Text(
                  w.title,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.remove_circle_outline,
                        color: AppColors.expense(context),
                      ),
                      tooltip: 'Remove',
                      onPressed: () => _hide(index),
                    ),
                    ReorderableDragStartListener(
                      index: index,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.drag_handle,
                          color: cs.onSurface.withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
            onReorder: (oldIndex, newIndex) {
              setState(() {
                if (newIndex > oldIndex) newIndex--;
                final item = _visible.removeAt(oldIndex);
                _visible.insert(newIndex, item);
              });
              _persist();
            },
          ),
          if (_hidden.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: _sectionHeader(
                context,
                'Available Widgets',
                'Tap + to add',
              ),
            ),
            SliverList.list(
              children: _hidden.asMap().entries.map((e) {
                final w = e.value;
                return ListTile(
                  key: ValueKey('hidden_${w.id}'),
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      w.icon,
                      size: 20,
                      color: cs.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                  title: Text(
                    w.title,
                    style: TextStyle(
                      color: cs.onSurface.withValues(alpha: 0.6),
                    ),
                  ),
                  trailing: IconButton(
                    icon: Icon(
                      Icons.add_circle_outline,
                      color: AppColors.income(context),
                    ),
                    tooltip: 'Add',
                    onPressed: () => _show(e.key),
                  ),
                );
              }).toList(),
            ),
          ],
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
              child: OutlinedButton.icon(
                onPressed: _reset,
                icon: const Icon(Icons.restart_alt),
                label: const Text('Reset to default'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String title, String subtitle) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: 0.55),
            ),
          ),
        ],
      ),
    );
  }
}
