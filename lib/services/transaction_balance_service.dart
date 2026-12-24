import '../data/data_manager.dart';
import '../models/models.dart';

/// Keeps account, credit card and loan balances in step with transactions.
///
/// The single place that decides how a transaction moves money, so adding,
/// editing, deleting and importing can't drift apart.
class TransactionBalanceService {
  TransactionBalanceService._();

  /// Undoes [removed] and applies [added], then saves only what changed.
  /// For an edit, pass the old version in [removed] and the new in [added].
  static Future<void> update({
    List<Transaction> removed = const [],
    List<Transaction> added = const [],
  }) async {
    final (accounts, cards, loans) = await (
      DataManager.getAccounts(),
      DataManager.getCreditCards(),
      DataManager.getLoans(),
    ).wait;

    final touched = <String>{};
    for (final t in removed) {
      touched.addAll(_apply(t, accounts, cards, loans, undo: true));
    }
    for (final t in added) {
      touched.addAll(_apply(t, accounts, cards, loans));
    }

    // One at a time: local storage rewrites the whole list on every save.
    for (final a in accounts.where((a) => touched.contains(a.id))) {
      await DataManager.saveAccount(a);
    }
    for (final c in cards.where((c) => touched.contains('card_${c.id}'))) {
      await DataManager.saveCreditCard(c);
    }
    for (final l in loans.where((l) => touched.contains('loan_${l.id}'))) {
      await DataManager.saveLoan(l);
    }
  }

  /// Returns the ids of the balances it changed.
  static Set<String> _apply(
    Transaction t,
    List<Account> accounts,
    List<CreditCard> cards,
    List<Loan> loans, {
    bool undo = false,
  }) {
    final touched = <String>{};

    void move(String? id, {required bool moneyIn}) {
      if (id == null) return;
      if (id.startsWith('card_')) {
        final card = cards.where((c) => 'card_${c.id}' == id).firstOrNull;
        if (card == null) return;
        if (undo) {
          card.adjustOutstanding(moneyIn ? t.amount : -t.amount);
        } else if (moneyIn) {
          card.recordPayment(t.amount);
        } else {
          card.recordExpense(t.amount);
        }
      } else if (id.startsWith('loan_')) {
        // Only money paid towards a loan changes it.
        final loan = loans.where((l) => 'loan_${l.id}' == id).firstOrNull;
        if (loan == null || !moneyIn) return;
        final paid = undo ? -t.amount : t.amount;
        loan.paidAmount += paid;
        loan.remainingAmount -= paid;
      } else {
        final account = accounts.where((a) => a.id == id).firstOrNull;
        if (account == null) return;
        account.balance += moneyIn != undo ? t.amount : -t.amount;
      }
      touched.add(id);
    }

    move(t.accountId, moneyIn: t.type == 'income');
    if (t.type == 'transfer') move(t.toAccountId, moneyIn: true);
    return touched;
  }
}
