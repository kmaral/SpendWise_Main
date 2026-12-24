import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../utils/online_orders.dart';
import '../../utils/period.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/gradient_hero_card.dart';
import '../../widgets/period_navigator.dart';
import '../../widgets/section_header.dart';
import '../../widgets/stat_tile.dart';
import '../transactions/transactions_screens.dart';

/// What went to Zomato, Swiggy, Blinkit, Amazon and the like.
class OnlineOrdersScreen extends StatefulWidget {
  final String currency;

  const OnlineOrdersScreen({super.key, required this.currency});

  @override
  State<OnlineOrdersScreen> createState() => _OnlineOrdersScreenState();
}

class _OnlineOrdersScreenState extends State<OnlineOrdersScreen>
    with PeriodPage {
  List<Transaction> _transactions = [];
  List<Category> _categories = [];
  bool _isLoading = true;

  /// Only this store's transactions are listed, if set.
  OnlineStore? _store;
  StreamSubscription<List<Transaction>>? _subscription;

  @override
  void initState() {
    super.initState();
    _loadData();
    _subscription = DataManager.watchTransactions()?.listen((list) {
      if (mounted) setState(() => _transactions = list);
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
      _transactions = transactions;
      _categories = categories;
      _isLoading = false;
    });
  }

  String _money(double amount) =>
      formatMoney(amount, widget.currency, decimals: 0);

  Future<void> _addOrder() async {
    final store = await showModalBottomSheet<OnlineStore>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _StorePickerSheet(),
    );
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
        title: const Text('Online Orders'),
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
                PeriodNavigator(selected: period, onChanged: setPeriod),
                Expanded(child: _buildBody(context)),
              ],
            ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final data = OnlineSpending.during(_transactions, period);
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
              if (data.transactions.isEmpty)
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
    final before = OnlineSpending.before(_transactions, period).spent;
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
              _money(OnlineSpending.during(_transactions, current).spent),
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
                  _storeIcon(cs, s.store),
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

  Widget _storeIcon(ColorScheme cs, OnlineStore store) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: cs.primary.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(store.kind.icon, size: 20, color: cs.primary),
  );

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
          leading: store == null ? null : _storeIcon(cs, store),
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

/// Picks the store for a new order; pops with it.
class _StorePickerSheet extends StatefulWidget {
  const _StorePickerSheet();

  @override
  State<_StorePickerSheet> createState() => _StorePickerSheetState();
}

class _StorePickerSheetState extends State<_StorePickerSheet> {
  final _nameCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _addStore() async {
    final name = _nameCtrl.text.trim();
    if (name.length < 2) return;
    final store = await OnlineStores.add(name);
    if (mounted) Navigator.pop(context, store);
  }

  @override
  Widget build(BuildContext context) {
    final stores = OnlineStores.all.toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: AppBottomSheetShell(
        title: 'Where did you order?',
        maxHeightFraction: 0.75,
        footer: TextField(
          controller: _nameCtrl,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _addStore(),
          decoration: InputDecoration(
            labelText: 'Another store',
            helperText: 'Its past payments will be found too',
            suffixIcon: IconButton(
              tooltip: 'Add store',
              icon: const Icon(Icons.arrow_forward),
              onPressed: _addStore,
            ),
          ),
        ),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final kind in StoreKind.values)
                if (stores.any((s) => s.kind == kind)) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 4),
                    child: Text(
                      kind.label,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final s in stores.where((s) => s.kind == kind))
                        InputChip(
                          label: Text(s.name),
                          onPressed: () => Navigator.pop(context, s),
                          deleteButtonTooltipMessage: 'Stop tracking',
                          onDeleted: kind != StoreKind.other
                              ? null
                              : () async {
                                  await OnlineStores.remove(s);
                                  if (mounted) setState(() {});
                                },
                        ),
                    ],
                  ),
                ],
            ],
          ),
        ),
      ),
    );
  }
}
