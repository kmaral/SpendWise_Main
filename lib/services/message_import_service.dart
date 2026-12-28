import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/data_manager.dart';
import '../models/models.dart';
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
  String? accountId;

  /// A transaction with the same amount, type and day already exists.
  bool possibleDuplicate = false;

  ImportCandidate(this.message)
    : messageIds = {message.id},
      description =
          message.merchant ??
          (message.type == 'income' ? 'Money received' : 'Payment'),
      amount = message.amount,
      type = message.type;
}

class ImportResult {
  final int added;
  final bool balancesUpdated;
  const ImportResult(this.added, {required this.balancesUpdated});
}

class MessageImportService {
  MessageImportService._();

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
    await prefs.setString(
      _textsKey,
      json.encode({..._texts(prefs), ...texts}),
    );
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
            t.type == c.type &&
            (t.amount - c.amount).abs() < 0.005 &&
            t.date.year == c.message.date.year &&
            t.date.month == c.message.date.month &&
            t.date.day == c.message.date.day,
      );
    }
    return candidates;
  }

  static Category? findCategory(
    List<Category> categories,
    String? name,
    String type,
  ) => categories
      .where(
        (c) => c.isFor(type) && c.name.toLowerCase() == name?.toLowerCase(),
      )
      .firstOrNull;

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

  static Future<void> ignore(ImportCandidate c) => _updateHandled(
    (handled) => handled.addAll(c.messageIds),
  );

  static Future<void> undoIgnore(ImportCandidate c) => _updateHandled(
    (handled) => handled.removeAll(c.messageIds),
  );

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
      for (final t in await DataManager.getTransactions()) t.id,
    };
    final toAdd = confirmed
        .where((c) => !c.messageIds.any(existing.contains))
        .toList();
    if (toAdd.isEmpty) return const ImportResult(0, balancesUpdated: true);

    final transactions = [
      for (final c in toAdd)
        Transaction(
          id: c.message.id,
          description: c.description,
          amount: c.amount,
          category: c.category ?? kUncategorized,
          type: c.type,
          date: c.message.date,
          upiId: c.message.upiId,
          notes: [
            'Imported from SMS',
            if (c.message.last4 != null) 'A/C ••${c.message.last4}',
            if (c.message.reference != null) 'Ref ${c.message.reference}',
          ].join(' · '),
          accountId: c.accountId,
          additionalCategories: [...c.tags],
        ),
    ];
    await DataManager.addTransactions(transactions);
    await _updateHandled(
      (handled) => handled.addAll(toAdd.expand((c) => c.messageIds)),
    );
    await addMessageTexts({
      for (final c in toAdd)
        if (c.category == null) c.message.id: c.message.snippet,
    });

    try {
      await TransactionBalanceService.update(added: transactions);
      return ImportResult(toAdd.length, balancesUpdated: true);
    } catch (_) {
      return ImportResult(toAdd.length, balancesUpdated: false);
    }
  }
}
