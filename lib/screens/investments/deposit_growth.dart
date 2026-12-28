import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../theme/app_colors.dart';
import '../../utils/deposit_math.dart';
import '../../utils/money_format.dart';

/// What an FD or RD pays at maturity, and how it grows until then.
class DepositGrowth extends StatelessWidget {
  final Deposit deposit;
  final String currency;

  const DepositGrowth({
    super.key,
    required this.deposit,
    required this.currency,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final green = AppColors.income(context);
    final today = DateTime.now();
    String money(double v) => formatMoney(v, currency, decimals: 0);

    Widget line(String label, String value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            flex: 5,
            child: Text(
              label,
              style: TextStyle(fontWeight: strong ? FontWeight.w800 : null),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
                color: strong ? green : null,
              ),
            ),
          ),
        ],
      ),
    );

    Widget cells(List<String> texts, {bool header = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          for (final (i, text) in texts.indexed)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: i == 0
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: header ? FontWeight.w700 : FontWeight.w500,
                      color: header
                          ? cs.onSurface.withValues(alpha: 0.65)
                          : null,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    // An FD's never changes unless something was added.
    final showPutIn = deposit.recurring || deposit.added.isNotEmpty;
    final matured = !deposit.maturity.isAfter(today);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: green.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: green.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          line('Maturity amount', money(deposit.maturityValue), strong: true),
          line(
            deposit.recurring
                ? 'You put in (${deposit.payments} months)'
                : 'You put in',
            money(deposit.totalInvested),
          ),
          if (deposit.totalAdded > 0)
            line('Of which added later', money(deposit.totalAdded)),
          line('Interest by maturity', money(deposit.totalInterest)),
          if (!matured) line('Worth today', money(deposit.valueOn(today))),
          const SizedBox(height: 4),
          Text(
            "Before tax. Your bank's figure can differ slightly.",
            style: TextStyle(
              fontSize: 11,
              color: cs.onSurface.withValues(alpha: 0.65),
            ),
          ),
          Material(
            color: Colors.transparent,
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              title: Text(
                '${deposit.compounding.label} growth',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              children: [
                cells([
                  'Date',
                  if (showPutIn) 'Put in',
                  'Interest',
                  'Value',
                ], header: true),
                for (final row in deposit.rows)
                  cells([
                    DateFormat('dd MMM yy').format(row.date),
                    if (showPutIn) money(row.invested),
                    money(row.interest),
                    money(row.value),
                  ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
