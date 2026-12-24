import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/data_manager.dart';
import '../../models/models.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/gradient_hero_card.dart';
import '../../widgets/period_navigator.dart';
import '../../utils/money_format.dart';
import '../../utils/period.dart';
import '../../utils/uncategorized.dart';
import '../transactions/transactions_screens.dart' show EditTransactionScreen;

/// What the Categories report adds up. A transaction has one category and any
/// number of tags under it.
enum _CategoryView {
  category('By category'),
  tag('By tag');

  const _CategoryView(this.label);
  final String label;

  /// What a transaction counts towards in this view.
  List<String> namesOf(Transaction t) => switch (this) {
    category => [t.category.isEmpty ? kUncategorized : t.category],
    tag => t.tags,
  };

  /// What each of those is broken down into.
  _CategoryView get other => this == category ? tag : category;

  /// Totals of [list] in this view, biggest first.
  List<MapEntry<String, double>> totals(List<Transaction> list) {
    final result = <String, double>{};
    for (final t in list) {
      for (final name in namesOf(t)) {
        result[name] = (result[name] ?? 0) + t.amount;
      }
    }
    return result.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }
}

class ReportsScreen extends StatefulWidget {
  final List<Transaction> transactions;
  final List<Category> categories;
  final String currency;

  /// Called after a transaction opened from here may have been changed.
  final VoidCallback? onChanged;

