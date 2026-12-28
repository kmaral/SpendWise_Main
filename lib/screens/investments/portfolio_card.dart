import 'package:flutter/material.dart';

import '../../models/investment.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../widgets/glass_card.dart';
import 'investment_groups.dart';

/// What the investments shown are worth, and how the whole portfolio is
/// spread over the kinds of investment.
class PortfolioCard extends StatelessWidget {
  final String label;
  final List<Investment> shown;

  /// Everything held, to say how much of it [shown] is.
  final List<Investment> all;
  final String currency;

  const PortfolioCard({
    super.key,
    required this.label,
    required this.shown,
    required this.all,
    required this.currency,
  });

  static const _others = Color(0xFF5B5670);

  /// This many kinds are named; smaller ones are put together.
  static const _named = 4;

  @override
  Widget build(BuildContext context) {
    final value = shown.fold(0.0, (s, i) => s + i.currentValue);
    final invested = shown.fold(0.0, (s, i) => s + i.investedAmount);
    final gain = value - invested;
    final pct = invested > 0 ? gain / invested * 100 : 0.0;
    return GlassCard(
      label: label,
      count: '${shown.length} holding${shown.length == 1 ? '' : 's'}',
      amount: formatMoney(value, currency, decimals: 0),
      note: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          Text(
            gainText(gain, pct, currency),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: gain >= 0 ? AppColors.incomeDark : AppColors.expenseDark,
            ),
          ),
          Text(
            'Invested ${formatMoney(invested, currency, decimals: 0)}',
            style: GlassCard.faded,
          ),
        ],
      ),
      parts: _parts(),
    );
  }

  /// The largest kinds shown, always in the same order, then whatever is left
  /// of the portfolio.
  List<SharePart> _parts() {
    final total = all.fold(0.0, (s, i) => s + i.currentValue);
    if (total <= 0) return const [];
    final byKind = <String, double>{};
    for (final i in shown) {
      byKind[i.type] = (byKind[i.type] ?? 0) + i.currentValue;
    }
    byKind.removeWhere((_, v) => v <= 0);
    final largest = byKind.keys.toList()
      ..sort((a, b) => byKind[b]!.compareTo(byKind[a]!));
    // One more is named rather than being the only one of the "others".
    final named = largest.length == _named + 1
        ? [...largest]
        : largest.take(_named).toList();
    final others = largest
        .skip(named.length)
        .fold(0.0, (s, k) => s + byKind[k]!);
    final rest = total - byKind.values.fold(0.0, (s, v) => s + v);
    final order = InvestmentMeta.barOrder;
    named.sort((a, b) => order.indexOf(a).compareTo(order.indexOf(b)));
    return [
      for (final k in named)
        (
          label: InvestmentMeta.of(k).label,
          share: byKind[k]! / total,
          color: InvestmentMeta.of(k).onDark,
        ),
      if (others > 0) (label: 'Others', share: others / total, color: _others),
      // Half a rupee is rounding, not a holding.
      if (rest > 0.5)
        (label: 'Not shown', share: rest / total, color: GlassCard.rest),
    ];
  }
}

/// Such as "+₹1,200 (12.0%)".
String gainText(double gain, double pct, String currency) =>
    '${gain >= 0 ? '+' : '-'}${formatMoney(gain.abs(), currency, decimals: 0)}'
    ' (${pct.abs().toStringAsFixed(1)}%)';
