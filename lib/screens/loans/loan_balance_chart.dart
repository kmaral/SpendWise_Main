import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../utils/loan_math.dart';
import '../../utils/money_format.dart';

/// What is still owed after each EMI, and how that changes [withExtra].
class LoanBalanceChart extends StatelessWidget {
  final double balance;
  final LoanPlan now;
  final LoanPlan? withExtra;

  /// Paid today, before the first EMI.
  final double once;
  final DateTime nextEmi;
  final String currency;

  const LoanBalanceChart({
    super.key,
    required this.balance,
    required this.now,
    required this.withExtra,
    required this.once,
    required this.nextEmi,
    required this.currency,
  });

  /// The balance after [month] EMIs.
  double _left(LoanPlan plan, int month, double start) => month == 0
      ? start
      : month > plan.length
      ? 0
      : plan.months[month - 1].balance;

  String _date(int month) => month == 0
      ? 'Today'
      : DateFormat('MMM yyyy').format(addMonths(nextEmi, month - 1));

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ink = cs.onSurface.withValues(alpha: 0.65);
    final extra = withExtra;
    final months = now.length;
    // About four labels, on whole years when the loan is long enough.
    final step = months > 48 ? (months / 48).ceil() * 12 : (months / 4).ceil();

    LineChartBarData line(
      LoanPlan plan,
      double start,
      Color color, {
      bool dashed = false,
    }) => LineChartBarData(
      spots: [
        for (var m = 0; m <= plan.length; m++)
          FlSpot(m.toDouble(), _left(plan, m, start)),
      ],
      color: color,
      barWidth: 2,
      isStrokeCapRound: true,
      dashArray: dashed ? [6, 4] : null,
      dotData: const FlDotData(show: false),
      belowBarData: BarAreaData(
        show: !dashed,
        color: color.withValues(alpha: 0.1),
      ),
    );

    // Compared with an extra payment, the plan as it is now is the backdrop.
    final lines = [
      line(
        now,
        balance,
        extra == null ? cs.primary : ink,
        dashed: extra != null,
      ),
      if (extra != null)
        line(extra, (balance - once).clamp(0, balance), cs.primary),
    ];

    Widget axisText(String text) => Text(
      text,
      style: TextStyle(fontSize: 10, color: ink),
      textScaler: TextScaler.noScaling,
    );
    const hidden = AxisTitles(sideTitles: SideTitles(showTitles: false));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 210,
          child: LineChart(
            // Follows the typing at once instead of sliding behind it.
            duration: Duration.zero,
            LineChartData(
              minX: 0,
              maxX: months.toDouble(),
              minY: 0,
              gridData: FlGridData(
                drawVerticalLine: false,
                getDrawingHorizontalLine: (_) => FlLine(
                  color: cs.onSurface.withValues(alpha: 0.1),
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                topTitles: hidden,
                rightTitles: hidden,
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 52,
                    maxIncluded: false,
                    getTitlesWidget: (value, _) =>
                        axisText(formatMoney(value, currency, compact: true)),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 24,
                    interval: step.toDouble(),
                    maxIncluded: false,
                    getTitlesWidget: (value, meta) => SideTitleWidget(
                      meta: meta,
                      child: axisText(
                        value == 0
                            ? 'Today'
                            : DateFormat(
                                'MMM yy',
                              ).format(addMonths(nextEmi, value.toInt() - 1)),
                      ),
                    ),
                  ),
                ),
              ),
              lineTouchData: LineTouchData(
                getTouchedSpotIndicator: (_, spots) => [
                  for (final _ in spots)
                    TouchedSpotIndicatorData(
                      FlLine(color: ink, strokeWidth: 1),
                      const FlDotData(show: false),
                    ),
                ],
                touchTooltipData: LineTouchTooltipData(
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  getTooltipColor: (_) => cs.inverseSurface,
                  getTooltipItems: (spots) {
                    // All of it goes on the first line's entry, so the end
                    // of the shorter loan still shows, as 0.
                    final month = spots.first.x.toInt();
                    String money(double v) =>
                        formatMoney(v, currency, decimals: 0);
                    final text = [
                      _date(month),
                      '${extra == null ? 'Left' : 'Now'}: '
                          '${money(_left(now, month, balance))}',
                      if (extra != null)
                        'With extra: ${money(_left(extra, month, (balance - once).clamp(0, balance)))}',
                    ].join('\n');
                    return [
                      for (var i = 0; i < spots.length; i++)
                        i > 0
                            ? null
                            : LineTooltipItem(
                                text,
                                TextStyle(
                                  color: cs.onInverseSurface,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                    ];
                  },
                ),
              ),
              lineBarsData: lines,
            ),
          ),
        ),
        if (extra != null) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 20,
            runSpacing: 4,
            children: [
              _Key('Now', ink, dashed: true),
              _Key('With extra', cs.primary),
            ],
          ),
        ],
      ],
    );
  }
}

class _Key extends StatelessWidget {
  final String label;
  final Color color;
  final bool dashed;

  const _Key(this.label, this.color, {this.dashed = false});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < (dashed ? 2 : 1); i++)
        Container(
          width: dashed ? 8 : 20,
          height: 2,
          margin: EdgeInsets.only(right: dashed && i == 0 ? 4 : 0),
          color: color,
        ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 12)),
    ],
  );
}
