import '../models/models.dart';
import 'period.dart';
import 'transaction_filter.dart';

/// Whether a page adds up only what was spent. Income seldom falls in a day or
/// a week, and a UPI app or a card only passes money on: income and what is
/// left belong to the account behind it.
bool countsSpendingOnly(Period period, TransactionFilter filter) =>
    period.isShort || filter.methods.isNotEmpty;

double totalOf(Iterable<Transaction> list, String type) =>
    list.where((t) => t.type == type).fold(0.0, (sum, t) => sum + t.amount);

/// The number for the top of a page that counts only spending, with its name.
/// If a filter has left just income or transfers, those are added up instead.
(String, double) spentTotal(List<Transaction> shown, {bool filtered = false}) {
  final types = {for (final t in shown) t.type};
  final (label, type) = !filtered || types.contains('expense')
      ? ('Spent', 'expense')
      : types.contains('income')
      ? ('Income', 'income')
      : types.contains('transfer')
      ? ('Transferred', 'transfer')
      : ('Spent', 'expense');
  return (label, totalOf(shown, type));
}

/// "2 payments", or "2 payments · 1 received" if money came in as well.
String paymentsIn(Iterable<Transaction> list) {
  final paid = list.where((t) => t.type == 'expense').length;
  final received = list.where((t) => t.type == 'income').length;
  return [
    if (paid > 0 || received == 0) '$paid payment${paid == 1 ? '' : 's'}',
    if (received > 0) '$received received',
  ].join(' · ');
}
