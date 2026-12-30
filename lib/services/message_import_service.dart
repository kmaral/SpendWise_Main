import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/material.dart' show DateUtils;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/data_manager.dart';
import '../data/ready_categories.dart';
import '../models/models.dart';
import '../utils/online_orders.dart';
import '../utils/uncategorized.dart';
import 'sms_reader_service.dart';
import 'transaction_balance_service.dart';
import 'transaction_message_parser.dart';

/// Whether to read bank SMS. The choice is saved; the permission is Android's
/// and can be taken away in the phone settings, so both must agree.
class MessageImportSettings {
  MessageImportSettings._();

  static const _smsKey = 'importFromSms';
  static final _smsOn = ValueNotifier(false);

  /// Switched on and permitted, as of the last [refreshSms]. Every page shows
  /// this one value, so they can't disagree.
  static ValueListenable<bool> get smsOn => _smsOn;

  /// Null until the user has made a choice.
  static Future<bool?> smsEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_smsKey);

  static Future<void> setSmsEnabled(bool value) async {
    await (await SharedPreferences.getInstance()).setBool(_smsKey, value);
    await refreshSms();
  }

  /// Checks the permission again. If it was given without a choice being
  /// saved, saves it as on.
  static Future<bool> refreshSms() async {
    final permitted = await SmsReaderService.hasPermission();
    final prefs = await SharedPreferences.getInstance();
    if (permitted && prefs.getBool(_smsKey) == null) {
      await prefs.setBool(_smsKey, true);
    }
    return _smsOn.value = permitted && prefs.getBool(_smsKey)!;
  }

  /// Asks for the permission and saves the choice, unless the user said no.
  /// When Android no longer asks, it's saved for once they allow SMS in the
  /// phone settings.
  static Future<SmsAccess> allowSms() async {
    final access = await SmsReaderService.requestPermission();
    if (access == SmsAccess.granted || access == SmsAccess.permanentlyDenied) {
      await setSmsEnabled(true);
    }
    return access;
  }
}

/// A transaction found in a message, waiting for the user to confirm it.
class ImportCandidate {
  final ParsedMessage message;

  /// Every message describing this transaction.
  final Set<String> messageIds;

  String description;
  double amount;
  String type;

  /// One of the user's categories, or null to choose one after importing.
  String? category;

  /// Labels under the category, as on the transaction form.
  List<String> tags = [];

  /// A category name we'd suggest creating when [category] is null.
  String? suggestedCategory;

  /// An account id, `card_` plus the id for a credit card, or null for none.
  /// For a transfer, where the money came from.
  String? accountId;

  /// Where the money of a transfer went.
  String? toAccountId;

  /// A transaction with the same amount, type and day already exists.
  bool possibleDuplicate = false;

  /// For a transfer that was put together: what the messages said on their
  /// own, to go back to if it isn't one.
  final List<ImportCandidate> halves;

  /// Whether a transfer that was put together is certain to be one.
  final bool sure;

  /// The other half of this transfer, if that was saved before.
  final Transaction? replaces;

  bool get isTransfer => type == 'transfer';
  bool get lacksCategory => category == null && !isTransfer;

  /// Sets the account the bank means by [last4].
  void useAccount(String last4, String? id) {
    for (final h in halves) {
      h.useAccount(last4, id);
    }
    for (final m in halves.isEmpty ? [message] : halves.map((h) => h.message)) {
      if (m.last4 != last4) continue;
      if (isTransfer && m.type == 'income') {
        toAccountId = id;
      } else {
        accountId = id;
      }
    }
  }

  /// What the user calls the accounts in the messages, by the bank's digits.
  Map<String, String?> get accountsByLast4 => {
    for (final m in halves.isEmpty ? [message] : halves.map((h) => h.message))
      ?m.last4: isTransfer && m.type == 'income' ? toAccountId : accountId,
  };

  ImportCandidate(this.message)
    : messageIds = {message.id},
      description =
          message.merchant ??
          (message.type == 'income' ? 'Money received' : 'Payment'),
      amount = message.amount,
      type = message.type,
      halves = const [],
      sure = false,
      replaces = null;

  ImportCandidate.transfer(
    this.halves, {
    required this.accountId,
    required this.toAccountId,
    required this.description,
    this.sure = false,
    this.replaces,
  }) : message = halves.first.message,
       messageIds = {for (final h in halves) ...h.messageIds},
       amount = halves.first.amount,
       type = 'transfer',
       possibleDuplicate = halves.any((h) => h.possibleDuplicate);
}

class ImportResult {
  final int added;
  final bool balancesUpdated;
  const ImportResult(this.added, {required this.balancesUpdated});
}

class MessageImportService {
  MessageImportService._();

  /// What the notes of an imported transaction start with.
  static const _importedNote = 'Imported from SMS';

