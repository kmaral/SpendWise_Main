import 'dart:math';

import 'loan_math.dart' show addMonths;

/// How often a deposit's interest is added to it.
enum Compounding {
  monthly('Monthly', 12),
  quarterly('Quarterly', 4),
  yearly('Yearly', 1);

  const Compounding(this.label, this.perYear);
  final String label;
  final int perYear;

  int get months => 12 ~/ perYear;

  static Compounding? named(Object? name) =>
      values.where((c) => c.name == name).firstOrNull;
}

/// Money put into an investment after it was started, and how many units it
/// bought where those are counted.
typedef AddedAmount = ({DateTime date, double amount, double? units});

/// One row of a deposit's growth: where it stands on [date], and the
/// interest added since the row before.
typedef DepositRow = ({
  DateTime date,
  double invested,
  double interest,
  double value,
});

/// A fixed deposit, or a recurring one that takes [amount] every month.
class Deposit {
  final double amount;
  final bool recurring;

  /// Percent a year.
  final double rate;
  final Compounding compounding;
  final DateTime start;
  final DateTime maturity;

  /// Extra money put in along the way. It earns the same rate from its own
  /// date.
  final List<AddedAmount> added;

  /// Dates only, so a time of day can't shift a payment.
  Deposit({
    required this.amount,
    required this.recurring,
    required this.rate,
    required this.compounding,
    required DateTime start,
    required DateTime maturity,
    this.added = const [],
  }) : start = _day(start),
       maturity = _day(maturity);

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static int _days(DateTime from, DateTime to) => DateTime.utc(
    to.year,
    to.month,
    to.day,
  ).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

  /// Whole months between two dates.
  static int _months(DateTime from, DateTime to) {
    final months = (to.year - from.year) * 12 + to.month - from.month;
    return addMonths(from, months).isAfter(to) ? months - 1 : months;
  }

  /// How many payments go in: one, or one for each month of a recurring one.
  int get payments => recurring ? max(1, _months(start, maturity)) : 1;

  int _paidBy(DateTime date) =>
      date.isBefore(start) ? 0 : min(payments, _months(start, date) + 1);

  /// The day an extra amount counts from: never outside the deposit's term.
  DateTime _from(AddedAmount a) {
    final day = _day(a.date);
    if (day.isBefore(start)) return start;
    return day.isAfter(maturity) ? maturity : day;
  }

  double get totalAdded => added.fold(0, (s, a) => s + a.amount);

  double investedOn(DateTime date) {
    final day = _day(date);
    return added
        .where((a) => !_from(a).isAfter(day))
        .fold(amount * _paidBy(day), (s, a) => s + a.amount);
  }

  double get _perPeriod => rate / 100 / compounding.perYear;

  /// What the deposit is worth on [date]. It stops growing once it matures.
  double valueOn(DateTime date) {
    var day = _day(date);
    if (day.isAfter(maturity)) day = maturity;
    if (day.isBefore(start)) return 0;

    var value = 0.0;
    for (var i = 0; i < _paidBy(day); i++) {
      value += _grown(amount, addMonths(start, i), day);
    }
    for (final a in added) {
      final from = _from(a);
      if (!from.isAfter(day)) value += _grown(a.amount, from, day);
    }
    return value;
  }

  /// What [paid] on [from] has become by [day].
  double _grown(double paid, DateTime from, DateTime day) {
    final months = _months(from, day);
    if (!recurring) {
      // Compounded for whole periods, simple interest for the days left over.
      final periods = months ~/ compounding.months;
      final last = addMonths(from, periods * compounding.months);
      return paid *
          pow(1 + _perPeriod, periods) *
          (1 + rate / 100 * _days(last, day) / 365);
    }
    // Banks' usual formula: each payment compounds for as long as it's in,
    // parts of a period included.
    final years = months / 12 + _days(addMonths(from, months), day) / 365;
    return paid * pow(1 + _perPeriod, years * compounding.perYear);
  }

  double get maturityValue => valueOn(maturity);
  double get totalInvested => amount * payments + totalAdded;
  double get totalInterest => maturityValue - totalInvested;

  /// The growth at the end of every month, quarter or year, then at maturity.
  List<DepositRow> get rows {
    final result = <DepositRow>[];
    var earned = 0.0;
    void add(DateTime date) {
      // A payment made that same day belongs to the next row.
      final paid = recurring ? min(payments, max(1, _months(start, date))) : 1;
      final invested = added
          .where((a) => date == maturity || _from(a).isBefore(date))
          .fold(amount * paid, (s, a) => s + a.amount);
      final value = valueOn(date) - (investedOn(date) - invested);
      final total = value - invested;
      result.add((
        date: date,
        invested: invested,
        interest: total - earned,
        value: value,
      ));
      earned = total;
    }

    for (var i = 1; ; i++) {
      final date = addMonths(start, i * compounding.months);
      if (!date.isBefore(maturity)) break;
      add(date);
    }
    add(maturity);
    return result;
  }
}
