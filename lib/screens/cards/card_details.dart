import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/details_sheet.dart';
import '../../widgets/soft_panel.dart';
import '../transactions/statement_screen.dart';
import 'cards_screens.dart';

/// Green while there is plenty of credit left, red when it is nearly used up.
Color creditColor(BuildContext context, CreditCard card) =>
    card.utilizationPercent > 90
    ? AppColors.expense(context)
    : card.utilizationPercent > 70
    ? AppColors.warning(context)
    : AppColors.income(context);

/// Such as "•••• 4321"; null without a number.
String? lastDigits(String? number) {
  final digits = number?.replaceAll(RegExp(r'\s'), '') ?? '';
  return digits.length < 4
      ? null
      : '•••• ${digits.substring(digits.length - 4)}';
}

/// How far off [date] is, such as "in 5 days".
String daysUntil(DateTime date, DateTime today) {
  final days = DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  return switch (days) {
    0 => 'today',
    1 => 'tomorrow',
    -1 => '1 day ago',
    < 0 => '${-days} days ago',
    _ => 'in $days days',
  };
}

/// A credit card in short, wherever cards are listed.
class CreditCardRow extends StatelessWidget {
  final CreditCard card;
  final String currency;
  final VoidCallback onTap;
  final Widget? below;

  /// Whether to say which bank it is from; not below a heading that does.
  final bool showBank;

  const CreditCardRow({
    super.key,
    required this.card,
    required this.currency,
    required this.onTap,
    this.below,
    this.showBank = true,
  });

  @override
  Widget build(BuildContext context) {
    final owes = card.outstanding > 0;
    final bank = card.bank?.trim() ?? '';
    final due = DateFormat('d MMM').format(card.dueDate);
    return SoftRow(
      logo: BrandLogo(
        Brands.ofCard(card),
        icon: Icons.credit_card,
        color: const Color(0xFF9C27B0),
        size: 42,
      ),
      title: card.name,
      caption: [
        if (showBank && bank.isNotEmpty && bank != card.name) bank,
        ?lastDigits(card.cardNumber),
        if (!card.isActive)
          '${card.status[0].toUpperCase()}${card.status.substring(1)}'
        else if (!owes)
          'Nothing to pay'
        else if (!card.isOverdue)
          'Due $due',
      ].join(' · '),
      alert: card.isOverdue ? 'Overdue since $due' : null,
      progress: card.utilizationPercent / 100,
      progressColor: creditColor(context, card),
      amount: AmountAndNote(
        formatMoney(card.outstanding, currency, decimals: 0),
        note: '${card.utilizationPercent.toStringAsFixed(0)}% used',
      ),
      below: below,
      onTap: onTap,
    );
  }
}

enum _CardAction { transactions, edit, copy }

/// Shows everything known about [card], and opens it to edit or copy when
/// asked. Returns whether it may have changed.
Future<bool> openCreditCard(
  BuildContext context,
  CreditCard card,
  String currency,
) async {
  String money(double v) => formatMoney(v, currency);
  final today = DateTime.now();
  final action = await DetailsSheet<_CardAction>(
    kind: 'Credit card',
    logo: BrandLogo(
      Brands.ofCard(card),
      icon: Icons.credit_card,
      color: const Color(0xFF9C27B0),
      size: 48,
    ),
    title: card.name,
    subtitle: card.bank == card.name ? null : card.bank,
    amount: money(card.outstanding),
    note: card.isOverdue ? 'Overdue' : 'To pay',
    noteColor: card.isOverdue ? AppColors.expense(context) : null,
    facts: [
      ('Available', money(card.available)),
      ('Credit limit', money(card.creditLimit)),
      ('Used', '${card.utilizationPercent.toStringAsFixed(1)}%'),
      ('Minimum due', card.minimumDue > 0 ? money(card.minimumDue) : null),
      (
        'Due date',
        '${DateFormat('dd MMM yyyy').format(card.dueDate)}'
            '${card.outstanding > 0 ? ' (${daysUntil(card.dueDate, today)})' : ''}',
      ),
      (
        'Billing cycle',
        card.billingCycle > 1 ? '${card.billingCycle} days' : null,
      ),
      ('Card number', lastDigits(card.cardNumber)),
      ('Reward points', card.rewardPoints > 0 ? '${card.rewardPoints}' : null),
      ('Status', card.isActive ? 'Active' : card.status),
    ],
    actions: const [
      (
        value: _CardAction.transactions,
        label: 'Transactions',
        icon: Icons.receipt_long_outlined,
        danger: false,
      ),
      (
        value: _CardAction.edit,
        label: 'Edit',
        icon: Icons.edit_outlined,
        danger: false,
      ),
      (value: _CardAction.copy, label: 'Copy', icon: Icons.copy, danger: false),
    ],
  ).show(context);
  if (action == null || !context.mounted) return false;
  await Navigator.push<Object?>(
    context,
    MaterialPageRoute<Object?>(
      builder: (_) => action == _CardAction.transactions
          ? StatementScreen(accountId: 'card_${card.id}', currency: currency)
          : action == _CardAction.edit
          ? EditCreditCardScreen(card: card, currency: currency)
          : AddCreditCardScreen(currency: currency, copyFrom: card),
    ),
  );
  return true;
}
