import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/data_manager.dart';
import '../models/models.dart';
import '../services/transaction_balance_service.dart';
import 'loan_math.dart';

enum RepeatEvery {
  week('Every week', 52 / 12),
  month('Every month', 1),
  quarter('Every 3 months', 1 / 3),
  year('Every year', 1 / 12);

  const RepeatEvery(this.label, this.perMonth);
  final String label;

  /// How often it comes in a month.
  final double perMonth;
}

/// A transaction that comes back, such as the rent or a SIP.
class Repeat {
  final String id;

  /// What is added each time; its own date and id don't matter.
  final Transaction template;
  final RepeatEvery every;

  /// The first time.
  final DateTime start;

  /// How many times are dealt with: added, or skipped.
  final int done;

  /// Added without asking.
  final bool auto;
  final bool paused;

  const Repeat({
    required this.id,
    required this.template,
    required this.every,
    required this.start,
    this.done = 0,
    this.auto = true,
    this.paused = false,
  });

  DateTime dateOf(int n) {
    // On the 31st is on the last day of a shorter month, and then on the 31st
    // again: always counted from the start.
    final day = every == RepeatEvery.week
        ? DateTime(start.year, start.month, start.day + 7 * n)
        : addMonths(
            start,
            n *
                switch (every) {
                  RepeatEvery.quarter => 3,
                  RepeatEvery.year => 12,
                  _ => 1,
                },
          );
    return DateTime(day.year, day.month, day.day, start.hour, start.minute);
  }

  DateTime get next => dateOf(done);

  bool isDue(DateTime now) => !paused && !next.isAfter(now);

  Repeat copyWith({int? done, bool? paused}) => Repeat(
    id: id,
    template: template,
    every: every,
    start: start,
    done: done ?? this.done,
    auto: auto,
    paused: paused ?? this.paused,
  );

  /// The same, leaving out the times before today.
  Repeat fromToday(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    var n = done;
    while (dateOf(n).isBefore(today)) {
      n++;
    }
    return copyWith(done: n);
  }

  /// The transaction for the next time.
  Transaction get upcoming {
    final date = next;
    String two(int n) => '$n'.padLeft(2, '0');
    return Transaction.fromJson({
      ...template.toJson(),
      'id': 'repeat_${id}_${date.year}${two(date.month)}${two(date.day)}',
      'date': date.toIso8601String(),
      'createdAt': null,
      'updatedAt': null,
    });
  }

  Map<String, Object> _toJson() => {
    'id': id,
    'template': template.toJson(),
    'every': every.name,
    'start': start.toIso8601String(),
    'done': done,
    'auto': auto,
    'paused': paused,
  };

  static Repeat? _fromJson(Map<String, dynamic> json) {
    final every = RepeatEvery.values.asNameMap()[json['every']];
    return every == null
        ? null
        : Repeat(
            id: json['id'] as String,
            template: Transaction.fromJson(
              json['template'] as Map<String, dynamic>,
            ),
            every: every,
            start: DateTime.parse(json['start'] as String),
            done: json['done'] as int? ?? 0,
            auto: json['auto'] != false,
            paused: json['paused'] == true,
          );
  }
}

/// The repeating transactions. Kept only on this device, so that two devices
/// never both add them.
abstract final class Repeats {
  static const _key = 'repeats';

  /// The one that comes next first.
  static final all = ValueNotifier<List<Repeat>>(const []);

  static List<Repeat> waiting(DateTime now) => [
    for (final r in all.value)
      if (!r.auto && r.isDue(now)) r,
  ];

  /// The repeat that [t] started, or that added it.
  static Repeat? of(Transaction t) => all.value
      .where((r) => t.id == r.id || t.id.startsWith('repeat_${r.id}_'))
      .firstOrNull;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      _show([
        for (final r in json.decode(prefs.getString(_key) ?? '[]') as List)
          ?Repeat._fromJson(r as Map<String, dynamic>),
      ]);
    } on FormatException {
      _show(const []);
    }
  }

  static void _show(List<Repeat> list) => all.value = [...list]
    ..sort(
      (a, b) =>
          a.paused == b.paused ? a.next.compareTo(b.next) : (a.paused ? 1 : -1),
    );

  static Future<void> _put(List<Repeat> list) async {
    _show(list);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      json.encode([for (final r in list) r._toJson()]),
    );
  }

  static Future<void> save(Repeat repeat) => _put([
    for (final r in all.value)
      if (r.id != repeat.id) r,
    repeat,
  ]);

  static Future<void> remove(Repeat repeat) => _put([
    for (final r in all.value)
      if (r.id != repeat.id) r,
  ]);

  /// Leaves out the next time.
  static Future<void> skip(Repeat r) => save(r.copyWith(done: r.done + 1));

  /// Adds the next time of [r] now.
  static Future<void> add(Repeat r) async {
    final t = r.upcoming;
    if (!(await DataManager.getTransactions()).any((o) => o.id == t.id)) {
      await _add(t);
    }
    await skip(r);
    DataManager.changes.value++;
  }

  static Future<void> _add(Transaction t) async {
    await DataManager.saveTransaction(t);
    await TransactionBalanceService.update(added: [t]);
  }

  static bool _adding = false;

  /// Adds those that are due and don't need asking. Returns how many.
  static Future<int> addDue({DateTime? now}) async {
    final today = now ?? DateTime.now();
    if (_adding || !all.value.any((r) => r.auto && r.isDue(today))) return 0;
    _adding = true;
    try {
      if (!await DataManager.canTrustReads()) return 0;
      final (transactions, accounts, cards, loans) = await (
        DataManager.getTransactions(),
        DataManager.getAccounts(),
        DataManager.getCreditCards(),
        DataManager.getLoans(),
      ).wait;
      final known = {
        for (final a in accounts) a.id,
        for (final c in cards) 'card_${c.id}',
        for (final l in loans)
          if (l.isActive) 'loan_${l.id}',
      };
      var added = 0;
      for (var r in [...all.value]) {
        if (!r.auto) continue;
        while (r.isDue(today)) {
          final t = r.upcoming;
          if ([
            t.accountId,
            t.toAccountId,
          ].nonNulls.any((id) => !known.contains(id))) {
            // Its account is gone, or its loan is paid off.
            await save(r.copyWith(paused: true));
            break;
          }
          if (!transactions.any((o) => o.id == t.id || _same(o, t))) {
            await _add(t);
            added++;
          }
          r = r.copyWith(done: r.done + 1);
          await save(r);
        }
      }
      if (added > 0) DataManager.changes.value++;
      return added;
    } finally {
      _adding = false;
    }
  }

  /// Whether [o] is this payment already, from an SMS or added by hand.
  static bool _same(Transaction o, Transaction t) =>
      o.type == t.type &&
      (o.amount - t.amount).abs() < 0.005 &&
      o.date.difference(t.date).abs() <= const Duration(days: 3) &&
      !o.id.startsWith('repeat_') &&
      ((o.notes ?? '').startsWith('Imported from SMS') ||
          o.description.trim().toLowerCase() ==
              t.description.trim().toLowerCase());
}
