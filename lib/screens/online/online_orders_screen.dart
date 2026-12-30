import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../utils/recently_deleted.dart';
import '../../utils/online_orders.dart';
import '../../utils/period.dart';
import '../../utils/transaction_filter.dart';
import '../../widgets/app_logo.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/gradient_hero_card.dart';
import '../../widgets/online_store.dart';
import '../../widgets/period_navigator.dart';
import '../../theme/app_customization.dart';
import '../../widgets/section_header.dart';
import '../../widgets/stat_tile.dart';
import '../../widgets/transaction_filter_bar.dart';
import '../transactions/transactions_screens.dart';
import 'online_stores_screen.dart';

/// What went to Zomato, Swiggy, Blinkit, Amazon and the like.
class OnlineOrdersScreen extends StatefulWidget {
  final String currency;

  /// Shown until the latest have loaded. Without them the page waits.
  final List<Transaction> transactions;
  final List<Category> categories;

  const OnlineOrdersScreen({
    super.key,
    required this.currency,
    this.transactions = const [],
    this.categories = const [],
    this.period,
  });

  /// What to show first. Null shows the present one.
  final Period? period;

  @override
  State<OnlineOrdersScreen> createState() => _OnlineOrdersScreenState();
}

class _OnlineOrdersScreenState extends State<OnlineOrdersScreen>
    with PeriodPage, ReloadsRestored {
  @override
  void reloadRestored() => _loadData();

  @override
  PeriodArea get periodArea => PeriodArea.dashboard;

  TransactionFilter _filter = const TransactionFilter();
  late List<Transaction> _transactions = widget.transactions;
  late List<Category> _categories = widget.categories;
  late bool _isLoading = widget.transactions.isEmpty;

  /// Only this store's transactions are listed, if set.
  OnlineStore? _store;
  StreamSubscription<List<Transaction>>? _subscription;

  @override
  void initState() {
    super.initState();
    if (widget.period case final shown?) period = shown;
    _loadData();
    _subscription = DataManager.watchTransactions()?.listen((list) {
      if (!mounted) return;
      setState(() {
        _transactions = list;
        _isLoading = false;
      });
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    final (transactions, categories) = await (
      DataManager.getTransactions(),
      DataManager.getCategories(),
    ).wait;
    if (!mounted) return;
    setState(() {
      // Firestore reads come back empty when they fail; keep what was shown.
      if (transactions.isNotEmpty || _transactions.length == 1) {
        _transactions = transactions;
      }
      if (categories.isNotEmpty) _categories = categories;
      _isLoading = false;
    });
  }

  List<Transaction> get _filtered =>
      _transactions.where(_filter.matches).toList();

  String _money(double amount) =>
      formatMoney(amount, widget.currency, decimals: 0);

  Future<void> _addOrder() async {
    final store = await pickOnlineStore(context);
    if (!mounted) return;
    if (store == null) {
      // A store may have been removed in the sheet.
      setState(() {});
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AddTransactionScreen(
          categories: _categories,
          currency: widget.currency,
          initialTitle: store.name,
          categoryHint: store.kind.categoryHint,
        ),
      ),
    );
    _loadData();
  }

  Future<void> _edit(Transaction t) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => EditTransactionScreen(
          transaction: t,
          categories: _categories,
          currency: widget.currency,
        ),
      ),
    );
    _loadData();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Online Orders'),
        actions: [
          IconButton(
            tooltip: 'Add, edit or delete stores',
            icon: const Icon(Icons.storefront_outlined),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const OnlineStoresScreen(),
                ),
              );
              if (mounted) setState(() {});
            },
          ),
        ],
        flexibleSpace: Container(
          decoration: BoxDecoration(gradient: HeaderColors.gradientOf(context)),
        ),
      ),
      floatingActionButton: _isLoading
          ? null
          : FloatingActionButton.extended(
              onPressed: _addOrder,
              icon: const Icon(Icons.add),
              label: const Text('Add order'),
            ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                PeriodNavigator(
                  selected: period,
                  onChanged: setPeriod,
                  trailing: TransactionFilterButton(
                    currency: widget.currency,
                    filter: _filter,
                    transactions: OnlineSpending.during(
                      _transactions,
                      period,
                    ).transactions,
                    // Everything here is an online order already.
                    sources: const [
                      MoneySource.accounts,
                      MoneySource.cards,
                      MoneySource.loans,
                    ],
                    onChanged: (f) => setState(() => _filter = f),
                  ),
                ),
                ActiveFilterChips(
                  currency: widget.currency,
                  filter: _filter,
                  onChanged: (f) => setState(() => _filter = f),
                ),
                Expanded(child: _buildBody(context)),
              ],
            ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final data = OnlineSpending.during(_filtered, period);
    final store = data.stores.any((s) => s.store == _store) ? _store : null;
    final listed =
        store == null
              ? data.transactions
              : data.stores.firstWhere((s) => s.store == store).transactions
          ..sort((a, b) => b.date.compareTo(a.date));

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          sliver: SliverList.list(
            children: [
              _buildHero(data),
              const SizedBox(height: 16),
              _buildQuickTotals(),
              if (data.transactions.isEmpty && _filter.isActive)
                EmptyState(
                  icon: Icons.filter_list_off,
                  title: 'Nothing matches this filter',
                  subtitle: 'Try another date or clear the filter',
                  actionLabel: 'Clear filter',
                  onAction: () =>
                      setState(() => _filter = const TransactionFilter()),
                )
              else if (data.transactions.isEmpty)
                EmptyState(
                  icon: Icons.shopping_bag_outlined,
                  title: 'No online orders ${period.inWords}',
                  subtitle:
                      'Zomato, Swiggy, Blinkit, Amazon and similar payments '
                      'show up here by themselves',
                )
              else ...[
                if (data.orders > 0 && period.slices.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _buildTrend(context, data),
                ],
                const SizedBox(height: 24),
                SectionHeader(
                  title: 'By store',
                  subtitle: store == null
                      ? 'Tap a store to see only its orders'
                      : 'Tap ${store.name} again to see all orders',
                ),
                for (final s in data.stores)
                  _buildStoreRow(context, s, data.spent, s.store == store),
                const SizedBox(height: 16),
                SectionHeader(
                  title: store == null ? 'All orders' : store.name,
                  subtitle: period.label,
                  padding: EdgeInsets.zero,
                ),
              ],
            ],
          ),
        ),
        SliverPadding(
          // Room for the Add button below the last entry.
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
          sliver: SliverList.builder(
            itemCount: listed.length,
            itemBuilder: (context, i) => _buildTransaction(
              context,
              listed[i],
              startsDay:
                  i == 0 ||
                  !DateUtils.isSameDay(listed[i - 1].date, listed[i].date),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHero(OnlineSpending data) {
    final allSpending = _transactions
        .where((t) => t.type == 'expense' && period.contains(t.date))
        .fold(0.0, (sum, t) => sum + t.amount);
    final comparison = _comparison(data.spent);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GradientHeroCard(
          label: 'SPENT ONLINE · ${period.label.toUpperCase()}',
          icon: Icons.shopping_bag_outlined,
          amount: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(formatMoney(data.spent, widget.currency)),
          ),
          footer: [
            _heroStat('Orders', '${data.orders}'),
            _heroStat(
              'Average',
              _money(data.orders == 0 ? 0 : data.spent / data.orders),
            ),
            _heroStat(
              'Of all spending',
              allSpending == 0
                  ? '–'
                  : '${(data.spent / allSpending * 100).round()}%',
            ),
          ],
        ),
        for (final note in [
          ?comparison,
          if (data.moneyBack > 0)
            '${_money(data.moneyBack)} came back as refunds or cashback',
        ])
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              note,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Theme.of(
                  context,
                ).colorScheme.onSurface.withValues(alpha: 0.7),
              ),
            ),
          ),
      ],
    );
  }

  String? _comparison(double spent) {
    // Several chosen periods have no single one before them.
    if (period.isSeveral) return null;
    final before = OnlineSpending.before(_filtered, period).spent;
    if (before == 0) return null;
    final difference = spent - before;
    final when = !period.isCurrent
        ? 'the ${period.unit.name} before'
        : period.unit == PeriodUnit.day
        ? 'yesterday'
        : 'at this point last ${period.unit.name}';
    if (difference.abs() < 1) return 'About the same as $when';
    return '${_money(difference.abs())} ${difference > 0 ? 'more' : 'less'} '
        'than $when';
  }

  Widget _heroStat(String label, String value) => Expanded(
    child: Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: 0.85),
              ),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// This week and this month, whatever period is being looked at.
  Widget _buildQuickTotals() {
    Widget tile(PeriodUnit unit, IconData icon, String label) {
      final current = Period.current(unit);
      return Expanded(
        child: StatTile(
          icon: icon,
          color: Theme.of(context).colorScheme.primary,
          label: label,
          value: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _money(OnlineSpending.during(_filtered, current).spent),
            ),
          ),
          onTap: () => setPeriod(current),
        ),
      );
    }

    return Row(
      children: [
        tile(PeriodUnit.week, Icons.view_week_outlined, 'This week'),
        const SizedBox(width: 12),
        tile(PeriodUnit.month, Icons.calendar_month_outlined, 'This month'),
      ],
    );
  }

  Widget _buildTrend(BuildContext context, OnlineSpending data) {
    final cs = Theme.of(context).colorScheme;
    final slices = period.slices;
    final totals = [
      for (final s in slices)
        data.transactions
            .where((t) => t.type == 'expense' && s.contains(t.date))
            .fold(0.0, (sum, t) => sum + t.amount),
    ];
    final axisStyle = TextStyle(
      fontSize: 10,
      color: cs.onSurface.withValues(alpha: 0.6),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: 'Spent per ${period.sliceName}'),
        SizedBox(
          height: 170,
          child: BarChart(
            BarChartData(
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipColor: (_) => cs.inverseSurface,
                  getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                    '${slices[group.x].fullLabel}\n${_money(rod.toY)}',
                    TextStyle(
                      color: cs.onInverseSurface,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(),
                rightTitles: const AxisTitles(),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 44,
                    maxIncluded: false,
                    getTitlesWidget: (value, meta) => SideTitleWidget(
                      meta: meta,
                      child: Text(
                        meta.formattedValue,
                        style: axisStyle,
                        textScaler: TextScaler.noScaling,
                      ),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    getTitlesWidget: (value, meta) => SideTitleWidget(
                      meta: meta,
                      child: Text(
                        slices[value.toInt()].label,
                        style: axisStyle,
                        textScaler: TextScaler.noScaling,
                      ),
                    ),
                  ),
                ),
              ),
              gridData: FlGridData(
                drawVerticalLine: false,
                getDrawingHorizontalLine: (_) => FlLine(
                  color: cs.onSurface.withValues(alpha: 0.1),
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              barGroups: [
                for (final (i, total) in totals.indexed)
                  BarChartGroupData(
                    x: i,
                    barRods: [
                      BarChartRodData(
                        toY: total,
                        color: cs.primary,
                        width: 14,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(4),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStoreRow(
    BuildContext context,
    StoreSpending s,
    double total,
    bool selected,
  ) {
    final cs = Theme.of(context).colorScheme;
    final share = total == 0 ? 0.0 : s.spent / total;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected
            ? cs.primary.withValues(alpha: 0.12)
            : cs.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => setState(() => _store = selected ? null : s.store),
          child: Semantics(
            selected: selected,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  StoreLogo(s.store),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                s.store.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              _money(s.spent),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: share,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(4),
                          color: cs.primary,
                          backgroundColor: cs.primary.withValues(alpha: 0.12),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.orders == 0
                              ? 'Refund or cashback only'
                              : '${s.orders} order${s.orders == 1 ? '' : 's'}'
                                    ' · ${(share * 100).round()}%',
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTransaction(
    BuildContext context,
    Transaction t, {
    required bool startsDay,
  }) {
    final cs = Theme.of(context).colorScheme;
    final store = OnlineStores.of(t);
    final isExpense = t.type == 'expense';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (startsDay)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              DateUtils.isSameDay(t.date, DateTime.now())
                  ? 'Today'
                  : DateFormat('EEE, d MMM').format(t.date),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: cs.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          leading: store == null ? null : StoreLogo(store),
          title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            [
              DateFormat('hh:mm a').format(t.date),
              if (t.category.isNotEmpty) t.category,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: Text(
            '${isExpense ? '-' : '+'}${formatMoney(t.amount, widget.currency)}',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: isExpense
                  ? AppColors.expense(context)
                  : AppColors.income(context),
            ),
          ),
          onTap: () => _edit(t),
        ),
      ],
    );
  }
}
