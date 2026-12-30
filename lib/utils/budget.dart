import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/ready_categories.dart';
import '../models/models.dart';
import 'logos.dart';
import 'period.dart';

/// The parts a budget is divided into. Every spending category is in one.
enum BudgetSection {
  needs('Needs', 'Day to day: food, shopping, travel', 'pictures/groceries'),
  required('Required', 'Has to be paid: rent, bills, EMIs', 'pictures/bills'),
  investment(
    'Investment',
    'Put aside: savings, SIPs, gold',
    'pictures/investment',
  );

  const BudgetSection(this.label, this.hint, this.logo);
  final String label;
  final String hint;
  final String logo;

  static const _required = {
    'rent',
    'home',
    'bills',
    'electricity',
    'water',
    'gas',
    'internet',
    'mobile',
    'home_loan',
    'loan',
    'emi',
    'credit_card',
    'insurance',
    'tax',
    'education',
    'medicine',
    'hospital',
    'health',
  };
  static const _investment = {
    'investment',
    'savings',
    'interest',
    'gold',
    'coins',
    'property',
    'retirement',
  };

  /// The one the user put [c] in, or else what its name suggests.
  static BudgetSection of(Category c) {
    if (values.asNameMap()[c.section] case final chosen?) return chosen;
    if (ReadyCategory.named(c.name) case final ready?) {
      return values.byName(ready.section);
    }
    final picture = Logos.named(c.name, was: c.icon)?.split('/').last;
    return _required.contains(picture)
        ? required
        : _investment.contains(picture)
        ? investment
        : needs;
  }
}

/// How a category is doing against its own budget. [period] is what that
/// covers: the whole month when a day is shown, the whole year for a yearly
/// one.
typedef BudgetUse = ({double limit, double spent, Period period});

/// Null without a budget.
BudgetUse? budgetUse(Category c, Period shown, Iterable<Transaction> all) {
  final monthly = c.budgetLimit ?? 0;
  if (monthly <= 0) return null;
  final period = c.budgetYearly && shown.unit != PeriodUnit.year
      ? shown.withUnit(PeriodUnit.year)
      : shown.budgetMonths == null
      ? shown.withUnit(PeriodUnit.month)
      : shown;
  var spent = 0.0;
  for (final t in all) {
    if (t.category == c.name && c.isFor(t.type) && period.contains(t.date)) {
      spent += t.amount;
    }
  }
  return (limit: monthly * period.budgetMonths!, spent: spent, period: period);
}

/// What may be spent in all, from one month on, and how it is divided.
class BudgetPlan {
  /// The first day of the first month it is for.
  final DateTime from;

  /// For a month or, if [yearly], for a year. 0 means there is no budget.
  final double amount;
  final bool yearly;

  /// In percent, 100 together.
  final Map<BudgetSection, int> shares;

  const BudgetPlan({
    required this.from,
    required this.amount,
    this.yearly = false,
    this.shares = usual,
  });

  static const usual = {
    BudgetSection.needs: 30,
    BudgetSection.required: 50,
    BudgetSection.investment: 20,
  };

  double get monthly => yearly ? amount / 12 : amount;

  double monthlyFor(BudgetSection s) => monthly * (shares[s] ?? 0) / 100;

  BudgetPlan _starting(DateTime from) =>
      BudgetPlan(from: from, amount: amount, yearly: yearly, shares: shares);

  Map<String, Object> _toJson() => {
    'from': from.toIso8601String(),
    'amount': amount,
    'yearly': yearly,
    'shares': {for (final e in shares.entries) e.key.name: e.value},
  };

  static BudgetPlan _fromJson(Map<String, dynamic> json) => BudgetPlan(
    from: DateTime.parse(json['from'] as String),
    amount: (json['amount'] as num).toDouble(),
    yearly: json['yearly'] as bool? ?? false,
    shares: {
      for (final s in BudgetSection.values)
        s: ((json['shares'] as Map?)?[s.name] as num?)?.toInt() ?? 0,
    },
  );
}

/// The budgets set so far. Kept only on this device.
abstract final class BudgetPlans {
  static const _key = 'budgetPlans';
  static List<BudgetPlan> _plans = [];

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      _plans = [
        for (final p in json.decode(prefs.getString(_key) ?? '[]') as List)
          BudgetPlan._fromJson(p as Map<String, dynamic>),
      ];
    } on FormatException {
      _plans = [];
    }
  }

  /// The one for the month [date] is in. The first also counts for the months
  /// before it, unless it was for that time only.
  static BudgetPlan? on(DateTime date) {
    if (_plans.isEmpty) return null;
    final plan = _plans.lastWhere(
      (p) => !p.from.isAfter(date),
      orElse: () => _plans.first,
    );
    return plan.amount > 0 ? plan : null;
  }

  static Iterable<DateTime> _monthsOf(Period period) sync* {
    for (final p in period.parts) {
      for (
        var month = DateTime(p.start.year, p.start.month);
        month.isBefore(p.end);
        month = DateTime(month.year, month.month + 1)
      ) {
        yield month;
      }
    }
  }

  /// What [section], or everything, may cost in [period]. Null if nothing is
  /// set for it.
  static double? limit(Period period, [BudgetSection? section]) {
    double? sum;
    for (final month in _monthsOf(period)) {
      final plan = on(month);
      if (plan == null) continue;
      sum =
          (sum ?? 0) +
          (section == null ? plan.monthly : plan.monthlyFor(section));
    }
    return sum;
  }

  /// How many months of [period] have a budget, of how many.
  static (int, int) coverage(Period period) {
    final months = _monthsOf(period).toList();
    return (months.where((m) => on(m) != null).length, months.length);
  }

  /// Uses [plan] from its first month on, or with [only] for just that month,
  /// or year if it is a yearly one.
  static Future<void> put(BudgetPlan plan, {bool only = false}) async {
    final from = plan.from;
    final until = !only
        ? null
        : plan.yearly
        ? DateTime(from.year + 1, from.month)
        : DateTime(from.year, from.month + 1);
    BudgetPlan nothing(DateTime from) => BudgetPlan(from: from, amount: 0);
    // Goes back to what there was after it.
    final after = until == null ? null : on(until) ?? nothing(until);
    final before = _plans.where((p) => p.from.isBefore(from));
    _plans = [
      if (only && before.isEmpty) nothing(DateTime(1900)),
      ...before,
      plan,
      if (until != null) ...[
        after!._starting(until),
        ..._plans.where((p) => p.from.isAfter(until)),
      ],
    ];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      json.encode([for (final p in _plans) p._toJson()]),
    );
  }
}
