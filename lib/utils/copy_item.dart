import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/models.dart';

/// Opens [page], an add form filled in from the item being looked at. Once
/// the copy is saved, leaves that item too, back to the list with both.
Future<void> openCopy(BuildContext context, Widget page) async {
  final saved = await Navigator.push<Object?>(
    context,
    MaterialPageRoute<Object?>(builder: (_) => page),
  );
  if (saved == true && context.mounted) Navigator.pop(context);
}

/// The copy button in the app bar of an item's page.
class CopyButton extends StatelessWidget {
  final VoidCallback onPressed;
  const CopyButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Copy',
    icon: const Icon(Icons.copy),
    onPressed: onPressed,
  );
}

/// Says why a copy isn't saved. [change] names what would set it apart.
void showSameItem(BuildContext context, String name, String change) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('"$name" already exists. Change the $change first.'),
        ),
      );

/// What tells one item from another. Two with the same key are duplicates,
/// whatever their balances, colours and so on.
String _key(List<Object?> parts) => jsonEncode([
  for (final part in parts)
    switch (part) {
      final DateTime d => '${d.year}-${d.month}-${d.day}',
      final num n => n.toStringAsFixed(2),
      _ => '${part ?? ''}'.trim().toLowerCase(),
    },
]);

/// Two alike on one day can be told apart by the notes.
String transactionKey(Transaction t) => _key([
  t.description,
  t.amount,
  t.type,
  t.category,
  t.date,
  t.accountId,
  t.toAccountId,
  t.paymentMethodId,
  t.notes,
  t.extraPayment,
]);

String accountKey(Account a) =>
    _key([a.name, a.type, a.bankName, a.accountNumber]);

String cardKey(CreditCard c) => _key([c.name, c.bank, c.cardNumber]);

String loanKey(Loan l) =>
    _key([l.name, l.lender, l.principalAmount, l.startDate]);

String paymentMethodKey(PaymentMethod m) =>
    _key([m.name, m.type, m.bankName, m.upiId, m.last4Digits]);

String investmentKey(Investment i) => _key([
  i.name,
  i.type,
  i.heldWith,
  i.fundName,
  i.folioNumber,
  // What an RD has taken so far grows by itself.
  i.type == 'rd' && i.sipAmount != null ? i.sipAmount : i.investedAmount,
  i.startDate,
  i.maturityDate,
]);
