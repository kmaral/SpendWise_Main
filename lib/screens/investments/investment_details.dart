import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/investment.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/details_sheet.dart';
import '../../widgets/glass_card.dart' show percent;
import '../../widgets/soft_panel.dart';
import 'deposit_growth.dart';
import 'investment_groups.dart';
import 'portfolio_card.dart';

/// What can be done with an investment from its details.
enum InvestmentAction {
  addAmount('Add Amount', Icons.add),
  edit('Edit', Icons.edit_outlined),
  buyAgain('Buy again', Icons.playlist_add),
  copy('Copy', Icons.copy),
  delete('Delete', Icons.delete_outline);

  const InvestmentAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Shows everything known about [investment]. Returns what was chosen to do
/// with it. [portfolio] is what everything held is worth.
Future<InvestmentAction?> showInvestmentDetails(
  BuildContext context,
  Investment investment,
  String currency, {
  required double portfolio,
}) => _Details(investment, currency, portfolio).sheet(context).show(context);

class _Details {
  final Investment investment;
  final String currency;
  final double portfolio;

  const _Details(this.investment, this.currency, this.portfolio);

  static final _day = DateFormat('dd MMM yyyy');
  static final _count = NumberFormat('#,##0.########', 'en_US');

  String _money(double v, [int decimals = 0]) =>
      formatMoney(v, currency, decimals: decimals);

  /// Everything filled in that the header doesn't already say.
  List<(String, String?)> get _facts {
    final i = investment;
    final isFund = InvestmentGrouping.isFund(i);
    final isTraded = i.type == 'stocks' || i.type == 'crypto';
    final isDeposit = i.type == 'fd' || i.type == 'rd';
    final maturity = i.maturityDate;
    bool has(num? n) => n != null && n > 0;
    return [
      ('Invested', _money(i.investedAmount)),
      if (i.added.isNotEmpty) ('Added later', _money(i.totalAdded)),
      if (portfolio > 0 && i.currentValue > 0)
        ('Of all investments', percent(i.currentValue / portfolio)),
      (isTraded ? 'Bought on' : 'Started on', _day.format(i.startDate)),
      if (maturity != null) ...[
        ('Matures on', _day.format(maturity)),
        ('Time left', timeLeft(maturity, DateTime.now())),
      ],
      if (isDeposit && has(i.interestRate)) ...[
        ('Interest rate', '${editableNumber(i.interestRate)}% a year'),
        ('Interest is added', i.compounding.label),
      ],
      if ((i.type == 'sip' || i.type == 'rd') && has(i.sipAmount))
        (
          i.type == 'sip' ? 'Monthly SIP' : 'Monthly deposit',
          _money(i.sipAmount!),
        ),
      if (i.type == 'sip') ...[
        if (has(i.sipDate))
          ('Deducted on', 'the ${InvestmentRow.ordinal(i.sipDate!)}'),
        ('SIP status', i.isSipActive ? 'Active' : 'Paused'),
      ],
      if (isFund) ...[
        // Below the name already when there is no broker.
        if ((i.heldWith?.trim() ?? '').isNotEmpty) ('Fund house', i.fundName),
        ('Folio number', i.folioNumber),
      ],
      if (isTraded) ('Ticker symbol', i.symbol),
      if ((isFund || isTraded) && has(i.units))
        (isFund ? 'Units' : 'Quantity', _count.format(i.units)),
      if (isFund && has(i.nav)) ('NAV', _money(i.nav!, 2)),
      if (isTraded && has(i.avgBuyPrice))
        ('Average buy price', _money(i.avgBuyPrice!, 2)),
    ];
  }

  DetailsSheet<InvestmentAction> sheet(BuildContext context) {
    final i = investment;
    final meta = InvestmentMeta.of(i.type);
    final holder = InvestmentGrouping.holderOf(i);
    final notes = i.notes?.trim() ?? '';
    return DetailsSheet(
      kind: meta.label,
      logo: BrandLogo(
        Brands.named(holder),
        icon: meta.icon,
        color: meta.color,
        size: 48,
      ),
      title: i.name,
      subtitle: holder,
      amount: _money(i.currentValue),
      note: gainText(i.gainLoss, i.gainLossPct, currency),
      noteColor: i.isPositive
          ? AppColors.income(context)
          : AppColors.expense(context),
      facts: _facts,
      more: [
        if (i.deposit case final deposit?) ...[
          const SizedBox(height: 12),
          DepositGrowth(deposit: deposit, currency: currency),
        ],
        if (i.added.isNotEmpty) ...[
          DetailsSheet.heading('Extra amounts'),
          for (final a in i.added.reversed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      [
                        _day.format(a.date),
                        if ((a.units ?? 0) > 0)
                          '${_count.format(a.units)} units',
                      ].join(' · '),
                      style: fadedText(context, size: 13),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '+${_money(a.amount)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
        ],
        if (notes.isNotEmpty) ...[DetailsSheet.heading('Notes'), Text(notes)],
      ],
      actions: [
        for (final a in InvestmentAction.values)
          // These are topped up rather than bought again; Copy starts another.
          if (a != InvestmentAction.buyAgain ||
              !const {'fd', 'rd', 'ppf', 'nps'}.contains(i.type))
            (
              value: a,
              label: a.label,
              icon: a.icon,
              danger: a == InvestmentAction.delete,
            ),
      ],
    );
  }
}
