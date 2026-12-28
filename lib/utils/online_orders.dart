import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../data/brands.dart';
import 'logos.dart';
import 'period.dart';

enum StoreKind {
  food('Food delivery', Icons.delivery_dining, 'food'),
  grocery('Groceries', Icons.local_grocery_store_outlined, 'grocer'),
  shopping('Shopping', Icons.shopping_bag_outlined, 'shopping'),
  health('Medicines', Icons.local_pharmacy_outlined, 'health'),
  services('Services', Icons.home_repair_service_outlined, 'service'),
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

  /// Other names it goes by on payments.
  final List<String> aliases;

  /// The logo the user chose; see [logo].
  final String? chosenLogo;

  /// For one that is known from the start: its own name, however the user
  /// calls it.
  final String? original;
  final List<RegExp> _patterns;

  OnlineStore(this.name, this.kind, String pattern)
    : original = name,
      aliases = const [],
      chosenLogo = null,
      _patterns = [RegExp(pattern, caseSensitive: false)];

  /// One the user made or, with [changing], changed.
  OnlineStore.custom(
    this.name, {
    this.kind = StoreKind.other,
    this.aliases = const [],
    this.chosenLogo,
    OnlineStore? changing,
  }) : original = changing?.original,
       _patterns = [
         if (changing?.original != null) changing!._patterns.first,
         for (final n in [name, ...aliases]) _wholeWord(n),
       ];

  /// Not as part of a word, so "Ola" isn't found in "Chocolate".
  static RegExp _wholeWord(String name) => RegExp(
    '(?<![a-z0-9])${RegExp.escape(name)}(?![a-z0-9])',
    caseSensitive: false,
  );

  bool isIn(String text) => _patterns.any((p) => p.hasMatch(text));

  String? get logo {
    if (chosenLogo != null) return chosenLogo;
    if (storeLogos[original] case final own?) return 'brands/$own';
    return Logos.named(name);
  }

  // Names are unique, and a changed store is still the same one on a page
  // that is open meanwhile.
  @override
  bool operator ==(Object other) =>
      other is OnlineStore && other.name.toLowerCase() == name.toLowerCase();

  @override
  int get hashCode => name.toLowerCase().hashCode;

  Map<String, Object?> _toJson() => {
    'name': name,
    'kind': kind.name,
    if (aliases.isNotEmpty) 'aliases': aliases,
    if (chosenLogo != null) 'logo': chosenLogo,
    if (original != null) 'original': original,
  };

  static OnlineStore _fromJson(Map<String, dynamic> json) => OnlineStore.custom(
    json['name'] as String,
    kind: StoreKind.values.asNameMap()[json['kind']] ?? StoreKind.other,
    aliases: [...?(json['aliases'] as List?)?.cast<String>()],
    chosenLogo: json['logo'] as String?,
    changing: OnlineStores.builtIn
        .where((s) => s.original == json['original'])
        .firstOrNull,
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
    OnlineStore(
      'Urban Company',
      StoreKind.services,
      r'urban ?(?:company|clap)',
    ),
  ];

  /// Where stores were kept when they had only a name.
  static const _oldKey = 'customOnlineStores';
  static const _key = 'onlineStores';

  /// Stores the user added. Kept only on this device, like the changes to
  /// those known from the start.
  static List<OnlineStore> get custom => _custom;
  static List<OnlineStore> _custom = [];
  static set custom(List<OnlineStore> stores) {
    _custom = stores;
    _found.clear();
  }

  /// Changed ones, by their original name.
  static Map<String, OnlineStore> _changed = {};

  /// Original names of those the user deleted.
  static Set<String> _deleted = {};

  static List<OnlineStore> get deleted => [
    for (final s in builtIn)
      if (_deleted.contains(s.original)) s,
  ];

  /// The store found in each text so far. Every page goes over all the
  /// transactions several times, and matching them is slow.
  static final Map<String, OnlineStore?> _found = {};

