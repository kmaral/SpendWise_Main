class Investment {
  String id;
  String name;
  String type; // mutual_fund | sip | stocks | fd | rd | ppf | nps | bonds | crypto | other
  double investedAmount;
  double currentValue;
  DateTime startDate;
  DateTime? maturityDate;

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

  double get gainLoss => currentValue - investedAmount;
  double get gainLossPct =>
      investedAmount > 0 ? (gainLoss / investedAmount * 100) : 0.0;
  bool get isPositive => gainLoss >= 0;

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

    return Investment(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      type: json['type'] ?? 'other',
      investedAmount: (json['investedAmount'] as num?)?.toDouble() ?? 0.0,
      currentValue: (json['currentValue'] as num?)?.toDouble() ?? 0.0,
      startDate: parseDate(json['startDate']),
      maturityDate:
          json['maturityDate'] != null ? parseDate(json['maturityDate']) : null,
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
  }
}
