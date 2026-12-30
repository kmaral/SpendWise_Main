import 'package:flutter/material.dart';

import '../models/models.dart';
import 'online_orders.dart';
import 'uncategorized.dart';

/// Where a transaction's money moved, as far as filters are concerned.
enum MoneySource {
  accounts('Accounts', Icons.account_balance_wallet),
  cards('Cards', Icons.credit_card),
  loans('Loans', Icons.account_balance),
  online('Online orders', Icons.shopping_bag_outlined);

  const MoneySource(this.label, this.icon);
  final String label;
  final IconData icon;

  bool matches(Transaction t) {
    final id = t.accountId;
    return switch (this) {
      accounts =>
        id != null && !id.startsWith('card_') && !id.startsWith('loan_'),
      cards => id?.startsWith('card_') ?? false,
      loans => id?.startsWith('loan_') ?? false,
      online => OnlineStores.of(t) != null,
    };
  }
}

/// Narrows a page down. Each kind of choice leaves out what doesn't match it;
/// within one kind any of the choices will do. Food and Travel with the tag
/// Goa Trip: what went to either of them on that trip.
class TransactionFilter {
  /// Null for all.
  final MoneySource? source;

  /// Empty for all, like the ones below.
  final Set<String> categories;
  final Set<String> tags;

  /// Of 'expense', 'income' and 'transfer'.
  final Set<String> types;

  /// The names of particular accounts, cards or loans by their id, as in
  /// [Transaction.accountId]. A transfer matches on both sides.
  final Map<String, String> accounts;

  /// The names of payment methods by their id.
  final Map<String, String> methods;

  /// Null for no limit; the amounts themselves are included.
  final double? from, to;

  const TransactionFilter({
    this.source,
    this.categories = const {},
    this.tags = const {},
    this.types = const {},
    this.accounts = const {},
    this.methods = const {},
    this.from,
    this.to,
  });

  static const typeLabels = {
    'expense': 'Expense',
    'income': 'Income',
    'transfer': 'Transfer',
  };

  bool get isActive => count > 0;
  bool get hasAmount => from != null || to != null;

  /// How many separate choices are in effect.
  int get count =>
      (source == null ? 0 : 1) +
      categories.length +
      tags.length +
      types.length +
      accounts.length +
      methods.length +
      (hasAmount ? 1 : 0);

  bool matches(Transaction t) =>
      (source?.matches(t) ?? true) &&
      (categories.isEmpty || categories.contains(categoryOf(t))) &&
      (tags.isEmpty || t.tags.any(tags.contains)) &&
      (types.isEmpty || types.contains(t.type)) &&
      (accounts.isEmpty || accountsOf(t).any(accounts.containsKey)) &&
      (methods.isEmpty || methods.containsKey(t.paymentMethodId)) &&
      (from == null || t.amount > from! - 0.005) &&
      (to == null || t.amount < to! + 0.005);

  /// What the money of [t] went from and to.
  static List<String> accountsOf(Transaction t) => [
    ?t.accountId,
    if (t.type == 'transfer') ?t.toAccountId,
  ];

  TransactionFilter _with({
    MoneySource? Function()? source,
    Set<String>? categories,
    Set<String>? tags,
    Set<String>? types,
    Map<String, String>? accounts,
    Map<String, String>? methods,
    (double?, double?)? amount,
  }) => TransactionFilter(
    source: source == null ? this.source : source(),
    categories: categories ?? this.categories,
    tags: tags ?? this.tags,
    types: types ?? this.types,
    accounts: accounts ?? this.accounts,
    methods: methods ?? this.methods,
    from: amount == null ? from : amount.$1,
    to: amount == null ? to : amount.$2,
  );

  TransactionFilter withSource(MoneySource? source) =>
      _with(source: () => source);

  TransactionFilter toggleCategory(String name) =>
      _with(categories: _toggled(categories, name));

  TransactionFilter toggleTag(String name) => _with(tags: _toggled(tags, name));

  TransactionFilter toggleType(String type) =>
      _with(types: _toggled(types, type));

  TransactionFilter toggleAccount(String id, String name) =>
      _with(accounts: _toggledEntry(accounts, id, name));

  TransactionFilter toggleMethod(String id, String name) =>
      _with(methods: _toggledEntry(methods, id, name));

  /// The smaller amount first, whichever way round they are given.
  TransactionFilter withAmount(double? from, double? to) => _with(
    amount: from != null && to != null && from > to ? (to, from) : (from, to),
  );

  TransactionFilter get anyCategory => _with(categories: const {});
  TransactionFilter get anyTag => _with(tags: const {});

  static Set<String> _toggled(Set<String> names, String name) =>
      names.contains(name) ? names.difference({name}) : {...names, name};

  static Map<String, String> _toggledEntry(
    Map<String, String> all,
    String id,
    String name,
  ) => all.containsKey(id) ? ({...all}..remove(id)) : {...all, id: name};

  /// The name [t] is filtered by; null for a transfer without a category.
  static String? categoryOf(Transaction t) => needsCategory(t)
      ? kUncategorized
      : t.category.isEmpty
      ? null
      : t.category;
}
