import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../utils/online_orders.dart';
import '../../utils/repeats.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/details_sheet.dart';
import '../../widgets/online_store.dart';
import '../../widgets/soft_panel.dart';
import 'transactions_screens.dart';

/// Everything money can come from or go to, for finding what a transaction
/// refers to by id.
class MoneySources {
  final List<Account> accounts;
  final List<CreditCard> cards;
  final List<Loan> loans;
  final List<PaymentMethod> methods;

  const MoneySources({
    required this.accounts,
    required this.cards,
    required this.loans,
    required this.methods,
  });

  /// The account, card or loan with this id; null without one.
  ({String name, String? brand, IconData icon, Color color})? of(String? id) {
    if (id == null || id.isEmpty) return null;
    final brand = Brands.ofAccountId(
      id,
      accounts: accounts,
      cards: cards,
      loans: loans,
    );
    if (id.startsWith('card_')) {
      final card = cards.where((c) => 'card_${c.id}' == id).firstOrNull;
      return (
        name: card?.name ?? 'Credit card',
        brand: brand,
        icon: Icons.credit_card,
        color: const Color(0xFF9C27B0),
      );
    }
    if (id.startsWith('loan_')) {
      final loan = loans.where((l) => 'loan_${l.id}' == id).firstOrNull;
      return (
        name: loan?.name ?? 'Loan',
        brand: brand,
        icon: Icons.account_balance,
        color: const Color(0xFFFF9800),
      );
    }
    final account = accounts.where((a) => a.id == id).firstOrNull;
    return (
      name: account?.name ?? 'Unknown',
      brand: brand,
      icon: account?.icon ?? Icons.account_balance_wallet,
      color: account?.color ?? const Color(0xFF607D8B),
    );
  }

  PaymentMethod? methodOf(Transaction t) =>
      methods.where((m) => m.id == t.paymentMethodId).firstOrNull;

  String? brandOf(PaymentMethod m) =>
      Brands.ofMethod(m, accounts: accounts, cards: cards);
}

/// The category of [t]. One that was deleted or renamed after it was used gets
/// a neutral look, not another category's.
Category categoryOf(Transaction t, List<Category> categories) =>
    categories.where((c) => c.name == t.category).firstOrNull ??
    Category(id: '0', name: t.category, icon: 'Category', color: '#607D8B');

/// Such as "-₹250.00"; a transfer has no sign.
String signedAmount(Transaction t, String currency) =>
    '${switch (t.type) {
      'expense' => '-',
      'transfer' => '',
      _ => '+',
    }}${formatMoney(t.amount, currency)}';

/// Green for money coming in; money going out is the usual, and stays plain.
Color? amountColor(BuildContext context, Transaction t) => switch (t.type) {
  'expense' => null,
  'transfer' => Theme.of(context).colorScheme.primary,
  _ => AppColors.income(context),
};

/// A transaction in short: when, and what it was paid with.
class TransactionRow extends StatelessWidget {
  final Transaction transaction;
  final Category category;
  final MoneySources sources;
  final String currency;
  final VoidCallback onTap;

  /// Shown instead of the plain amount.
  final AmountAndNote? amount;

  /// The account whose page this is on, which needn't be said again.
  final String? on;

  const TransactionRow({
    super.key,
    required this.transaction,
    required this.category,
    required this.sources,
    required this.currency,
    required this.onTap,
    this.amount,
    this.on,
  });

