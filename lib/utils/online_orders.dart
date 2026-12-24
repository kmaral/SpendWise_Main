import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import 'period.dart';

enum StoreKind {
  food('Food delivery', Icons.delivery_dining, 'food'),
  grocery('Groceries', Icons.local_grocery_store_outlined, 'grocer'),
  shopping('Shopping', Icons.shopping_bag_outlined, 'shopping'),
  health('Medicines', Icons.local_pharmacy_outlined, 'health'),
  other('Your stores', Icons.storefront_outlined, 'shopping');

  const StoreKind(this.label, this.icon, this.categoryHint);
  final String label;
  final IconData icon;

  /// Part of the category name an order here most likely belongs to.
  final String categoryHint;
}

class OnlineStore {
  final String name;
  final StoreKind kind;
  final RegExp _pattern;

  OnlineStore(this.name, this.kind, String pattern)
    : _pattern = RegExp(pattern, caseSensitive: false);

  /// Matches the name as a whole word, so "Ola" isn't found in "Chocolate".
  OnlineStore.custom(String name)
    : this(
        name,
        StoreKind.other,
        '(?<![a-z0-9])${RegExp.escape(name)}(?![a-z0-9])',
      );
}

/// Food delivery, grocery and shopping apps, recognised from a transaction's
/// title, UPI ID or notes. Nothing extra is stored on the transaction, so
/// past ones count too.
class OnlineStores {
  OnlineStores._();

  /// First match wins: Instamart payments also mention Swiggy.
  static final builtIn = [
    OnlineStore('Instamart', StoreKind.grocery, r'instamart'),
    OnlineStore(
      'Zomato',
      StoreKind.food,
      r'zomato|\beternal (?:ltd|limited)\b',
    ),
    OnlineStore('Swiggy', StoreKind.food, r'swiggy|bundl tech'),
    OnlineStore('EatSure', StoreKind.food, r'\beat ?sure\b'),
    OnlineStore('Magicpin', StoreKind.food, r'magicpin'),
    OnlineStore(
      'Blinkit',
      StoreKind.grocery,
      r'blinkit|grofers|blink commerce',
    ),
    OnlineStore('Zepto', StoreKind.grocery, r'\bzepto|kiranakart'),
    OnlineStore(
      'BigBasket',
      StoreKind.grocery,
      r'big ?basket|\bbb ?(?:daily|now)\b',
    ),
    OnlineStore('JioMart', StoreKind.grocery, r'jio ?mart'),
    OnlineStore('DMart Ready', StoreKind.grocery, r'd-?mart ready'),
    OnlineStore('Dunzo', StoreKind.grocery, r'\bdunzo'),
    OnlineStore('Licious', StoreKind.grocery, r'\blicious'),
    OnlineStore('Country Delight', StoreKind.grocery, r'country ?delight'),
    OnlineStore(
      'Amazon',
      StoreKind.shopping,
      r'\bamazon(?! ?(?:prime|web|music))|\bamzn',
    ),
    OnlineStore('Flipkart', StoreKind.shopping, r'flipkart'),
    OnlineStore('Myntra', StoreKind.shopping, r'myntra'),
    OnlineStore('Meesho', StoreKind.shopping, r'meesho|fashnear'),
    OnlineStore('Ajio', StoreKind.shopping, r'\bajio'),
    OnlineStore('Nykaa', StoreKind.shopping, r'nykaa'),
    OnlineStore('Tata CLiQ', StoreKind.shopping, r'tata ?cliq'),
    OnlineStore('Snapdeal', StoreKind.shopping, r'snapdeal'),
    OnlineStore('Shopsy', StoreKind.shopping, r'\bshopsy'),
    OnlineStore('FirstCry', StoreKind.shopping, r'first ?cry'),
    OnlineStore('Tata 1mg', StoreKind.health, r'\b1mg'),
    OnlineStore('PharmEasy', StoreKind.health, r'pharmeasy'),
    OnlineStore('Netmeds', StoreKind.health, r'netmeds'),
  ];

  static const _customKey = 'customOnlineStores';

  /// Stores the user added. Kept only on this device.
  static List<OnlineStore> custom = [];

  static Iterable<OnlineStore> get all => builtIn.followedBy(custom);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    custom = [
      for (final name in prefs.getStringList(_customKey) ?? const <String>[])
        OnlineStore.custom(name),
    ];
  }

  /// Returns the store called [name], adding it if it isn't known yet.
  static Future<OnlineStore> add(String name) async {
    final known = all
        .where((s) => s.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    if (known != null) return known;
    final store = OnlineStore.custom(name);
    custom = [...custom, store];
    await _save();
    return store;
  }

  static Future<void> remove(OnlineStore store) async {
    custom = [...custom]..remove(store);
    await _save();
  }

  static Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_customKey, [for (final s in custom) s.name]);
  }

  static OnlineStore? of(Transaction t) {
    if (t.type == 'transfer') return null;
    final text = [t.description, t.upiId, t.notes].nonNulls.join('\n');
    return all.where((s) => s._pattern.hasMatch(text)).firstOrNull;
  }
}

/// Online orders within a stretch of time.
class OnlineSpending {
  /// Payments and refunds, newest first.
  final List<Transaction> transactions;
  final List<StoreSpending> stores;
  final double spent;

  /// Refunds and cashback; not subtracted from [spent].
  final double moneyBack;
  final int orders;

  OnlineSpending._(
    this.transactions,
    this.stores,
    this.spent,
    this.moneyBack,
    this.orders,
  );

  factory OnlineSpending.between(
    List<Transaction> all,
    DateTime start,
    DateTime end,
  ) {
    final transactions = <Transaction>[];
    final byStore = <OnlineStore, StoreSpending>{};
    var spent = 0.0, moneyBack = 0.0, orders = 0;
    for (final t in all) {
      if (t.date.isBefore(start) || !t.date.isBefore(end)) continue;
      final store = OnlineStores.of(t);
      if (store == null) continue;
      transactions.add(t);
      final entry = byStore.putIfAbsent(store, () => StoreSpending(store));
      entry.transactions.add(t);
      if (t.type == 'expense') {
        entry.spent += t.amount;
        entry.orders++;
        spent += t.amount;
        orders++;
      } else {
        moneyBack += t.amount;
      }
    }
    return OnlineSpending._(
      transactions..sort((a, b) => b.date.compareTo(a.date)),
      byStore.values.toList()..sort((a, b) => b.spent.compareTo(a.spent)),
      spent,
      moneyBack,
      orders,
    );
  }

  factory OnlineSpending.during(List<Transaction> all, Period period) =>
      OnlineSpending.between(all, period.start, period.end);

  /// The period before [period], cut at the same point if [period] is still
  /// running: comparing half a month with a whole one says nothing.
  factory OnlineSpending.before(List<Transaction> all, Period period) {
    final previous = period.previous;
    var end = previous.end;
    if (period.isCurrent) {
      final now = DateTime.now();
      // Counted in UTC, where every day has 24 hours.
      final days =
          DateTime.utc(now.year, now.month, now.day)
              .difference(
                DateTime.utc(
                  period.start.year,
                  period.start.month,
                  period.start.day,
                ),
              )
              .inDays +
          1;
      final p = previous.start;
      final samePoint = DateTime(p.year, p.month, p.day + days);
      if (samePoint.isBefore(end)) end = samePoint;
    }
    return OnlineSpending.between(all, previous.start, end);
  }
}

class StoreSpending {
  final OnlineStore store;
  final List<Transaction> transactions = [];
  double spent = 0;
  int orders = 0;

  StoreSpending(this.store);
}
