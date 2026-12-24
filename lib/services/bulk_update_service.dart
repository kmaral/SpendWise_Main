import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/data_manager.dart';
import '../models/models.dart';
import '../utils/uncategorized.dart';
import 'message_import_service.dart';
import 'transaction_balance_service.dart';
import 'transaction_message_parser.dart';

typedef TransactionChange = ({Transaction before, Transaction after});

/// Fills in the account, payment method and category of many transactions.
class BulkUpdateService {
  BulkUpdateService._();

  static const _backupKey = 'bulkUpdateBackup';

  /// Card and loan payments and transfers belong to their own accounts, and
  /// other people's transactions aren't ours to change.
  static bool canChange(Transaction t, {String? userId}) =>
      t.type != 'transfer' &&
      !(t.accountId?.startsWith('card_') ?? false) &&
      !(t.accountId?.startsWith('loan_') ?? false) &&
      (t.profileId == null || userId == null || t.profileId == userId);

  /// The methods that can pay from [account]: never a credit card, and not
  /// one that's linked to a different account.
  static List<PaymentMethod> methodsFor(
    Account account,
    List<PaymentMethod> all,
  ) => [
    for (final m in all)
      if (m.type != 'credit_card' &&
          m.linkedCreditCardId == null &&
          (m.linkedAccountId == null || m.linkedAccountId == account.id))
        m,
  ];

  /// Whether [t] already has what a bulk update would give it, so it needn't
  /// be listed again. [updatedIds] are those a bulk update already changed;
  /// they matter only when replacing categories, as any category would do
  /// otherwise.
  static bool isDone(
    Transaction t, {
    required Account account,
    required List<PaymentMethod> methods,
    required bool replaceCategories,
    required Set<String> updatedIds,
  }) =>
      t.accountId == account.id &&
      (methods.isEmpty || methods.any((m) => m.id == t.paymentMethodId)) &&
      !needsCategory(t) &&
      (!replaceCategories || updatedIds.contains(t.id));

  static const _updatedKey = 'bulkUpdatedIds';

  static Future<Set<String>> updatedIds() async => {
    ...?(await SharedPreferences.getInstance()).getStringList(_updatedKey),
  };

  /// Works out the changes without saving anything. [transactions] are the
  /// ones to change; [history] is where earlier choices are learned from.
  static List<TransactionChange> plan({
    required List<Transaction> transactions,
    required List<Transaction> history,
    required Account account,
    required List<PaymentMethod> methods,
    required List<Category> categories,
    required bool replaceCategories,
    required Random random,
  }) {
    String payee(Transaction t) =>
        '${t.type}|${t.description.trim().toLowerCase()}';
    bool named(Transaction t) =>
        !const {'', 'Payment', 'Money received'}.contains(t.description.trim());

    final known = <String, String>{};
    if (!replaceCategories) {
      final oldestFirst = [...history]
        ..sort((a, b) => a.date.compareTo(b.date));
      for (final t in oldestFirst) {
        if (needsCategory(t) || !named(t)) continue;
        final c = MessageImportService.findCategory(
          categories,
          t.category,
          t.type,
        );
        if (c != null) known[payee(t)] = c.name;
      }
    }

    String category(Transaction t) {
      if (!replaceCategories && !needsCategory(t)) return t.category;
      final learned = named(t) ? known[payee(t)] : null;
      if (learned != null) return learned;
      final options = categories.where((c) => c.type == t.type).toList();
      if (options.isEmpty) return t.category;
      final suggestion = MessageImportService.findCategory(
        categories,
        TransactionMessageParser.suggestFor(
          type: t.type,
          party: '${t.description} ${t.upiId ?? ''}',
          text: t.description,
        ),
        t.type,
      );
      final chosen =
          suggestion?.name ?? options[random.nextInt(options.length)].name;
      // Every payment to the same place gets the same category.
      if (named(t)) known[payee(t)] = chosen;
      return chosen;
    }

    return [
      for (final t in transactions)
        (
          before: t,
          after: () {
            final chosen = category(t);
            final method = methods.isEmpty
                ? null
                : methods[random.nextInt(methods.length)];
            final updated = t.copyWith(
              category: chosen,
              additionalCategories: t.additionalCategories
                  .where((tag) => tag != chosen)
                  .toList(),
            );
            updated.accountId = account.id;
            if (method != null) {
              updated.paymentMethodId = method.id;
              // An imported one already says who was paid; keep that.
              updated.upiId ??= method.type == 'upi' ? method.upiId : null;
            }
            return updated;
          }(),
        ),
    ];
  }

  /// How much each account's balance would move, by account id.
  static Map<String, double> balanceChanges(List<TransactionChange> changes) {
    final result = <String, double>{};
    void add(Transaction t, int sign) {
      final id = t.accountId;
      if (id == null) return;
      final amount = t.type == 'income' ? t.amount : -t.amount;
      result[id] = (result[id] ?? 0) + sign * amount;
    }

    for (final c in changes) {
      add(c.before, -1);
      add(c.after, 1);
    }
    return result..removeWhere((_, v) => v.abs() < 0.005);
  }

  /// Saves [changes]. False if the transactions were saved but the balances
  /// couldn't be.
  static Future<bool> apply(
    List<TransactionChange> changes, {
    required bool updateBalances,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    // Written first, so there's a way back even if saving stops halfway.
    Future<void> backUp({required bool balances}) => prefs.setString(
      _backupKey,
      json.encode({
        'balances': balances,
        'items': [
          for (final c in changes)
            {
              'before': c.before.toJson(),
              'savedAt': c.after.updatedAt.toIso8601String(),
            },
        ],
      }),
    );

    await backUp(balances: false);
    await DataManager.updateTransactions([for (final c in changes) c.after]);
    await prefs.setStringList(
      _updatedKey,
      {...await updatedIds(), for (final c in changes) c.after.id}.toList(),
    );
    if (!updateBalances) return true;
    try {
      await TransactionBalanceService.update(
        removed: [for (final c in changes) c.before],
        added: [for (final c in changes) c.after],
      );
    } catch (_) {
      return false;
    }
    await backUp(balances: true);
    return true;
  }

  /// How many transactions the last bulk update changed; 0 if none to undo.
  static Future<int> undoCount() async {
    final data = (await SharedPreferences.getInstance()).getString(_backupKey);
    return data == null ? 0 : (json.decode(data)['items'] as List).length;
  }

  /// Puts back what the last bulk update changed and returns how many.
  /// Transactions deleted or edited since then are left alone.
  static Future<int> undo() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString(_backupKey);
    if (data == null) return 0;
    final backup = json.decode(data) as Map<String, dynamic>;
    final current = {
      for (final t in await DataManager.getTransactions()) t.id: t,
    };
    final removed = <Transaction>[], restored = <Transaction>[];
    for (final item in backup['items'] as List) {
      final before = Transaction.fromJson(item['before']);
      final now = current[before.id];
      if (now == null ||
          now.updatedAt.toIso8601String() != item['savedAt'] as String) {
        continue;
      }
      removed.add(now);
      restored.add(before);
    }
    if (restored.isNotEmpty) {
      await DataManager.updateTransactions(restored);
      if (backup['balances'] == true) {
        await TransactionBalanceService.update(
          removed: removed,
          added: restored,
        );
      }
    }
    await prefs.setStringList(
      _updatedKey,
      (await updatedIds()).difference({
        for (final t in restored) t.id,
      }).toList(),
    );
    await prefs.remove(_backupKey);
    return restored.length;
  }
}
