import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/models.dart';

class ReportsScreen extends StatefulWidget {
  final List<Transaction> transactions;
  final List<Category> categories;
  final String currency;

  const ReportsScreen({
    super.key,
    required this.transactions,
    required this.categories,
    required this.currency,
  });

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _reportType = 'monthly';
  DateTime _selectedDate = DateTime.now();
  int _touchedExpPieIndex = -1;
  String _yearlyChartType = 'bar';

  static const List<Color> _expensePieColors = [
    Color(0xFF3B82F6),
    Color(0xFFEF4444),
    Color(0xFFF59E0B),
    Color(0xFF10B981),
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
        _buildHeader(context),
        Expanded(
          child: _reportType == 'monthly'
              ? _buildMonthlyReport()
              : _reportType == 'yearly'
              ? _buildYearlyReport()
              : _buildCategoryReport(),
        ),
      ],
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────────

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'monthly',
                icon: Icon(Icons.calendar_view_month, size: 15),
                label: Text('Monthly'),
              ),
              ButtonSegment(
                value: 'yearly',
                icon: Icon(Icons.bar_chart, size: 15),
                label: Text('Yearly'),
              ),
              ButtonSegment(
                value: 'category',
                icon: Icon(Icons.category_outlined, size: 15),
                label: Text('Category'),
              ),
            ],
            selected: {_reportType},
            onSelectionChanged: (v) => setState(() => _reportType = v.first),
          ),
          const SizedBox(height: 10),
          InkWell(
            onTap: () async {
              if (_reportType == 'yearly') {
                final d = await _showYearPicker(context, _selectedDate);
                if (d != null) setState(() => _selectedDate = d);
              } else {
                final d = await _showMonthYearPicker(context, _selectedDate);
                if (d != null) setState(() => _selectedDate = d);
              }
            },
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.calendar_month,
                    size: 16,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _reportType == 'yearly'
                        ? _selectedDate.year.toString()
                        : DateFormat('MMMM yyyy').format(_selectedDate),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.arrow_drop_down,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Monthly ───────────────────────────────────────────────────────────────────

  Widget _buildMonthlyReport() {
    final monthTrans = widget.transactions
        .where(
          (t) =>
              t.date.year == _selectedDate.year &&
              t.date.month == _selectedDate.month,
        )
        .toList();

    final income = monthTrans
        .where((t) => t.type == 'income')
        .fold(0.0, (s, t) => s + t.amount);
    final expense = monthTrans
        .where((t) => t.type == 'expense')
        .fold(0.0, (s, t) => s + t.amount);

    final expCatMap = <String, List<Transaction>>{};
    for (var t in monthTrans.where((t) => t.type == 'expense')) {
      expCatMap.putIfAbsent(t.category, () => []).add(t);
    }
    final sortedExp = expCatMap.entries.toList()
      ..sort((a, b) => _sum(b.value).compareTo(_sum(a.value)));

    final incCatMap = <String, List<Transaction>>{};
    for (var t in monthTrans.where((t) => t.type == 'income')) {
      incCatMap.putIfAbsent(t.category, () => []).add(t);
    }
    final sortedInc = incCatMap.entries.toList()
      ..sort((a, b) => _sum(b.value).compareTo(_sum(a.value)));

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _SummaryCard(
          label: DateFormat('MMMM yyyy').format(_selectedDate),
          income: income,
          expense: expense,
          count: monthTrans.length,
          currency: widget.currency,
        ),
        const SizedBox(height: 16),

        if (sortedExp.isNotEmpty) ...[
          _buildExpensePieChart(sortedExp, expense),
          const SizedBox(height: 20),
        ],

        if (sortedInc.isNotEmpty) ...[
          _SectionHeader(
            title: 'Income Sources',
            icon: Icons.trending_up,
            color: const Color(0xFF10B981),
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

        if (monthTrans.isEmpty)
          Padding(
            padding: const EdgeInsets.all(40),
            child: Column(
              children: [
                Icon(
                  Icons.receipt_long_outlined,
                  size: 64,
                  color: Colors.grey[400],
                ),
                const SizedBox(height: 16),
                Text(
                  'No transactions this month',
                  style: TextStyle(fontSize: 16, color: Colors.grey[600]),
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ── Yearly ────────────────────────────────────────────────────────────────────

  Widget _buildYearlyReport() {
    final yearTrans = widget.transactions
        .where((t) => t.date.year == _selectedDate.year)
        .toList();

    final monthly = <int, _MonthData>{};
    for (var i = 1; i <= 12; i++) {
      monthly[i] = _MonthData();
    }
    for (var t in yearTrans) {
      final m = monthly[t.date.month]!;
      if (t.type == 'income') {
        m.income += t.amount;
      } else {
        m.expense += t.amount;
      }
      m.list.add(t);
    }

    final totalIncome = yearTrans
        .where((t) => t.type == 'income')
        .fold(0.0, (s, t) => s + t.amount);
    final totalExpense = yearTrans
        .where((t) => t.type == 'expense')
        .fold(0.0, (s, t) => s + t.amount);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        // _SummaryCard(
        //   label: _selectedDate.year.toString(),
        //   income: totalIncome,
        //   expense: totalExpense,
        //   count: yearTrans.length,
        //   currency: widget.currency,
        // ),
        // const SizedBox(height: 16),

        // Chart card with bar / line toggle
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: Theme.of(
                context,
              ).colorScheme.outline.withValues(alpha: 0.2),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Monthly Trend',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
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
                  child: _yearlyChartType == 'bar'
                      ? _buildYearlyBarChart(monthly)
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
                                    if (idx < 1 || idx > 12) {
                                      return const SizedBox.shrink();
                                    }
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(
                                        DateFormat.MMM().format(
                                          DateTime(0, idx),
                                        ),
                                        style: const TextStyle(fontSize: 9),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              leftTitles: const AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  reservedSize: 40,
                                ),
                              ),
                              topTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                              rightTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                            ),
                            borderData: FlBorderData(show: false),
                            lineBarsData: [
                              _lineBar(monthly, isIncome: true),
                              _lineBar(monthly, isIncome: false),
                            ],
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _legend(const Color(0xFF10B981), 'Income'),
                    const SizedBox(width: 24),
                    _legend(const Color(0xFFEF4444), 'Expense'),
                  ],
                ),
                if (_yearlyChartType == 'bar') ...[
                  const SizedBox(height: 6),
                  Center(
                    child: Text(
                      'Tap a bar to see month details',
                      style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Month-by-month breakdown
        Text(
          'Month by Month',
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        ...List.generate(12, (i) {
          final m = i + 1;
          final data = monthly[m]!;
          if (data.list.isEmpty) return const SizedBox.shrink();
          final name = DateFormat(
            'MMMM',
          ).format(DateTime(_selectedDate.year, m));
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _MonthTile(
              month: name,
              income: data.income,
              expense: data.expense,
              count: data.list.length,
              currency: widget.currency,
              onTap: () => _showMonthSheet(
                context,
                name,
                data.income,
                data.expense,
                data.list,
              ),
            ),
          );
        }),
      ],
    );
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
                Text(
                  'Expense Breakdown',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Spacer(),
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
                    final cat = _findCat(e.key);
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

  // ── Bar chart (yearly monthly comparison) ─────────────────────────────────────

  Widget _buildYearlyBarChart(Map<int, _MonthData> monthly) {
    return BarChart(
      BarChartData(
        barTouchData: BarTouchData(
          touchTooltipData: BarTouchTooltipData(
            getTooltipColor: (_) => Colors.blueGrey.shade800,
            getTooltipItem: (group, groupIndex, rod, rodIndex) {
              return BarTooltipItem(
                '${rodIndex == 0 ? 'Income' : 'Expense'}\n'
                '${widget.currency}${rod.toY.toStringAsFixed(0)}',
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
              final monthNum = response!.spot!.touchedBarGroup.x;
              final data = monthly[monthNum];
              if (data != null && data.list.isNotEmpty) {
                final name = DateFormat(
                  'MMMM',
                ).format(DateTime(_selectedDate.year, monthNum));
                _showMonthSheet(
                  context,
                  name,
                  data.income,
                  data.expense,
                  data.list,
                );
              }
            }
          },
        ),
        titlesData: FlTitlesData(
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (value, meta) {
                final idx = value.toInt();
                if (idx < 1 || idx > 12) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    DateFormat.MMM().format(DateTime(0, idx)),
                    style: const TextStyle(fontSize: 9),
                  ),
                );
              },
            ),
          ),
          leftTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: true, reservedSize: 40),
          ),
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
        barGroups: List.generate(12, (i) {
          final m = i + 1;
          final data = monthly[m]!;
          return BarChartGroupData(
            x: m,
            barRods: [
              BarChartRodData(
                toY: data.income,
                color: const Color(0xFF10B981),
                width: 8,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(3),
                ),
              ),
              BarChartRodData(
                toY: data.expense,
                color: const Color(0xFFEF4444),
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

  // ── Chart type toggle button ───────────────────────────────────────────────────

  Widget _chartTypeButton(IconData icon, String type) {
    final isSelected = _yearlyChartType == type;
    return GestureDetector(
      onTap: () => setState(() => _yearlyChartType = type),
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

  LineChartBarData _lineBar(
    Map<int, _MonthData> data, {
    required bool isIncome,
  }) {
    final color = isIncome ? const Color(0xFF10B981) : const Color(0xFFEF4444);
    return LineChartBarData(
      spots: data.entries
          .map(
            (e) => FlSpot(
              e.key.toDouble(),
              isIncome ? e.value.income : e.value.expense,
            ),
          )
          .toList(),
      isCurved: true,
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
    final monthTrans = widget.transactions
        .where(
          (t) =>
              t.date.year == _selectedDate.year &&
              t.date.month == _selectedDate.month,
        )
        .toList();

    final entries = widget.categories.map((cat) {
      final expTrans = monthTrans
          .where((t) => t.category == cat.name && t.type == 'expense')
          .toList();
      final incTrans = monthTrans
          .where((t) => t.category == cat.name && t.type == 'income')
          .toList();
      return _CatReportEntry(
        cat: cat,
        expTotal: _sum(expTrans),
        expList: expTrans,
        incTotal: _sum(incTrans),
        incList: incTrans,
      );
    }).toList()..sort((a, b) => b.expTotal.compareTo(a.expTotal));

    final totalExpense = entries.fold(0.0, (s, e) => s + e.expTotal);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        if (totalExpense > 0) ...[
          _SectionHeader(
            title: 'Expense by Category',
            icon: Icons.pie_chart_rounded,
            color: const Color(0xFFEF4444),
            total: totalExpense,
            currency: widget.currency,
          ),
          const SizedBox(height: 10),
        ],
        ...entries.map((e) {
          final isEmpty = e.expList.isEmpty && e.incList.isEmpty;
          return Opacity(
            opacity: isEmpty ? 0.45 : 1.0,
            child: _CategoryCard(
              cat: e.cat,
              name: e.cat.name,
              total: e.expTotal,
              count: e.expList.length,
              pct: totalExpense > 0 ? e.expTotal / totalExpense * 100 : 0,
              currency: widget.currency,
              budgetLimit: e.cat.budgetLimit,
              onTap: isEmpty
                  ? null
                  : () {
                      // Show expense transactions; if none, show income
                      final list = e.expList.isNotEmpty ? e.expList : e.incList;
                      _showCatSheet(context, e.cat.name, e.cat, list);
                    },
            ),
          );
        }),
      ],
    );
  }

  // ── Bottom sheets ─────────────────────────────────────────────────────────────

  void _showCatSheet(
    BuildContext context,
    String name,
    Category cat,
    List<Transaction> txns,
  ) {
    final sorted = List<Transaction>.from(txns)
      ..sort((a, b) => b.date.compareTo(a.date));
    final total = _sum(txns);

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
        builder: (ctx, scroll) => Column(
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
                    child: Icon(cat.iconData, color: cat.colorData, size: 22),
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
                          '${sorted.length} transactions',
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
                      '${widget.currency}${total.toStringAsFixed(0)}',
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
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showMonthSheet(
    BuildContext context,
    String monthName,
    double income,
    double expense,
    List<Transaction> txns,
  ) {
    final sorted = List<Transaction>.from(txns)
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
        builder: (ctx, scroll) => Column(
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
                          monthName,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          '${sorted.length} transactions',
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
                      const Color(0xFF10B981),
                      widget.currency,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _statChip(
                      'Expense',
                      expense,
                      const Color(0xFFEF4444),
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
                      ? const Color(0xFF10B981)
                      : const Color(0xFFEF4444);
                  return _TxnTile(t: t, color: c, currency: widget.currency);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────────

  double _sum(List<Transaction> list) => list.fold(0.0, (s, t) => s + t.amount);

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
            '$currency${amount.toStringAsFixed(0)}',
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

  Future<DateTime?> _showMonthYearPicker(
    BuildContext context,
    DateTime initial,
  ) async {
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 10),
      initialDatePickerMode: DatePickerMode.year,
    );
    if (date == null) return null;
    return DateTime(date.year, date.month, 1);
  }

  Future<DateTime?> _showYearPicker(
    BuildContext context,
    DateTime initial,
  ) async {
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(DateTime.now().year + 10),
      initialDatePickerMode: DatePickerMode.year,
    );
    if (date == null) return null;
    return DateTime(date.year);
  }
}

// ── Data holder ───────────────────────────────────────────────────────────────

class _MonthData {
  double income = 0;
  double expense = 0;
  final List<Transaction> list = [];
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
    return Card(
      //elevation: 0,
      // shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      // child: Container(
      //   decoration: BoxDecoration(
      //     gradient: LinearGradient(
      //       colors: [
      //         Theme.of(context).colorScheme.primaryContainer,
      //         Theme.of(context).colorScheme.tertiaryContainer,
      //       ],
      //       begin: Alignment.topLeft,
      //       end: Alignment.bottomRight,
      //     ),
      //     borderRadius: BorderRadius.circular(20),
      //   ),
      // padding: const EdgeInsets.all(20),
      // child: Column(
      //   children: [
      //     Text(
      //       label,
      //       style: Theme.of(
      //         context,
      //       ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
      //     ),
      //     const SizedBox(height: 14),
      //     Row(
      //       children: [
      //         Expanded(
      //           child: _chip(
      //             'Income',
      //             income,
      //             const Color(0xFF10B981),
      //             currency,
      //           ),
      //         ),
      //         const SizedBox(width: 8),
      //         Expanded(
      //           child: _chip(
      //             'Expense',
      //             expense,
      //             const Color(0xFFEF4444),
      //             currency,
      //           ),
      //         ),
      //         const SizedBox(width: 8),
      //         Expanded(
      //           child: _chip(
      //             'Balance',
      //             income - expense,
      //             const Color(0xFF3B82F6),
      //             currency,
      //           ),
      //         ),
      //       ],
      //     ),
      //     const SizedBox(height: 8),
      //     Text(
      //       '$count transactions',
      //       style: TextStyle(fontSize: 11, color: Colors.grey[600]),
      //     ),
      //   ],
      // ),
      //),
    );
  }

  Widget _chip(String label, double amount, Color color, String currency) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3), width: 1.5),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: color.withValues(alpha: 0.85),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '$currency${amount.toStringAsFixed(0)}',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: color,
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
            '$currency${total.toStringAsFixed(0)}',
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
                      child: Icon(cat.iconData, color: color, size: 20),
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
                          '$currency${total.toStringAsFixed(0)}',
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
                if (budgetLimit != null && budgetLimit! > 0) ...[
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Budget: $currency${budgetLimit!.toStringAsFixed(0)}',
                        style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                      ),
                      Text(
                        total > budgetLimit!
                            ? 'Over budget!'
                            : '$currency${(budgetLimit! - total).toStringAsFixed(0)} left',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: total > budgetLimit!
                              ? const Color(0xFFEF4444)
                              : const Color(0xFF10B981),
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
                            ? const Color(0xFFEF4444)
                            : total / budgetLimit! > 0.7
                            ? const Color(0xFFF59E0B)
                            : const Color(0xFF10B981),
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

// ── Month tile (yearly breakdown) ─────────────────────────────────────────────

class _MonthTile extends StatelessWidget {
  final String month;
  final double income;
  final double expense;
  final int count;
  final String currency;
  final VoidCallback onTap;

  const _MonthTile({
    required this.month,
    required this.income,
    required this.expense,
    required this.count,
    required this.currency,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final net = income - expense;
    final netColor = net >= 0
        ? const Color(0xFF10B981)
        : const Color(0xFFEF4444);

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
                child: Text(
                  month.substring(0, 3),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$count transactions',
                      style: TextStyle(fontSize: 11, color: Colors.grey[500]),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Text(
                          '↓$currency${income.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF10B981),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '↑$currency${expense.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFFEF4444),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Text(
                '${net >= 0 ? '+' : ''}$currency${net.toStringAsFixed(0)}',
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

  const _TxnTile({
    required this.t,
    required this.color,
    required this.currency,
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
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                  if (t.category.isNotEmpty)
                    Text(
                      t.category,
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
              '${isIncome ? '+' : '-'}$currency${t.amount.toStringAsFixed(2)}',
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
