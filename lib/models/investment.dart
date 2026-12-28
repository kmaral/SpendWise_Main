import 'dart:math';

import '../utils/deposit_math.dart';

class Investment {
  String id;
  String name;
  String type; // mutual_fund | sip | stocks | fd | rd | ppf | nps | bonds | crypto | other
  /// Everything put in so far, [added] included.
  double investedAmount;
  double currentValue;
  DateTime startDate;
  DateTime? maturityDate;

  /// Extra amounts put in after the start.
  List<AddedAmount> added;

  // FD / RD. An RD's monthly payment is its [sipAmount].
  /// Percent a year. Without it the current value is entered by hand.
  double? interestRate;
  Compounding compounding;

  /// Who it is held with: a bank, broker or exchange. See [heldWithLabel].
  String? heldWith;

  // Mutual fund / SIP
  String? fundName;
  String? folioNumber;
  double? units;
  double? nav;

  // SIP specific
  double? sipAmount;
  int? sipDate;
  bool isSipActive;

  // Stocks / Crypto
  String? symbol;
  double? avgBuyPrice;

  String? notes;
  String? profileId;
  DateTime createdAt;

  Investment({
    required this.id,
    required this.name,
    required this.type,
    required this.investedAmount,
    required this.currentValue,
    required this.startDate,
    this.maturityDate,
    this.added = const [],
    this.heldWith,
    this.interestRate,
    this.compounding = Compounding.quarterly,
    this.fundName,
    this.folioNumber,
    this.units,
    this.nav,
    this.sipAmount,
    this.sipDate,
    this.isSipActive = true,
    this.symbol,
    this.avgBuyPrice,
    this.notes,
    this.profileId,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  /// The FD or RD to work the value out from, once everything it needs is
  /// filled in.
  Deposit? get deposit {
    final recurring = type == 'rd';
    if (type != 'fd' && !recurring) return null;
    final amount = recurring ? sipAmount ?? 0 : investedAmount - totalAdded;
    final rate = interestRate ?? 0;
    final maturity = maturityDate;
    if (amount <= 0 || rate <= 0 || maturity == null) return null;
    if (!maturity.isAfter(startDate)) return null;
    return Deposit(
      amount: amount,
      recurring: recurring,
      rate: rate,
      compounding: compounding,
      start: startDate,
      maturity: maturity,
      added: added,
    );
  }

  /// Brings a deposit up to what it is worth on [today].
  void refreshValue(DateTime today) {
    final d = deposit;
    if (d == null) return;
    // An FD's is what the rest is worked out from.
    if (d.recurring) investedAmount = d.investedOn(today);
    currentValue = d.valueOn(today);
  }

  double get totalAdded => added.fold(0, (s, a) => s + a.amount);

  /// This investment after [more] was put into it. What it is [worth] then is
  /// only used where that can't be worked out.
  Investment adding(AddedAmount more, {double? worth}) => _with(
    [...added, more]..sort((a, b) => a.date.compareTo(b.date)),
    more.amount,
    more.units ?? 0,
    worth,
  );

  /// This investment without one of its [added] amounts.
  Investment removing(AddedAmount one) => _with(
    [...added]..remove(one),
    -one.amount,
    -(one.units ?? 0),
    null,
  );

  Investment _with(
    List<AddedAmount> added,
    double amount,
    double bought,
    double? worth,
  ) {
    // Rounded, so 0.1 and 0.2 make 0.3.
    double tidy(double v) => double.parse(v.toStringAsFixed(6));
    final after = Investment.fromJson(toJson())..added = added;
    after.investedAmount = max(0, tidy(investedAmount + amount));
    after.currentValue = worth ?? max(0, tidy(currentValue + amount));
    final had = units, each = avgBuyPrice;
    if (had != null && bought != 0) {
      final has = tidy(had + bought);
      after.units = max(0, has);
      if (each != null && has > 0) {
        after.avgBuyPrice = max(0, tidy((had * each + amount) / has));
      }
    }
    return after..refreshValue(DateTime.now());
  }

  double get gainLoss => currentValue - investedAmount;
  double get gainLossPct =>
      investedAmount > 0 ? (gainLoss / investedAmount * 100) : 0.0;
  bool get isPositive => gainLoss >= 0;

  /// Whether [type] is usually held with a bank.
  static bool heldWithBank(String type) =>
      const {'fd', 'rd', 'ppf', 'nps', 'gold', 'silver'}.contains(type);

  /// Whether [type] is usually bought through a broker.
  static bool heldWithBroker(String type) =>
      const {'stocks', 'mutual_fund', 'sip'}.contains(type);

  /// What to call [heldWith] for [type].
  static String heldWithLabel(String type) => heldWithBank(type)
      ? 'Bank Name'
      : switch (type) {
          'stocks' || 'mutual_fund' || 'sip' => 'Broker',
          'crypto' => 'Exchange',
          'bonds' => 'Issuer',
          _ => 'Company / Institution',
        };

  static String typeLabel(String type) {
    const labels = {
      'mutual_fund': 'Mutual Fund',
      'sip': 'SIP',
      'stocks': 'Stocks',
      'gold': 'Gold',
      'silver': 'Silver',
      'fd': 'Fixed Deposit',
      'rd': 'Recurring Deposit',
      'ppf': 'PPF',
      'nps': 'NPS',
      'bonds': 'Bonds',
      'crypto': 'Crypto',
      'other': 'Other',
    };
    return labels[type] ?? type;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'investedAmount': investedAmount,
        'currentValue': currentValue,
        'startDate': startDate.toIso8601String().split('T')[0],
        'maturityDate': maturityDate?.toIso8601String().split('T')[0],
        'added': [
          for (final a in added)
            {
              'date': a.date.toIso8601String().split('T')[0],
              'amount': a.amount,
              'units': a.units,
            },
        ],
        'heldWith': heldWith,
        'interestRate': interestRate,
        'compounding': compounding.name,
        'fundName': fundName,
        'folioNumber': folioNumber,
        'units': units,
        'nav': nav,
        'sipAmount': sipAmount,
        'sipDate': sipDate,
        'isSipActive': isSipActive,
        'symbol': symbol,
        'avgBuyPrice': avgBuyPrice,
        'notes': notes,
        'profileId': profileId,
        'createdAt': createdAt.toIso8601String(),
      };

  factory Investment.fromJson(Map<String, dynamic> json) {
    DateTime parseDate(dynamic v) {
      if (v is String) {
        try {
          return DateTime.parse(v);
        } catch (_) {}
      }
      return DateTime.now();
    }

    final investment = Investment(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      type: json['type'] ?? 'other',
      investedAmount: (json['investedAmount'] as num?)?.toDouble() ?? 0.0,
      currentValue: (json['currentValue'] as num?)?.toDouble() ?? 0.0,
      startDate: parseDate(json['startDate']),
      maturityDate:
          json['maturityDate'] != null ? parseDate(json['maturityDate']) : null,
      added: [
        for (final a in (json['added'] as List? ?? const []).whereType<Map>())
          (
            date: parseDate(a['date']),
            amount: (a['amount'] as num?)?.toDouble() ?? 0,
            units: (a['units'] as num?)?.toDouble(),
          ),
      ],
      heldWith: json['heldWith'],
      interestRate: (json['interestRate'] as num?)?.toDouble(),
      compounding:
          Compounding.named(json['compounding']) ?? Compounding.quarterly,
      fundName: json['fundName'],
      folioNumber: json['folioNumber'],
      units: (json['units'] as num?)?.toDouble(),
      nav: (json['nav'] as num?)?.toDouble(),
      sipAmount: (json['sipAmount'] as num?)?.toDouble(),
      sipDate: (json['sipDate'] as num?)?.toInt(),
      isSipActive: json['isSipActive'] as bool? ?? true,
      symbol: json['symbol'],
      avgBuyPrice: (json['avgBuyPrice'] as num?)?.toDouble(),
      notes: json['notes'],
      profileId: json['profileId'],
      createdAt:
          json['createdAt'] != null ? parseDate(json['createdAt']) : null,
    );
    investment.refreshValue(DateTime.now());
    return investment;
  }
}
