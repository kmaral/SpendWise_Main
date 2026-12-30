import 'package:flutter/foundation.dart' show debugPrint;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../utils/budget.dart';
import '../utils/money_format.dart';
import '../utils/period.dart';
import '../utils/uncategorized.dart';
import 'notification_service.dart';

/// A budget that is nearly or quite used up.
class BudgetWarning {
  /// What it is about and since when, to say it once only.
  final String key;
  final String name;
  final double spent;
  final double limit;

  const BudgetWarning(this.key, this.name, this.spent, this.limit);

  bool get over => spent > limit + 0.005;
}

/// Tells the user when a budget runs out: once when it is nearly used up, and
/// once when it is.
abstract final class BudgetWarnings {
  static const _onKey = 'budgetWarnings';
  static const _atKey = 'budgetWarnAt';
  static const warnedKey = 'budgetWarned';

  /// The shares to choose from for "nearly", in percent.
  static const choices = [70, 80, 90];

  static Future<({bool on, int at})> settings() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      on: prefs.getBool(_onKey) ?? true,
      at: prefs.getInt(_atKey) ?? 80,
    );
  }

  static Future<void> save({required bool on, required int at}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onKey, on);
    await prefs.setInt(_atKey, at);
  }

  /// The budgets of this month, or year, of which [at] percent is used.
  static List<BudgetWarning> find(
    List<Category> categories,
    List<Transaction> transactions, {
    required int at,
    DateTime? now,
  }) {
    final month = Period(PeriodUnit.month, now ?? DateTime.now());
    final found = <BudgetWarning>[];
    void check(String id, String name, double spent, double? limit, Period p) {
      if (limit == null || limit <= 0 || spent < limit * at / 100) return;
      final day = p.start.toIso8601String().substring(0, 10);
      found.add(BudgetWarning('$day|${p.unit.name}|$id', name, spent, limit));
    }

    final bySection = <BudgetSection, double>{};
    var all = 0.0;
    final sections = {
      for (final c in categories)
        if (!c.isIncome) c.name: BudgetSection.of(c),
    };
    for (final t in transactions) {
      if (t.type != 'expense' || !month.contains(t.date)) continue;
      all += t.amount;
      if (needsCategory(t)) continue;
      final section =
          sections[t.category] ??
          BudgetSection.of(
            Category(id: '', name: t.category, icon: '', color: '#607D8B'),
          );
      bySection[section] = (bySection[section] ?? 0) + t.amount;
    }
    check('all', 'Your budget', all, BudgetPlans.limit(month), month);
    for (final s in BudgetSection.values) {
      // Putting more aside is nothing to be warned about.
      if (s == BudgetSection.investment) continue;
      check(
        s.name,
        s.label,
        bySection[s] ?? 0,
        BudgetPlans.limit(month, s),
        month,
      );
    }
    for (final c in categories) {
      if (c.isIncome || BudgetSection.of(c) == BudgetSection.investment) {
        continue;
      }
      if (budgetUse(c, month, transactions) case final use?) {
        check('c:${c.id}', c.name, use.spent, use.limit, use.period);
      }
    }
    return found;
  }

  static bool _checking = false;

  /// Shows what is new since the last time as one notification.
  static Future<void> check(
    List<Category> categories,
    List<Transaction> transactions, {
    required String currency,
    DateTime? now,
  }) async {
    if (_checking) return;
    _checking = true;
    try {
      final (:on, :at) = await settings();
      if (!on) return;
      final found = find(categories, transactions, at: at, now: now);
      final prefs = await SharedPreferences.getInstance();
      final warned = {...?prefs.getStringList(warnedKey)};
      String level(BudgetWarning w) => '${w.key}|${w.over ? 'over' : 'near'}';
      final news = [
        for (final w in found)
          if (!warned.contains(level(w)) &&
              // Back below it after having been over is no news either.
              !warned.contains('${w.key}|over'))
            w,
      ];
      if (news.isEmpty) return;
      // Told once they can be.
      if (!await NotificationService.areAllowed()) return;
      String money(double v) => formatMoney(v, currency, decimals: 0);
      news.sort((a, b) => a.over == b.over ? 0 : (a.over ? -1 : 1));
      await NotificationService.showBudgetWarning(
        news.length == 1
            ? news.single.over
                  ? '${news.single.name}: over budget'
                  : '${news.single.name}: '
                        '${(news.single.spent / news.single.limit * 100).floor()}'
                        '% used'
            : '${news.length} budgets need a look',
        [
          for (final w in news)
            w.over
                ? '${news.length > 1 ? '${w.name}: ' : ''}'
                      '${money(w.spent - w.limit)} over the ${money(w.limit)} '
                      'budget'
                : '${news.length > 1 ? '${w.name}: ' : ''}'
                      '${money(w.limit - w.spent)} left of ${money(w.limit)}',
        ].join('\n'),
      );
      // Those of last year are over.
      final year = '${(now ?? DateTime.now()).year}';
      await prefs.setStringList(warnedKey, [
        for (final key in warned)
          if (key.startsWith(year)) key,
        ...news.map(level),
      ]);
    } catch (e) {
      debugPrint('BudgetWarnings: not shown: $e');
    } finally {
      _checking = false;
    }
  }
}