  static const _handledKey = 'importHandledMessages';
  static const _accountsKey = 'importAccountByLast4';
  static const _textsKey = 'importMessageTexts';

  /// The original messages of imported transactions that still need a
  /// category, by transaction id. Kept on this device only.
  static Future<Map<String, String>> messageTexts() async =>
      _texts(await SharedPreferences.getInstance());

  static Map<String, String> _texts(SharedPreferences prefs) =>
      (json.decode(prefs.getString(_textsKey) ?? '{}') as Map)
          .cast<String, String>();

  static Future<void> addMessageTexts(Map<String, String> texts) async {
    if (texts.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_textsKey, json.encode({..._texts(prefs), ...texts}));
  }

  /// Forgets the messages of transactions that aren't in [ids].
  static Future<void> keepMessageTexts(Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    final texts = _texts(prefs)..removeWhere((id, _) => !ids.contains(id));
    await prefs.setString(_textsKey, json.encode(texts));
  }

  static Future<List<ImportCandidate>> buildCandidates(
    List<ParsedMessage> messages,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final handled = {...?prefs.getStringList(_handledKey)};
    final (transactions, categories, accounts, cards, methods) = await (
      DataManager.getTransactions(),
      DataManager.getCategories(),
      DataManager.getAccounts(),
      DataManager.getCreditCards(),
      DataManager.getPaymentMethods(),
    ).wait;

    final existingIds = {for (final t in transactions) t.id};
    final byOldest = [...transactions]
      ..sort((a, b) => a.date.compareTo(b.date));
    final learned = {
      for (final t in byOldest)
        if (!needsCategory(t))
          '${t.type}|${t.description.toLowerCase()}': t.category,
    };
    final accountByLast4 = {
      ..._knownAccounts(accounts, cards, methods),
      ..._savedAccounts(prefs),
    };
    final validAccounts = {
      for (final a in accounts) a.id,
      for (final c in cards) 'card_${c.id}',
    };

    final candidates = mergeMessages(messages)
      ..removeWhere(
        (c) => c.messageIds.any(
          (id) => handled.contains(id) || existingIds.contains(id),
        ),
      );
    for (final c in candidates) {
      final suggestion =
          learned['${c.type}|${c.description.toLowerCase()}'] ??
          TransactionMessageParser.suggestCategory(c.message);
      c.category = findCategory(categories, suggestion, c.type)?.name;
      c.suggestedCategory = suggestion;
      final account = accountByLast4[c.message.last4];
      c.accountId = validAccounts.contains(account) ? account : null;
      c.possibleDuplicate = transactions.any(
        (t) =>
            (t.amount - c.amount).abs() < 0.005 &&
            (t.type == c.type &&
                    (DateUtils.isSameDay(t.date, c.message.date) ||
                        t.id.startsWith('repeat_') &&
                            _within(t.date, c.message.date, 3)) ||
                // One half of a transfer that is in the app as a whole.
                t.type == 'transfer' &&
                    c.accountId != null &&
                    c.accountId ==
                        (c.type == 'income' ? t.toAccountId : t.accountId) &&
                    _within(t.date, c.message.date, 3)),
      );
    }

    String? nameOf(String? id) =>
        accounts.where((a) => a.id == id).firstOrNull?.name ??
        cards.where((c) => 'card_${c.id}' == id).firstOrNull?.name;
    return joinTransfers(candidates, transactions, nameOf);
  }

  static bool _within(DateTime a, DateTime b, int days) =>
      a.difference(b).abs() <= Duration(days: days);

  static final _savedReference = RegExp(r'\bRef (\d{10,16})\b');

