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

/// Narrows a page down to one source, any of some categories and any of some
/// tags. Food and Travel with the tag Goa Trip: what went to either of them
/// on that trip.
class TransactionFilter {
  /// Null for all.
  final MoneySource? source;

  /// Empty for all.
  final Set<String> categories;

  /// Empty for all.
  final Set<String> tags;

  const TransactionFilter({
    this.source,
    this.categories = const {},
    this.tags = const {},
  });

  bool get isActive => count > 0;

  /// How many separate choices are in effect.
  int get count => (source == null ? 0 : 1) + categories.length + tags.length;

  bool matches(Transaction t) =>
      (source?.matches(t) ?? true) &&
      (categories.isEmpty || categories.contains(categoryOf(t))) &&
      (tags.isEmpty || t.tags.any(tags.contains));

  TransactionFilter withSource(MoneySource? source) =>
      TransactionFilter(source: source, categories: categories, tags: tags);

  TransactionFilter toggleCategory(String name) => TransactionFilter(
    source: source,
    categories: _toggled(categories, name),
    tags: tags,
  );

  TransactionFilter toggleTag(String name) => TransactionFilter(
    source: source,
    categories: categories,
    tags: _toggled(tags, name),
  );

  static Set<String> _toggled(Set<String> names, String name) =>
      names.contains(name) ? names.difference({name}) : {...names, name};

  /// The name [t] is filtered by; null for a transfer without a category.
  static String? categoryOf(Transaction t) => needsCategory(t)
      ? kUncategorized
      : t.category.isEmpty
      ? null
      : t.category;
}
