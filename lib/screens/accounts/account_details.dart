import 'package:flutter/material.dart';

import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../utils/money_format.dart';
import '../../widgets/brand_logo.dart';
import '../../widgets/details_sheet.dart';
import '../../widgets/soft_panel.dart';
import '../cards/card_details.dart' show lastDigits;
import '../transactions/statement_screen.dart';
import 'accounts_screens.dart';

/// Such as "Bank" or "Fixed deposit".
String accountTypeLabel(Account a) => a.type.isEmpty
    ? 'Account'
    : '${a.type[0].toUpperCase()}${a.type.substring(1).replaceAll('_', ' ')}';

/// An account in short, wherever accounts are listed.
class AccountRow extends StatelessWidget {
  final Account account;
  final String currency;
  final VoidCallback onTap;
  final Widget? below;

  const AccountRow({
    super.key,
    required this.account,
    required this.currency,
    required this.onTap,
    this.below,
  });

  @override
  Widget build(BuildContext context) {
    final a = account, bank = a.bankName?.trim() ?? '';
    return SoftRow(
      logo: BrandLogo(
        Brands.ofAccount(a),
        icon: a.icon,
        color: a.color,
        size: 42,
      ),
      title: a.name,
      caption: [
        bank.isEmpty || bank == a.name ? accountTypeLabel(a) : bank,
        ?lastDigits(a.accountNumber),
        if (a.isDefault) 'Default',
      ].join(' · '),
      amount: AmountAndNote(
        formatMoney(a.balance, currency),
        amountColor: a.balance < 0 ? AppColors.expense(context) : null,
      ),
      below: below,
      onTap: onTap,
    );
  }
}

enum _AccountAction { transactions, edit, copy }

/// Shows everything known about [account], and opens it to edit or copy when
/// asked. Returns whether it may have changed.
Future<bool> openAccount(
  BuildContext context,
  Account account,
  String currency,
  List<CreditCard> creditCards,
) async {
  final a = account;
  final action = await DetailsSheet<_AccountAction>(
    kind: 'Account',
    logo: BrandLogo(
      Brands.ofAccount(a),
      icon: a.icon,
      color: a.color,
      size: 48,
    ),
    title: a.name,
    subtitle: a.bankName == a.name ? null : a.bankName,
    amount: formatMoney(a.balance, currency),
    amountColor: a.balance < 0 ? AppColors.expense(context) : null,
    note: 'Balance',
    facts: [
      ('Type', accountTypeLabel(a)),
      ('Default account', a.isDefault ? 'Yes' : 'No'),
      ('Account holder', a.accountHolderName),
      ('Account number', a.accountNumber),
      ('IFSC code', a.ifscCode),
      ('Branch', a.branchName),
      ('Debit card', lastDigits(a.debitCardNumber)),
      ('Debit card expires', a.debitCardExpiry),
    ],
    actions: const [
      (
        value: _AccountAction.transactions,
        label: 'Transactions',
        icon: Icons.receipt_long_outlined,
        danger: false,
      ),
      (
        value: _AccountAction.edit,
        label: 'Edit',
        icon: Icons.edit_outlined,
        danger: false,
      ),
      (
        value: _AccountAction.copy,
        label: 'Copy',
        icon: Icons.copy,
        danger: false,
      ),
    ],
  ).show(context);
  if (action == null || !context.mounted) return false;
  await Navigator.push<Object?>(
    context,
    MaterialPageRoute<Object?>(
      builder: (_) => action == _AccountAction.transactions
          ? StatementScreen(accountId: a.id, currency: currency)
          : action == _AccountAction.edit
          ? EditAccountScreen(
              account: a,
              currency: currency,
              creditCards: creditCards,
            )
          : AddAccountScreen(
              currency: currency,
              creditCards: creditCards,
              copyFrom: a,
            ),
    ),
  );
  return true;
}