  const ReportsScreen({
    super.key,
    required this.transactions,
    required this.categories,
    required this.currency,
    this.onChanged,
  });

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> with PeriodPage {
  bool _byCategory = false;
  _CategoryView _categoryView = _CategoryView.category;
  int _touchedExpPieIndex = -1;
  String _trendChartType = 'bar';

  static const List<Color> _expensePieColors = [
    Color(0xFF3B82F6),
    Color(0xFFE11D48),
    Color(0xFFF59E0B),
    Color(0xFF16A34A),
    Color(0xFF8B5CF6),
    Color(0xFF06B6D4),
    Color(0xFFF97316),
    Color(0xFF6366F1),
    Color(0xFFEC4899),
    Color(0xFF22C55E),
  ];

  @override
  void didUpdateWidget(ReportsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transactions != widget.transactions ||
        oldWidget.categories != widget.categories) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        PeriodNavigator(selected: period, onChanged: setPeriod),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.insights, size: 15),
                  label: FittedBox(child: Text('Overview')),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.category_outlined, size: 15),
                  label: FittedBox(child: Text('Categories')),
                ),
              ],
              selected: {_byCategory},
              onSelectionChanged: (v) => setState(() => _byCategory = v.first),
            ),
          ),
        ),
        Expanded(
          child: _byCategory ? _buildCategoryReport() : _buildOverview(),
        ),
      ],
    );
  }

  // ── Overview ──────────────────────────────────────────────────────────────────

  Widget _buildOverview() {
    final periodTrans = widget.transactions
        .where((t) => period.contains(t.date))
        .toList();

    final income = periodTrans
        .where((t) => t.type == 'income')
        .fold(0.0, (s, t) => s + t.amount);
    final expense = periodTrans
        .where((t) => t.type == 'expense')
        .fold(0.0, (s, t) => s + t.amount);

    final expCatMap = <String, List<Transaction>>{};
    for (var t in periodTrans.where((t) => t.type == 'expense')) {
      for (final c in _CategoryView.category.namesOf(t)) {
        expCatMap.putIfAbsent(c, () => []).add(t);
      }
    }
    final sortedExp = expCatMap.entries.toList()
      ..sort((a, b) => _sum(b.value).compareTo(_sum(a.value)));

    final incCatMap = <String, List<Transaction>>{};
    for (var t in periodTrans.where((t) => t.type == 'income')) {
      for (final c in _CategoryView.category.namesOf(t)) {
        incCatMap.putIfAbsent(c, () => []).add(t);
      }
    }
    final sortedInc = incCatMap.entries.toList()
      ..sort((a, b) => _sum(b.value).compareTo(_sum(a.value)));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _SummaryCard(
          label: period.label,
          income: income,
          expense: expense,
          count: periodTrans.length,
          currency: widget.currency,
        ),
        const SizedBox(height: 16),

        if (periodTrans.isNotEmpty && period.unit != PeriodUnit.day) ...[
          ..._buildTrend(periodTrans),
          const SizedBox(height: 16),
        ],

        if (sortedExp.isNotEmpty) ...[
          _buildExpensePieChart(sortedExp, expense),
          const SizedBox(height: 20),
        ],

        if (sortedInc.isNotEmpty) ...[
          _SectionHeader(
            title: 'Income Sources',
            icon: Icons.trending_up,
            color: const Color(0xFF16A34A),
            total: income,
            currency: widget.currency,
          ),
          const SizedBox(height: 10),
          ...sortedInc.map((e) {
            final cat = _findCat(e.key);
            final total = _sum(e.value);
            return _CategoryCard(
              cat: cat,
              name: e.key,
              total: total,
              count: e.value.length,
              pct: income > 0 ? total / income * 100 : 0,
              currency: widget.currency,
              isIncome: true,
              onTap: () => _showCatSheet(context, e.key, cat, e.value),
            );
          }),
        ],

        if (periodTrans.isEmpty)
          EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'No transactions ${period.inWords}',
          ),
      ],
    );
  }

  // ── Trend ─────────────────────────────────────────────────────────────────────

  /// Income and expense for each day, week or month inside the period.
  List<Widget> _buildTrend(List<Transaction> periodTrans) {
    final slices = [
      for (final s in period.slices)
        _SliceData(s, periodTrans.where((t) => s.contains(t.date)).toList()),
    ];
    final name = period.sliceName;
    final title = '${name[0].toUpperCase()}${name.substring(1)} by $name';

    return [
      // Chart card with bar / line toggle
      Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _chartTypeButton(Icons.bar_chart, 'bar'),
                        _chartTypeButton(Icons.show_chart, 'line'),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 200,
                child: _trendChartType == 'bar'
                    ? _buildBarChart(slices)
                    : LineChart(
                        LineChartData(
                          gridData: FlGridData(
                            show: true,
                            drawVerticalLine: false,
                            getDrawingHorizontalLine: (v) => FlLine(
                              color: Colors.grey.withValues(alpha: 0.15),
                              strokeWidth: 1,
                            ),
                          ),
                          titlesData: FlTitlesData(
                            bottomTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                getTitlesWidget: (value, meta) {
                                  final idx = value.toInt();
                                  if (value != idx ||
                                      idx < 0 ||
                                      idx >= slices.length) {
                                    return const SizedBox.shrink();
                                  }
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      slices[idx].slice.label,
                                      style: const TextStyle(fontSize: 9),
                                      textScaler: TextScaler.noScaling,
                                    ),
                                  );
                                },
                              ),
                            ),
                            leftTitles: _amountAxis,
                            topTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false),
                            ),
                            rightTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false),
                            ),
                          ),
                          borderData: FlBorderData(show: false),
                          lineBarsData: [
                            _lineBar(slices, isIncome: true),
                            _lineBar(slices, isIncome: false),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _legend(const Color(0xFF16A34A), 'Income'),
                  const SizedBox(width: 24),
                  _legend(const Color(0xFFE11D48), 'Expense'),
                ],
              ),
              if (_trendChartType == 'bar') ...[
                const SizedBox(height: 6),
                Center(
                  child: Text(
                    'Tap a bar to see that $name',
                    style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),

      ...slices
          .where((d) => d.list.isNotEmpty)
          .map(
            (d) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _SliceTile(
                data: d,
                currency: widget.currency,
                onTap: () => _showSliceSheet(context, d),
              ),
            ),
          ),
    ];
  }

  // ── Pie chart (monthly expense breakdown) ────────────────────────────────────

  Widget _buildExpensePieChart(
    List<MapEntry<String, List<Transaction>>> sortedExp,
    double totalExpense,
  ) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Expense Breakdown',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Tap slice to view',
                  style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 210,
              child: PieChart(
                PieChartData(
                  pieTouchData: PieTouchData(
                    touchCallback:
                        (FlTouchEvent event, PieTouchResponse? response) {
                          if (!mounted) return;
                          if (event is FlTapUpEvent) {
                            final idx =
                                response?.touchedSection?.touchedSectionIndex;
                            if (idx != null &&
                                idx >= 0 &&
                                idx < sortedExp.length) {
                              final e = sortedExp[idx];
                              final cat = _findCat(e.key);
                              _showCatSheet(context, e.key, cat, e.value);
                            }
                            setState(() => _touchedExpPieIndex = -1);
                          } else {
                            setState(() {
                              _touchedExpPieIndex =
                                  response
                                      ?.touchedSection
                                      ?.touchedSectionIndex ??
                                  -1;
                            });
                          }
                        },
                  ),
                  sections: List.generate(sortedExp.length, (i) {
                    final e = sortedExp[i];
                    final total = _sum(e.value);
                    final pct = totalExpense > 0
                        ? total / totalExpense * 100
                        : 0.0;
                    final isTouched = i == _touchedExpPieIndex;
                    final sectionColor =
                        _expensePieColors[i % _expensePieColors.length];
                    return PieChartSectionData(
                      value: total,
                      color: sectionColor,
                      title: pct >= 5 ? '${pct.toStringAsFixed(1)}%' : '',
                      radius: isTouched ? 85 : 70,
                      titleStyle: TextStyle(
                        fontSize: isTouched ? 13 : 11,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                        shadows: const [
                          Shadow(color: Colors.black26, blurRadius: 4),
                        ],
                      ),
                      titlePositionPercentageOffset: 0.65,
                    );
                  }),
                  centerSpaceRadius: 44,
                  sectionsSpace: 2,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: sortedExp.map((e) {
                final cat = _findCat(e.key);
                final total = _sum(e.value);
                final pct = totalExpense > 0 ? total / totalExpense * 100 : 0.0;
                final index = sortedExp.indexOf(e);
                final indicatorColor =
                    _expensePieColors[index % _expensePieColors.length];
                return GestureDetector(
                  onTap: () => _showCatSheet(context, e.key, cat, e.value),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: indicatorColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${e.key} ${pct.toStringAsFixed(1)}%',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  // ── Bar chart (income next to expense) ────────────────────────────────────────

  Widget _buildBarChart(List<_SliceData> slices) {
    return BarChart(
      BarChartData(
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => Colors.blueGrey.shade800,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              return BarTooltipItem(
                '${rodIndex == 0 ? 'Income' : 'Expense'}\n'
                '${formatMoney(rod.toY, widget.currency, decimals: 0)}',
                const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              );
            },
          ),
          touchCallback: (FlTouchEvent event, BarTouchResponse? response) {
            if (!mounted) return;
            if (event is FlTapUpEvent && response?.spot != null) {
              final data = slices[response!.spot!.touchedBarGroup.x];
              if (data.list.isNotEmpty) _showSliceSheet(context, data);
            }
          },
        ),
        titlesData: FlTitlesData(
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (value, meta) {
                final idx = value.toInt();
                if (idx < 0 || idx >= slices.length) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    slices[idx].slice.label,
                    style: const TextStyle(fontSize: 9),
                    textScaler: TextScaler.noScaling,
                  ),
                );
              },
            ),
          ),
          leftTitles: _amountAxis,
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
        ),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (v) => FlLine(
            color: Colors.grey.withValues(alpha: 0.15),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        barGroups: List.generate(slices.length, (i) {
          final data = slices[i];
          return BarChartGroupData(
            x: i,
            barRods: [
              BarChartRodData(
                toY: data.income,
                color: const Color(0xFF16A34A),
                width: 8,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(3),
                ),
              ),
              BarChartRodData(
                toY: data.expense,
                color: const Color(0xFFE11D48),
                width: 8,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(3),
                ),
              ),
            ],
            barsSpace: 3,
          );
        }),
        groupsSpace: 8,
      ),
    );
  }

  static final _amountAxis = AxisTitles(
    sideTitles: SideTitles(
      showTitles: true,
      reservedSize: 40,
      maxIncluded: false,
      getTitlesWidget: (value, meta) => SideTitleWidget(
        meta: meta,
        child: Text(
          meta.formattedValue,
          style: const TextStyle(fontSize: 10),
          textScaler: TextScaler.noScaling,
        ),
      ),
    ),
  );

  // ── Chart type toggle button ───────────────────────────────────────────────────

  Widget _chartTypeButton(IconData icon, String type) {
    final isSelected = _trendChartType == type;
    return GestureDetector(
      onTap: () => setState(() => _trendChartType = type),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: isSelected
              ? Theme.of(context).colorScheme.primary
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          icon,
          size: 18,
          color: isSelected
              ? Colors.white
              : Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
        ),
      ),
    );
  }

  LineChartBarData _lineBar(List<_SliceData> data, {required bool isIncome}) {
    final color = isIncome ? const Color(0xFF16A34A) : const Color(0xFFE11D48);
    return LineChartBarData(
      spots: [
        for (final (i, d) in data.indexed)
          FlSpot(i.toDouble(), isIncome ? d.income : d.expense),
      ],
      isCurved: true,
      // Otherwise the curve dips below zero next to an empty day.
      preventCurveOverShooting: true,
      gradient: LinearGradient(colors: [color, color.withValues(alpha: 0.7)]),
      barWidth: 3,
      dotData: const FlDotData(show: false),
      belowBarData: BarAreaData(
        show: true,
        gradient: LinearGradient(
          colors: [color.withValues(alpha: 0.18), color.withValues(alpha: 0.0)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
    );
  }

  // ── Category ──────────────────────────────────────────────────────────────────

  Widget _buildCategoryReport() {
    final periodTrans = widget.transactions
        .where((t) => period.contains(t.date))
        .toList();

    final view = _categoryView;
    final names = <String>{
      if (view == _CategoryView.category)
        ...widget.categories.map((c) => c.name),
      // Includes "Uncategorized" and categories deleted since.
      for (final t in periodTrans.where((t) => t.type != 'transfer'))
        ...view.namesOf(t),
    };
    final entries = names.map((name) {
      List<Transaction> of(String type) => periodTrans
          .where((t) => t.type == type && view.namesOf(t).contains(name))
          .toList();
      final expTrans = of('expense'), incTrans = of('income');
      return _CatReportEntry(
        cat: view == _CategoryView.tag ? _tagStyle(name) : _findCat(name),
        expTotal: _sum(expTrans),
        expList: expTrans,
        incTotal: _sum(incTrans),
        incList: incTrans,
      );
    }).toList();
    final spent = entries.where((e) => e.expList.isNotEmpty).toList()
      ..sort((a, b) => b.expTotal.compareTo(a.expTotal));
    final earned = entries.where((e) => e.incList.isNotEmpty).toList()
      ..sort((a, b) => b.incTotal.compareTo(a.incTotal));
    final unused = entries
        .where((e) => e.expList.isEmpty && e.incList.isEmpty)
        .toList();

    // Each transaction once, however many tags it has.
    double total(String type) => _sum([
      for (final t in periodTrans)
        if (t.type == type && view.namesOf(t).isNotEmpty) t,
    ]);
    final totalExpense = total('expense'), totalIncome = total('income');
    final subject = view == _CategoryView.tag ? 'Tag' : 'Category';

    Widget card(_CatReportEntry e, {bool income = false}) {
      final list = income ? e.incList : e.expList;
      final amount = income ? e.incTotal : e.expTotal;
      final whole = income ? totalIncome : totalExpense;
      return _CategoryCard(
        cat: e.cat,
        name: e.cat.name,
        total: amount,
        count: list.length,
        pct: whole > 0 ? amount / whole * 100 : 0,
        currency: widget.currency,
        isIncome: income,
        budgetLimit: income || view == _CategoryView.tag
            ? null
            : _budgetFor(e.cat),
        icon: view == _CategoryView.tag ? Icons.local_offer_outlined : null,
        breakdown: view.other.totals(list),
        // Straight to the transactions with that tag.
        onBreakdownTap: (name) => _showCatSheet(
          context,
          e.cat.name,
          e.cat,
          list,
          view: view,
          filter: name,
        ),
        onTap: list.isEmpty
            ? null
            : () => _showCatSheet(context, e.cat.name, e.cat, list, view: view),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final v in _CategoryView.values)
              ChoiceChip(
                label: Text(v.label),
                showCheckmark: false,
                selected: v == view,
                onSelected: (_) => setState(() => _categoryView = v),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (entries.isEmpty)
          EmptyState(
            icon: Icons.local_offer_outlined,
            title: 'No tags ${period.inWords}',
            subtitle: 'Add tags when you add or edit a transaction',
          ),
        if (spent.isNotEmpty) ...[
          _SectionHeader(
            title: 'Expense by $subject',
            icon: Icons.pie_chart_rounded,
            color: const Color(0xFFE11D48),
            total: totalExpense,
            currency: widget.currency,
          ),
          const SizedBox(height: 10),
          for (final e in spent) card(e),
          const SizedBox(height: 10),
        ],
        if (earned.isNotEmpty) ...[
          _SectionHeader(
            title: 'Income by $subject',
            icon: Icons.trending_up,
            color: const Color(0xFF16A34A),
            total: totalIncome,
            currency: widget.currency,
          ),
          const SizedBox(height: 10),
          for (final e in earned) card(e, income: true),
          const SizedBox(height: 10),
        ],
        for (final e in unused) Opacity(opacity: 0.45, child: card(e)),
      ],
    );
  }

  /// Budgets are per month; a day or week has nothing to compare with.
  double? _budgetFor(Category cat) => switch (period.unit) {
    PeriodUnit.month => cat.budgetLimit,
    PeriodUnit.year => cat.budgetLimit == null ? null : cat.budgetLimit! * 12,
    _ => null,
  };

  // ── Bottom sheets ─────────────────────────────────────────────────────────────

  /// Opens [t] on its own page. Returns [shown] as it is afterwards, without
  /// what was deleted or no longer passes [belongs], newest first.
  Future<List<Transaction>> _openTransaction(
    Transaction t,
    List<Transaction> shown,
    bool Function(Transaction) belongs,
  ) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EditTransactionScreen(
          transaction: t,
          categories: widget.categories,
          currency: widget.currency,
        ),
      ),
    );
    widget.onChanged?.call();
    final ids = {for (final s in shown) s.id};
    final latest = await DataManager.getTransactions();
    // Firestore reads come back empty when they fail; keep what was shown.
    if (latest.isEmpty && shown.length > 1) return shown;
    return latest.where((l) => ids.contains(l.id) && belongs(l)).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  void _showCatSheet(
    BuildContext context,
    String name,
    Category cat,
    List<Transaction> txns, {
    _CategoryView view = _CategoryView.category,
    String? filter,
  }) {
    var all = List<Transaction>.from(txns)
      ..sort((a, b) => b.date.compareTo(a.date));

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        expand: false,
        builder: (ctx, scroll) => StatefulBuilder(
          builder: (ctx, setSheet) {
            final others = view.other.totals(all);
            final sorted = filter == null
                ? all
                : all
                      .where((t) => view.other.namesOf(t).contains(filter))
                      .toList();
            final total = _sum(sorted);
            return Column(
              children: [
                _sheetHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cat.colorData.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          view == _CategoryView.tag
                              ? Icons.local_offer_outlined
                              : cat.iconData,
                          color: cat.colorData,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              '${sorted.length} transaction${sorted.length == 1 ? '' : 's'}',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[500],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: cat.colorData.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          formatMoney(total, widget.currency, decimals: 0),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: cat.colorData,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (others.isNotEmpty)
                  SizedBox(
                    height: 32 + MediaQuery.textScalerOf(ctx).scale(20),
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                      children: [
                        for (final n in [null, ...others.map((e) => e.key)])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(n ?? 'All'),
                              showCheckmark: false,
                              visualDensity: VisualDensity.compact,
                              selected: filter == n,
                              onSelected: (_) => setSheet(() => filter = n),
                            ),
                          ),
                      ],
                    ),
                  ),
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    itemCount: sorted.length,
                    itemBuilder: (_, i) => _TxnTile(
                      t: sorted[i],
                      color: cat.colorData,
                      currency: widget.currency,
                      onTap: () async {
                        final type = sorted[i].type;
                        final latest = await _openTransaction(
                          sorted[i],
                          all,
                          (t) =>
                              t.type == type &&
                              period.contains(t.date) &&
                              view.namesOf(t).contains(name),
                        );
                        if (!ctx.mounted) return;
                        if (latest.isEmpty) {
                          Navigator.pop(ctx);
                          return;
                        }
                        setSheet(() {
                          all = latest;
                          if (!all.any(
                            (t) => view.other.namesOf(t).contains(filter),
                          )) {
                            filter = null;
                          }
                        });
                      },
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _showSliceSheet(BuildContext context, _SliceData initial) {
    var data = _SliceData(
      initial.slice,
      [...initial.list]..sort((a, b) => b.date.compareTo(a.date)),
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.92,
        expand: false,
        builder: (ctx, scroll) => StatefulBuilder(
          builder: (ctx, setSheet) {
            final (income, expense, sorted) = (
              data.income,
              data.expense,
              data.list,
            );
            return Column(
              children: [
                _sheetHandle(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          Icons.calendar_month,
                          color: Theme.of(context).colorScheme.primary,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              data.slice.fullLabel,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              '${sorted.length} transaction${sorted.length == 1 ? '' : 's'}',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[500],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: _statChip(
                          'Income',
                          income,
                          const Color(0xFF16A34A),
                          widget.currency,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _statChip(
                          'Expense',
                          expense,
                          const Color(0xFFE11D48),
                          widget.currency,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _statChip(
                          'Net',
                          income - expense,
                          const Color(0xFF3B82F6),
                          widget.currency,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    itemCount: sorted.length,
                    itemBuilder: (_, i) {
                      final t = sorted[i];
                      final c = t.type == 'income'
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFE11D48);
                      return _TxnTile(
                        t: t,
                        color: c,
                        currency: widget.currency,
                        onTap: () async {
                          final latest = await _openTransaction(
                            t,
                            sorted,
                            (t) => data.slice.contains(t.date),
                          );
                          if (!ctx.mounted) return;
                          if (latest.isEmpty) {
                            Navigator.pop(ctx);
                            return;
                          }
                          setSheet(() => data = _SliceData(data.slice, latest));
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────────

  double _sum(List<Transaction> list) => list.fold(0.0, (s, t) => s + t.amount);

  /// Gives a tag its own steady colour; it has no category to take one from.
  Category _tagStyle(String tag) => Category(
    id: '0',
    name: tag,
    icon: 'Category',
    color: '#607D8B',
    colorValue:
        _expensePieColors[tag.codeUnits.fold(0, (a, b) => a + b) %
                _expensePieColors.length]
            .toARGB32(),
  );

  Category _findCat(String name) => widget.categories.firstWhere(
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

  Widget _sheetHandle() => Column(
    children: [
      const SizedBox(height: 12),
      Container(
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: Colors.grey[300],
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      const SizedBox(height: 12),
    ],
  );

  Widget _statChip(String label, double amount, Color color, String currency) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1.5),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: color.withValues(alpha: 0.8),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            formatMoney(amount, currency, decimals: 0),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _legend(Color color, String label) => Row(
    children: [
      Container(
        width: 20,
        height: 3,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      const SizedBox(width: 8),
      Text(label, style: const TextStyle(fontSize: 12)),
    ],
  );
}

// ── Data holder ───────────────────────────────────────────────────────────────

class _SliceData {
  final PeriodSlice slice;
  final List<Transaction> list;
  final double income, expense;

  // Transfers only move money between the user's own accounts.
  _SliceData(this.slice, this.list)
    : income = _total(list, 'income'),
      expense = _total(list, 'expense');

  static double _total(List<Transaction> list, String type) =>
      list.where((t) => t.type == type).fold(0.0, (sum, t) => sum + t.amount);
}

class _CatReportEntry {
  final Category cat;
  final double expTotal;
  final List<Transaction> expList;
  final double incTotal;
  final List<Transaction> incList;

  _CatReportEntry({
    required this.cat,
    required this.expTotal,
    required this.expList,
    required this.incTotal,
    required this.incList,
  });
}

// ── Summary card ──────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  final String label;
  final double income;
  final double expense;
  final int count;
  final String currency;

  const _SummaryCard({
    required this.label,
    required this.income,
    required this.expense,
    required this.count,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final balance = income - expense;
    return GradientHeroCard(
      label: '${label.toUpperCase()} · $count TXN${count == 1 ? '' : 'S'}',
      icon: Icons.receipt_long_outlined,
      amount: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          '${balance >= 0 ? '' : '-'}${formatMoney(balance.abs(), currency)}',
        ),
      ),
      footer: [
        Expanded(child: _stat('Income', income)),
        Container(
          width: 1,
          height: 30,
          color: Colors.white.withValues(alpha: 0.2),
        ),
        Expanded(child: _stat('Expense', expense)),
      ],
    );
  }

  Widget _stat(String label, double amount) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.8),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatMoney(amount, currency, decimals: 0),
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Section header ────────────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final double total;
  final String currency;

  const _SectionHeader({
    required this.title,
    required this.icon,
    required this.color,
    required this.total,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            formatMoney(total, currency, decimals: 0),
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

// ── Category card (tappable) ──────────────────────────────────────────────────

class _CategoryCard extends StatelessWidget {
  final Category cat;
  final String name;
  final double total;
  final int count;
  final double pct;
  final String currency;
  final double? budgetLimit;
  final VoidCallback? onTap;
  final bool isIncome;

  /// Replaces the category's icon.
  final IconData? icon;

  /// The tags of these transactions (or a tag's categories) and their totals.
  final List<MapEntry<String, double>> breakdown;
  final ValueChanged<String>? onBreakdownTap;

  const _CategoryCard({
    required this.cat,
    required this.name,
    required this.total,
    required this.count,
    required this.pct,
    required this.currency,
    this.budgetLimit,
    this.onTap,
    this.isIncome = false,
    this.icon,
    this.breakdown = const [],
    this.onBreakdownTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = cat.colorData;
    final isEmpty = count == 0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: color.withValues(alpha: isEmpty ? 0.1 : 0.25),
            width: 1.5,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(icon ?? cat.iconData, color: color, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          Text(
                            '$count transaction${count != 1 ? 's' : ''}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey[500],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          formatMoney(total, currency, decimals: 0),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: color,
                          ),
                        ),
                        if (!isEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${pct.toStringAsFixed(1)}%',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: color,
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (onTap != null) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.chevron_right,
                        color: Colors.grey[400],
                        size: 18,
                      ),
                    ],
                  ],
                ),
                if (!isEmpty) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: pct / 100,
                      backgroundColor: color.withValues(alpha: 0.1),
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                      minHeight: 5,
                    ),
                  ),
                ],
                if (breakdown.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final e in breakdown)
                        ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            '${e.key} ${formatMoney(e.value, currency, decimals: 0)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          onPressed: onBreakdownTap == null
                              ? null
                              : () => onBreakdownTap!(e.key),
                        ),
                    ],
                  ),
                ],
                if (budgetLimit != null && budgetLimit! > 0) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      Text(
                        'Budget: ${formatMoney(budgetLimit!, currency, decimals: 0)}',
                        style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                      ),
                      Text(
                        total > budgetLimit!
                            ? 'Over budget!'
                            : '${formatMoney(budgetLimit! - total, currency, decimals: 0)} left',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: total > budgetLimit!
                              ? const Color(0xFFE11D48)
                              : const Color(0xFF16A34A),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (total / budgetLimit!).clamp(0.0, 1.0),
                      backgroundColor: Colors.grey.withValues(alpha: 0.15),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        total > budgetLimit!
                            ? const Color(0xFFE11D48)
                            : total / budgetLimit! > 0.7
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF16A34A),
                      ),
                      minHeight: 4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Day, week or month tile ───────────────────────────────────────────────────

class _SliceTile extends StatelessWidget {
  final _SliceData data;
  final String currency;
  final VoidCallback onTap;

  const _SliceTile({
    required this.data,
    required this.currency,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final _SliceData(:income, :expense) = data;
    final count = data.list.length;
    final net = income - expense;
    final netColor = net >= 0
        ? const Color(0xFF16A34A)
        : const Color(0xFFE11D48);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 46,
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    data.slice.label,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$count transaction${count == 1 ? '' : 's'}',
                      style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                    ),
                    const SizedBox(height: 2),
                    Wrap(
                      spacing: 8,
                      children: [
                        Text(
                          '↓${formatMoney(income, currency, decimals: 0)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF16A34A),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '↑${formatMoney(expense, currency, decimals: 0)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFFE11D48),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Text(
                '${net >= 0 ? '+' : ''}${formatMoney(net, currency, decimals: 0)}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: netColor,
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.chevron_right, color: Colors.grey[400], size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Transaction tile ──────────────────────────────────────────────────────────

class _TxnTile extends StatelessWidget {
  final Transaction t;
  final Color color;
  final String currency;

  final VoidCallback onTap;

  const _TxnTile({
    required this.t,
    required this.color,
    required this.currency,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isIncome = t.type == 'income';
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: color.withValues(alpha: 0.2), width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  isIncome ? Icons.arrow_downward : Icons.arrow_upward,
                  color: color,
                  size: 16,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      DateFormat('dd MMM yyyy, hh:mm a').format(t.date),
                      style: TextStyle(fontSize: 10, color: Colors.grey[500]),
                    ),
                    if (t.labels.isNotEmpty)
                      Text(
                        t.labels.join(' · '),
                        style: TextStyle(fontSize: 10, color: Colors.grey[500]),
                      ),
                    if (t.notes != null && t.notes!.isNotEmpty)
                      Text(
                        t.notes!,
                        style: TextStyle(
                          fontSize: 10,
                          color: Colors.grey[400],
                          fontStyle: FontStyle.italic,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${isIncome ? '+' : '-'}${formatMoney(t.amount, currency)}',
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: Colors.grey[400]),
            ],
          ),
        ),
      ),
    );
  }
}