  @override
  Widget build(BuildContext context) {
    final t = transaction;
    final style = fadedText(context);
    Widget source(String name, String? brand, IconData icon, Color color) =>
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            BrandLogo.small(brand, icon: icon, color: color, size: 15),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          ],
        );
    final from = t.accountId == on ? null : sources.of(t.accountId);
    final to = t.type == 'transfer' && t.toAccountId != on
        ? sources.of(t.toAccountId)
        : null;
    final method = sources.methodOf(t);
    return SoftRow(
      logo: TransactionLogo(t, category: category),
      title: t.title,
      amount:
          amount ??
          AmountAndNote(
            signedAmount(t, currency),
            amountColor: amountColor(context, t),
          ),
      onTap: onTap,
      below: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Wrap(
          spacing: 8,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(DateFormat('hh:mm a').format(t.date), style: style),
            if (from != null)
              source(from.name, from.brand, from.icon, from.color),
            if (to != null) ...[
              Icon(Icons.arrow_forward, size: 13, color: style.color),
              source(to.name, to.brand, to.icon, to.color),
            ],
            if (method != null)
              source(
                method.name,
                sources.brandOf(method),
                method.icon,
                method.color,
              ),
          ],
        ),
      ),
    );
  }
}

enum _TransactionAction { category, edit, copy }

/// Shows everything known about [t], and opens it to edit or copy when asked.
/// Returns whether it may have changed.
///
/// [message] is the bank message it was imported from. With [chooseCategory]
/// that is offered first; it looks after its own changes.
Future<bool> openTransaction(
  BuildContext context,
  Transaction t, {
  required Category category,
  required List<Category> categories,
  required MoneySources sources,
  required String currency,
  String? message,
  Future<void> Function()? chooseCategory,
}) async {
  final method = sources.methodOf(t);
  final transfer = t.type == 'transfer';
  final notes = t.notes?.trim() ?? '';
  final action = await DetailsSheet<_TransactionAction>(
    kind: switch (t.type) {
      'income' => 'Income',
      'transfer' => 'Transfer',
      _ => 'Expense',
    },
    logo: TransactionLogo(t, category: category, size: 48),
    title: t.title,
    subtitle: OnlineStores.of(t) == null ? null : 'Online order',
    amount: signedAmount(t, currency),
    amountColor: amountColor(context, t),
    facts: [
      ('Category', t.category),
      ('Tags', t.tags.join(', ')),
      ('Date', DateFormat('EEE, dd MMM yyyy').format(t.date)),
      ('Time', DateFormat('hh:mm a').format(t.date)),
      (
        transfer
            ? 'From'
            : t.type == 'income'
            ? 'Received in'
            : 'Paid from',
        sources.of(t.accountId)?.name,
      ),
      if (transfer) ('To', sources.of(t.toAccountId)?.name),
      if (t.extraPayment) ('Loan payment', 'Extra, on top of the EMI'),
      ('Payment method', method?.name),
      ('UPI ID', method?.type == 'upi' ? method?.upiId : null),
      ('Repeats', Repeats.of(t)?.every.label),
    ],
    more: [
      if (message != null && message.trim() != notes) ...[
        DetailsSheet.heading('Bank message'),
        Text(message),
      ],
      if (notes.isNotEmpty) ...[DetailsSheet.heading('Notes'), Text(notes)],
    ],
    actions: [
      if (chooseCategory != null)
        (
          value: _TransactionAction.category,
          label: 'Choose category',
          icon: Icons.sell_outlined,
          danger: false,
        ),
      const (
        value: _TransactionAction.edit,
        label: 'Edit',
        icon: Icons.edit_outlined,
        danger: false,
      ),
      const (
        value: _TransactionAction.copy,
        label: 'Copy',
        icon: Icons.copy,
        danger: false,
      ),
    ],
  ).show(context);
  if (action == null || !context.mounted) return false;
  if (action == _TransactionAction.category) {
    await chooseCategory!();
    return false;
  }
  await Navigator.push<Object?>(
    context,
    MaterialPageRoute<Object?>(
      builder: (_) => action == _TransactionAction.edit
          ? EditTransactionScreen(
              transaction: t,
              categories: categories,
              currency: currency,
            )
          : AddTransactionScreen(
              categories: categories,
              currency: currency,
              copyFrom: t,
            ),
    ),
  );
  return true;
}