  /// Puts the two messages about one move between the user's own accounts
  /// together, so it isn't counted as spending on one side and as income on
  /// the other. The same for paying a card's bill.
  ///
  /// The other half may also be among [saved], from an earlier import.
  static List<ImportCandidate> joinTransfers(
    List<ImportCandidate> found,
    List<Transaction> saved,
    String? Function(String?) nameOf,
  ) {
    String title(String? from, String? to) {
      final name = nameOf(to);
      return name == null
          ? nameOf(from) == null
                ? 'Transfer'
                : 'Transfer from ${nameOf(from)}'
          : to!.startsWith('card_')
          ? '$name bill payment'
          : 'Transfer to $name';
    }

    bool isShopping(ImportCandidate c) =>
        OnlineStores.inText(c.description) != null ||
        TransactionMessageParser.suggestCategory(c.message) != null;

    bool sameReference(String? a, String? b) => a != null && a == b;

    bool fits(ImportCandidate out, ImportCandidate into) {
      final (a, b) = (out.message, into.message);
      final card = b.looksLikeCardPayment;
      if (a.type != 'expense' || b.type != 'income') return false;
      if ((a.amount - b.amount).abs() >= 0.005) return false;
      // Two accounts, of which the app knows at least one.
      if (out.accountId == null && into.accountId == null) return false;
      if (out.accountId == into.accountId) return false;
      if (a.last4 == null && out.accountId == null) return false;
      if (b.last4 == null && into.accountId == null) return false;
      if (sameReference(a.reference, b.reference)) {
        return _within(a.date, b.date, 3);
      }
      if (a.reference != null && b.reference != null && !card) return false;
      return _within(a.date, b.date, card ? 3 : 1) &&
          !(out.accountId?.startsWith('card_') ?? a.isCreditCard) &&
          !isShopping(out) &&
          !isShopping(into);
    }

    final left = {...found};
    final joined = <ImportCandidate, ImportCandidate>{};
    // Those with the same reference first: they are certain.
    for (final certain in [true, false]) {
      bool ok(ImportCandidate a, ImportCandidate b) =>
          fits(a, b) &&
          (!certain || sameReference(a.message.reference, b.message.reference));
      for (final into in [...left]) {
        final outs = left.where((o) => ok(o, into)).toList();
        if (outs.length != 1) continue;
        final out = outs.single;
        // With several to choose from, it is anyone's guess.
        if (left.where((i) => ok(out, i)).length != 1) continue;
        left.removeAll([out, into]);
        joined[out] = ImportCandidate.transfer(
          [out, into],
          accountId: out.accountId,
          toAccountId: into.accountId,
          description: title(out.accountId, into.accountId),
          sure:
              certain ||
              into.accountId != null && into.message.looksLikeCardPayment,
        );
      }
    }

    for (final c in [...left]) {
      final into = c.type == 'income';
      final id = c.accountId;
      if (id == null || c.possibleDuplicate) continue;
      final card = c.message.looksLikeCardPayment && id.startsWith('card_');
      final halves = saved.where((t) {
        if (t.type != (into ? 'expense' : 'income') ||
            t.accountId == null ||
            t.accountId == id ||
            t.accountId!.startsWith('loan_') ||
            (t.amount - c.amount).abs() >= 0.005 ||
            !(t.notes ?? '').startsWith(_importedNote)) {
          return false;
        }
        final reference = _savedReference.firstMatch(t.notes!)?.group(1);
        if (sameReference(reference, c.message.reference)) {
          return _within(t.date, c.message.date, 3);
        }
        return needsCategory(t) &&
            (card || reference == null || c.message.reference == null) &&
            _within(t.date, c.message.date, card ? 3 : 1) &&
            !(into ? t.accountId! : id).startsWith('card_') &&
            !isShopping(c) &&
            TransactionMessageParser.suggestFor(
                  type: t.type,
                  party: '${t.description} ${t.upiId ?? ''}',
                  text: t.description,
                ) ==
                null;
      }).toList();
      if (halves.length == 1) {
        final other = halves.single;
        final from = into ? other.accountId : id;
        final to = into ? id : other.accountId;
        joined[c] = ImportCandidate.transfer(
          [c],
          accountId: from,
          toAccountId: to,
          description: title(from, to),
          replaces: other,
          sure:
              needsCategory(other) &&
              (card ||
                  sameReference(
                    _savedReference.firstMatch(other.notes!)?.group(1),
                    c.message.reference,
                  )),
        );
      } else if (card) {
        joined[c] = ImportCandidate.transfer(
          [c],
          accountId: null,
          toAccountId: id,
          description: title(null, id),
        );
      }
    }

    return [
      for (final c in found)
        if (joined[c] case final transfer?)
          transfer
        else if (left.contains(c))
          c,
    ];
  }

  static Category? findCategory(
    List<Category> categories,
    String? name,
    String type,
  ) {
    final usable = categories.where((c) => c.isFor(type));
    return usable
            .where((c) => c.name.toLowerCase() == name?.toLowerCase())
            .firstOrNull ??
        // "Food" goes in "Dining, Coffee & Delivery".
        usable
            .where((c) => ReadyCategory.named(c.name)?.answersTo(name) ?? false)
            .firstOrNull;
  }

  /// Collapses alerts about the same transaction, newest first. Two messages
  /// are the same transaction if they share a reference number. Two that are
  /// only similar stay separate: they can be two genuine payments.
  static List<ImportCandidate> mergeMessages(List<ParsedMessage> messages) {
    final result = <ImportCandidate>[];
    final sorted = [...messages]..sort((a, b) => a.date.compareTo(b.date));
    for (final m in sorted) {
      final match = result.where((c) {
        final o = c.message;
        return o.type == m.type &&
            (o.amount - m.amount).abs() < 0.005 &&
            o.reference != null &&
            o.reference == m.reference;
      }).firstOrNull;
      if (match == null) {
        result.add(ImportCandidate(m));
      } else {
        match.messageIds.add(m.id);
      }
    }
    return result..sort((a, b) => b.message.date.compareTo(a.message.date));
  }

