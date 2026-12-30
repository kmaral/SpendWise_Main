import 'dart:async';

import '../data/data_manager.dart';
import '../models/models.dart';

/// Keeps account, credit card and loan balances in step with transactions.
///
/// The single place that decides how a transaction moves money, so adding,
/// editing, deleting and importing can't drift apart.
class TransactionBalanceService {
  TransactionBalanceService._();

  /// The change under way, if any.
  static Future<void>? _last;

  /// Undoes [removed] and applies [added], then saves only what changed.
  /// For an edit, pass the old version in [removed] and the new in [added].
  ///
  /// One at a time: two changes reading the same balance would lose one.
  static Future<void> update({
    List<Transaction> removed = const [],
    List<Transaction> added = const [],
    Set<String> notOnLoan = const {},
  }) async {
    final before = _last;
    final done = Completer<void>();
    final mine = _last = done.future;
    try {
      await before;
      await _update(removed, added, notOnLoan);
    } finally {
      if (identical(_last, mine)) _last = null;
      done.complete();
    }
  }

  /// Those of [added] whose id is in [notOnLoan] don't count as paying their
  /// loan.
  static Future<void> _update(
    List<Transaction> removed,
    List<Transaction> added,
    Set<String> notOnLoan,
  ) async {
    final (accounts, cards, loans) = await (
      DataManager.getAccounts(),
      DataManager.getCreditCards(),
      DataManager.getLoans(),
    ).wait;

    // Expenses booked on a loan didn't use to count as paying it. Changing
    // such an old one must not start to: it may have been recorded by hand.
    final uncounted = {
      for (final t in removed)
        if (!countsTowardsLoan(t, loans)) (t.id, t.paidLoanId),
    };
    final touched = <String>{};
    for (final t in removed) {
      touched.addAll(_apply(t, accounts, cards, loans, undo: true));
    }
    for (final t in added) {
      final skipLoan =
          notOnLoan.contains(t.id) || uncounted.contains((t.id, t.paidLoanId));
      touched.addAll(_apply(t, accounts, cards, loans, skipLoan: skipLoan));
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

  /// Whether [t], already saved, was counted as a payment of its loan.
  static bool countsTowardsLoan(Transaction t, List<Loan> loans) {
    final id = t.paidLoanId;
    if (id == null || t.type != 'expense') return true;
    final loan = loans.where((l) => 'loan_${l.id}' == id).firstOrNull;
    return loan == null || loan.paymentWith(t.id) != null;
  }

  /// Returns the ids of the balances it changed.
  static Set<String> _apply(
    Transaction t,
    List<Account> accounts,
    List<CreditCard> cards,
    List<Loan> loans, {
    bool undo = false,
    bool skipLoan = false,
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
        if (loan == null || id != t.paidLoanId || skipLoan) return;
        // Where a transfer comes from isn't what it pays.
        if (t.type == 'transfer' && !moneyIn) return;
        if (undo) {
          if (!countsTowardsLoan(t, loans)) return;
          loan.unpay(t.id, t.amount);
        } else {
          loan.pay(
            LoanPayment(
              id: t.id,
              amount: t.amount,
              date: t.date,
              notes: t.description,
              isExtra: t.extraPayment,
            ),
          );
        }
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
