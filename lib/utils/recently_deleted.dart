import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/data_manager.dart';
import '../models/models.dart';
import '../services/transaction_balance_service.dart';

enum DeletedKind {
  transaction('Transaction', Icons.receipt_long_outlined),
  account('Account', Icons.account_balance_wallet_outlined),
  card('Credit card', Icons.credit_card),
  loan('Loan', Icons.account_balance_outlined),
  investment('Investment', Icons.show_chart),
  paymentMethod('Payment method', Icons.payment),
  category('Category', Icons.category_outlined);

  const DeletedKind(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Something that was deleted and can still be brought back.
class DeletedItem {
  final DeletedKind kind;
  final DateTime at;

  /// As it was stored.
  final Map<String, dynamic> item;

  /// An old payment that was never taken off its loan, and must not be when it
  /// comes back.
  final bool notOnLoan;

  const DeletedItem(this.kind, this.at, this.item, {this.notOnLoan = false});

  String get id => item['id'] as String;
  String get name => switch (item['name'] ?? item['description']) {
    final String name when name.trim().isNotEmpty => name,
    _ => kind.label,
  };

  Transaction? get transaction =>
      kind == DeletedKind.transaction ? Transaction.fromJson(item) : null;

  Map<String, Object> _toJson() => {
    'kind': kind.name,
    'at': at.toIso8601String(),
    'item': item,
    if (notOnLoan) 'notOnLoan': true,
  };

  static DeletedItem? _fromJson(Map<String, dynamic> json) {
    final kind = DeletedKind.values.asNameMap()[json['kind']];
    return kind == null
        ? null
        : DeletedItem(
            kind,
            DateTime.parse(json['at'] as String),
            json['item'] as Map<String, dynamic>,
            notOnLoan: json['notOnLoan'] == true,
          );
  }
}

/// Deletes things, and keeps them on this phone for [keep] in case that was a
/// mistake.
abstract final class RecentlyDeleted {
  static const keep = Duration(days: 30);
  static const key = 'recentlyDeleted';

  /// Newest first.
  static Future<List<DeletedItem>> load({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final oldest = (now ?? DateTime.now()).subtract(keep);
    try {
      return [
        for (final e in json.decode(prefs.getString(key) ?? '[]') as List)
          if (DeletedItem._fromJson(e as Map<String, dynamic>) case final d?
              when d.at.isAfter(oldest))
            d,
      ];
    } on FormatException {
      return [];
    }
  }

  static Future<void> _save(List<DeletedItem> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      json.encode([for (final d in items) d._toJson()]),
    );
  }

  static bool _same(DeletedItem a, DeletedItem b) =>
      a.kind == b.kind && a.id == b.id;

  static Future<void> forget(DeletedItem d) async =>
      _save((await load())..removeWhere((o) => _same(o, d)));

  /// Kept before it is deleted: a copy too many does no harm.
  static Future<DeletedItem> _delete(
    DeletedKind kind,
    Map<String, dynamic> item,
    Future<void> Function() delete, {
    bool notOnLoan = false,
  }) async {
    final d = DeletedItem(kind, DateTime.now(), item, notOnLoan: notOnLoan);
    await _save([d, ...(await load())..removeWhere((o) => _same(o, d))]);
    try {
      await delete();
    } catch (_) {
      await forget(d);
      rethrow;
    }
    return d;
  }

  /// The balances follow.
  static Future<DeletedItem> transaction(Transaction t) async {
    final counted = TransactionBalanceService.countsTowardsLoan(
      t,
      await DataManager.getLoans(),
    );
    final d = await _delete(
      DeletedKind.transaction,
      t.toJson(),
      () => DataManager.deleteTransaction(t.id),
      notOnLoan: !counted,
    );
    await TransactionBalanceService.update(removed: [t]);
    return d;
  }

  static Future<DeletedItem> account(Account a) => _delete(
    DeletedKind.account,
    a.toJson(),
    () => DataManager.deleteAccount(a.id),
  );

  static Future<DeletedItem> card(CreditCard c) => _delete(
    DeletedKind.card,
    c.toJson(),
    () => DataManager.deleteCreditCard(c.id),
  );

  static Future<DeletedItem> loan(Loan l) =>
      _delete(DeletedKind.loan, l.toJson(), () => DataManager.deleteLoan(l.id));

  static Future<DeletedItem> investment(Investment i) => _delete(
    DeletedKind.investment,
    i.toJson(),
    () => DataManager.deleteInvestment(i.id),
  );

  static Future<DeletedItem> paymentMethod(PaymentMethod m) => _delete(
    DeletedKind.paymentMethod,
    m.toJson(),
    () => DataManager.deletePaymentMethod(m.id),
  );

  static Future<DeletedItem> category(Category c) => _delete(
    DeletedKind.category,
    c.toJson(),
    () => DataManager.deleteCategory(c.id),
  );

  /// Puts [d] back as it was. A second tap does nothing.
  static Future<void> restore(DeletedItem d) async {
    if (!(await load()).any((o) => _same(o, d))) return;
    await forget(d);
    try {
      switch (d.kind) {
        case DeletedKind.transaction:
          final t = Transaction.fromJson(d.item);
          await DataManager.saveTransaction(t);
          await TransactionBalanceService.update(
            added: [t],
            notOnLoan: {if (d.notOnLoan) t.id},
          );
        case DeletedKind.account:
          await DataManager.saveAccount(Account.fromJson(d.item));
        case DeletedKind.card:
          await DataManager.saveCreditCard(CreditCard.fromJson(d.item));
        case DeletedKind.loan:
          await DataManager.saveLoan(Loan.fromJson(d.item));
        case DeletedKind.investment:
          await DataManager.saveInvestment(Investment.fromJson(d.item));
        case DeletedKind.paymentMethod:
          await DataManager.savePaymentMethod(PaymentMethod.fromJson(d.item));
        case DeletedKind.category:
          await DataManager.addCategory(Category.fromJson(d.item));
      }
    } catch (_) {
      await _save([d, ...await load()]);
      rethrow;
    }
    DataManager.changes.value++;
  }
}

/// Asks before deleting [name]. [linked] is how many transactions refer to it.
Future<bool> confirmDelete(
  BuildContext context, {
  required DeletedKind kind,
  required String name,
  int linked = 0,
}) async {
  final transactions = linked == 1
      ? '1 transaction uses'
      : '$linked transactions use';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Delete ${kind.label.toLowerCase()}?'),
      content: Text(
        [
          '"$name" will be deleted.',
          if (linked > 0)
            '$transactions it. ${linked == 1 ? 'It stays' : 'They stay'}, but '
                "won't show this ${kind.label.toLowerCase()} any more.",
          'You can bring it back for 30 days, in Settings under Backup.',
        ].join('\n\n'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            'Delete',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// How many transactions were paid from or into the account, card or loan
/// with this [id] (`card_` or `loan_` in front), or with this method.
Future<int> linkedTransactions({String? accountId, String? methodId}) async => [
  for (final t in await DataManager.getTransactions())
    if (accountId != null &&
            (t.accountId == accountId || t.toAccountId == accountId) ||
        methodId != null && t.paymentMethodId == methodId)
      t,
].length;

/// Says that [items] are gone, with a way to take that back.
void showDeleted(BuildContext context, List<DeletedItem> items) {
  if (items.isEmpty) return;
  // The page it was deleted on closes meanwhile.
  final messenger = ScaffoldMessenger.of(context);
  final kind = items.first.kind.label.toLowerCase();
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(
          items.length == 1
              ? '"${items.single.name}" deleted'
              : '${items.length} ${kind == 'category' ? 'categories' : '${kind}s'} deleted',
        ),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () async {
            try {
              for (final d in items) {
                await RecentlyDeleted.restore(d);
              }
            } catch (_) {
              messenger.showSnackBar(
                const SnackBar(
                  content: Text(
                    "Couldn't bring it back. Try again in Settings, under "
                    'Backup.',
                  ),
                ),
              );
            }
          },
        ),
      ),
    );
}

/// For pages with a list of their own: loads it again after something was
/// brought back.
mixin ReloadsRestored<T extends StatefulWidget> on State<T> {
  void reloadRestored();

  @override
  void initState() {
    super.initState();
    DataManager.changes.addListener(reloadRestored);
  }

  @override
  void dispose() {
    DataManager.changes.removeListener(reloadRestored);
    super.dispose();
  }
}