  static Map<String, String> _knownAccounts(
    List<Account> accounts,
    List<CreditCard> cards,
    List<PaymentMethod> methods,
  ) {
    final result = <String, String>{};
    void add(String? number, String? id) {
      final digits = number?.replaceAll(RegExp(r'\D'), '') ?? '';
      if (id == null || digits.length < 4) return;
      result[digits.substring(digits.length - 4)] = id;
      result[digits.substring(digits.length - 3)] = id;
    }

    for (final m in methods) {
      final card = m.linkedCreditCardId;
      add(m.last4Digits, card != null ? 'card_$card' : m.linkedAccountId);
    }
    for (final a in accounts) {
      add(a.debitCardNumber, a.id);
      add(a.accountNumber, a.id);
    }
    for (final c in cards) {
      add(c.cardNumber, 'card_${c.id}');
    }
    return result;
  }

  static Map<String, String> _savedAccounts(SharedPreferences prefs) =>
      (json.decode(prefs.getString(_accountsKey) ?? '{}') as Map)
          .cast<String, String>();

  /// Remembers which account a bank's "XX1234" means.
  static Future<void> rememberAccount(String last4, String? accountId) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = _savedAccounts(prefs);
    if (accountId == null) {
      saved.remove(last4);
    } else {
      saved[last4] = accountId;
    }
    await prefs.setString(_accountsKey, json.encode(saved));
  }

  static Future<void> ignore(ImportCandidate c) =>
      _updateHandled((handled) => handled.addAll(c.messageIds));

  static Future<void> undoIgnore(ImportCandidate c) =>
      _updateHandled((handled) => handled.removeAll(c.messageIds));

  static Future<void> _updateHandled(void Function(Set<String>) update) async {
    final prefs = await SharedPreferences.getInstance();
    final handled = {...?prefs.getStringList(_handledKey)};
    update(handled);
    await prefs.setStringList(_handledKey, handled.toList());
  }

  /// Saves the transactions the user confirmed and adjusts account and card
  /// balances the same way adding them by hand does. Those without a category
  /// are saved as [kUncategorized] for the user to sort later.
  static Future<ImportResult> addConfirmed(
    List<ImportCandidate> confirmed,
  ) async {
    // Another device may have imported the same messages since the scan.
    final existing = {
      for (final t in await DataManager.getTransactions()) t.id: t,
    };
    final toAdd = confirmed
        .where((c) => !c.messageIds.any(existing.containsKey))
        .toList();
    if (toAdd.isEmpty) return const ImportResult(0, balancesUpdated: true);

    // The halves saved earlier become the whole transfer.
    final before = <Transaction>[], after = <Transaction>[];
    final whole = <ImportCandidate>{};
    for (final c in toAdd) {
      final half = existing[c.replaces?.id];
      if (half == null || !c.isTransfer || half.type == 'transfer') continue;
      whole.add(c);
      before.add(half);
      after.add(
        Transaction.fromJson({
          ...half.toJson(),
          'description': c.description,
          'amount': c.amount,
          'type': 'transfer',
          'category': 'Transfer',
          'accountId': c.accountId,
          'toAccountId': c.toAccountId,
          'updatedAt': DateTime.now().toIso8601String(),
        }),
      );
    }

    final transactions = [
      for (final c in toAdd)
        if (!whole.contains(c))
          Transaction(
            id: c.message.id,
            description: c.description,
            amount: c.amount,
            category: c.isTransfer ? 'Transfer' : c.category ?? kUncategorized,
            type: c.type,
            date: c.message.date,
            upiId: c.message.upiId,
            notes: [
              _importedNote,
              if (c.message.last4 != null) 'A/C ••${c.message.last4}',
              if (c.message.reference != null) 'Ref ${c.message.reference}',
            ].join(' · '),
            accountId: c.accountId,
            toAccountId: c.isTransfer ? c.toAccountId : null,
            additionalCategories: c.isTransfer ? null : [...c.tags],
          ),
    ];
    if (transactions.isNotEmpty) {
      await DataManager.addTransactions(transactions);
    }
    if (after.isNotEmpty) await DataManager.updateTransactions(after);
    await _updateHandled(
      (handled) => handled.addAll(toAdd.expand((c) => c.messageIds)),
    );
    await addMessageTexts({
      for (final c in toAdd)
        if (c.lacksCategory) c.message.id: c.message.snippet,
    });

    try {
      await TransactionBalanceService.update(
        removed: before,
        added: [...transactions, ...after],
      );
      return ImportResult(toAdd.length, balancesUpdated: true);
    } catch (_) {
      return ImportResult(toAdd.length, balancesUpdated: false);
    }
  }
}
