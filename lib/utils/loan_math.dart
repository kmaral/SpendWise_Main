import 'dart:math';

/// [date] moved on by [months], staying on the last day of a shorter month
/// (31 Jan + 1 month is 28 Feb, not 3 Mar).
DateTime addMonths(DateTime date, int months) {
  final lastDay = DateTime(date.year, date.month + months + 1, 0);
  return DateTime(
    lastDay.year,
    lastDay.month,
    min(date.day, lastDay.day),
  );
}

/// The EMI that clears [balance] in [months] at [monthlyRate] (0.01 = 1%).
double emiFor(double balance, double monthlyRate, int months) {
  if (months <= 0) return 0;
  if (monthlyRate <= 0) return balance / months;
  return balance * monthlyRate / (1 - pow(1 + monthlyRate, -months));
}

/// The monthly rate at which [emi] clears [balance] in exactly [months].
double impliedMonthlyRate(double balance, double emi, int months) {
  if (balance <= 0 || months <= 0 || emi * months <= balance) return 0;
  var low = 0.0, high = 1.0;
  for (var i = 0; i < 60; i++) {
    final mid = (low + high) / 2;
    if (emiFor(balance, mid, months) < emi) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return (low + high) / 2;
}

/// How much of the money paid so far went to the loan itself. The rest was
/// interest.
///
/// Each EMI first pays the month's interest on what is still owed. An extra
/// payment goes entirely to the loan. Money in [totalPaid] that isn't in
/// [history] is taken to be EMIs paid before it.
double estimatePrincipalPaid({
  required double principal,
  required double monthlyRate,
  required double emi,
  required double totalPaid,
  List<({double amount, bool extra})> history = const [],
}) {
  if (monthlyRate <= 0 || emi <= 0) return totalPaid.clamp(0.0, principal);
  var balance = principal;

  void pay(double amount, {required bool extra}) {
    if (extra) {
      balance = max(0, balance - amount);
      return;
    }
    // No real loan has more than 100 years of EMIs.
    for (var i = 0; i < 1200 && amount > 0.005 && balance > 0; i++) {
      final part = min(amount, emi);
      balance = afterEmi(balance, monthlyRate, emi, part);
      amount -= part;
    }
  }

  final recorded = history.fold(0.0, (sum, p) => sum + p.amount);
  if (recorded > totalPaid + 0.005) {
    // The total was corrected downwards, so the history no longer adds up.
    pay(totalPaid, extra: false);
  } else {
    pay(totalPaid - recorded, extra: false);
    for (final p in history) {
      pay(p.amount, extra: p.extra);
    }
  }
  return principal - balance;
}

/// What is owed after paying [amount] towards an EMI. Part of an EMI covers
/// the same part of the month's interest.
double afterEmi(double balance, double monthlyRate, double emi, double amount) {
  final share = emi > 0 ? min(1.0, amount / emi) : 1.0;
  final interest = balance * monthlyRate * share;
  return max(0, balance - max(0, amount - interest));
}

/// The rate to plan the remaining EMIs with.
///
/// Banks fit the loan into a whole number of EMIs, so days of extra interest
/// at the start leave the balance slightly off the textbook schedule. When a
/// tiny change of rate makes it fit exactly, that is used: the interest left
/// is then "EMIs left x EMI - principal left", as on the bank's statement.
double planningRate(double balance, double monthlyRate, double emi) {
  if (balance <= 0 || monthlyRate <= 0 || balance * monthlyRate >= emi) {
    return monthlyRate;
  }
  final months =
      (-log(1 - balance * monthlyRate / emi) / log(1 + monthlyRate)).round();
  if (months < 1 || months * emi <= balance) return monthlyRate;
  final fitted = impliedMonthlyRate(balance, emi, months);
  return (fitted - monthlyRate).abs() * 1200 <= 0.25 ? fitted : monthlyRate;
}

typedef PlanMonth = ({double principal, double interest, double balance});

/// The payments still to come, one entry per month.
class LoanPlan {
  final List<PlanMonth> months;
  const LoanPlan(this.months);

  int get length => months.length;
  double get interest => months.fold(0.0, (sum, m) => sum + m.interest);

  /// Null when the payments never clear the loan.
  ///
  /// [once] is paid today, [monthly] with every EMI and [yearly] with every
  /// 12th EMI. All of it goes to the loan, and the EMI stays the same.
  static LoanPlan? of({
    required double balance,
    required double monthlyRate,
    required double emi,
    double once = 0,
    double monthly = 0,
    double yearly = 0,
  }) {
    final months = <PlanMonth>[];
    var left = balance - once;
    while (left > 0.5) {
      if (months.length >= 1200) return null;
      final interest = left * monthlyRate;
      final pay =
          emi + monthly + ((months.length + 1) % 12 == 0 ? yearly : 0);
      final principal = min(left, pay - interest);
      left -= principal;
      months.add((
        principal: principal,
        interest: interest,
        balance: max(0, left),
      ));
    }
    return LoanPlan(months);
  }
}