  static Iterable<OnlineStore> get all => [
    for (final s in builtIn)
      if (!_deleted.contains(s.original)) _changed[s.original] ?? s,
    ...custom,
  ];

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    var saved = const <String, dynamic>{};
    try {
      if (prefs.getString(_key) case final text?) {
        saved = json.decode(text) as Map<String, dynamic>;
      }
    } on FormatException {
      // Unreadable: start over with the usual stores.
    }
    List<OnlineStore> stores(String key) => [
      for (final s in saved[key] as List? ?? const [])
        OnlineStore._fromJson(s as Map<String, dynamic>),
    ];
    _changed = {
      for (final s in stores('changed'))
        if (s.original case final original?) original: s,
    };
    _deleted = {...?(saved['deleted'] as List?)?.cast<String>()};
    custom = saved.isNotEmpty
        ? stores('custom')
        : [
            for (final name in prefs.getStringList(_oldKey) ?? const <String>[])
              OnlineStore.custom(name),
          ];
  }

  /// The store called [name], if there is one besides [except].
  static OnlineStore? called(String name, {OnlineStore? except}) => all
      .where(
        (s) => s != except && s.name.toLowerCase() == name.trim().toLowerCase(),
      )
      .firstOrNull;

  /// Returns the store called [name], adding it if it isn't known yet.
  static Future<OnlineStore> add(String name) async {
    if (called(name) case final known?) return known;
    await save(OnlineStore.custom(name.trim()));
    return called(name)!;
  }

  /// Adds [store], or puts it in the place of [old].
  static Future<void> save(OnlineStore store, {OnlineStore? old}) async {
    // One deleted before comes back under its own name.
    final again = old != null
        ? null
        : deleted
              .where((s) => s.name.toLowerCase() == store.name.toLowerCase())
              .firstOrNull;
    final original = old?.original ?? again?.original;
    if (again != null) {
      _deleted.remove(original);
      if (store.kind != StoreKind.other || store.chosenLogo != null) {
        _changed[original!] = _changing(store, again);
      }
    } else if (original != null) {
      _changed[original] = _changing(store, old!);
    } else if (old != null) {
      _custom = [for (final s in _custom) s == old ? store : s];
    } else {
      _custom = [..._custom, store];
    }
    await _save();
  }

  static OnlineStore _changing(OnlineStore store, OnlineStore from) =>
      OnlineStore.custom(
        store.name,
        kind: store.kind,
        aliases: store.aliases,
        chosenLogo: store.chosenLogo,
        changing: from,
      );

  /// Its payments stay; they are just no online orders anymore.
  static Future<void> remove(OnlineStore store) async {
    if (store.original case final original?) {
      _deleted.add(original);
      _changed.remove(original);
    } else {
      _custom = [..._custom]..remove(store);
    }
    await _save();
  }

  static Future<void> restore(OnlineStore store) async {
    _deleted.remove(store.original);
    await _save();
  }

  static Future<void> _save() async {
    _found.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      json.encode({
        'custom': [for (final s in _custom) s._toJson()],
        'changed': [for (final s in _changed.values) s._toJson()],
        'deleted': [..._deleted],
      }),
    );
  }

  static OnlineStore? of(Transaction t) {
    if (t.type == 'transfer') return null;
    final text = [t.description, t.upiId, t.notes].nonNulls.join('\n');
    return _found.putIfAbsent(text, () => inText(text));
  }

  /// The user's own come first: they may be more exact, like "Amazon Fresh".
  static OnlineStore? inText(String text) =>
      custom.where((s) => s.isIn(text)).firstOrNull ??
      all.where((s) => s.original != null && s.isIn(text)).firstOrNull;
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
    Iterable<Transaction> all,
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
      OnlineSpending.between(
        // Several chosen periods can have gaps between them.
        all.where((t) => period.contains(t.date)),
        period.start,
        period.end,
      );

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
