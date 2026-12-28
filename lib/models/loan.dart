import '../utils/loan_math.dart';

class LoanPayment {
  String id;
  double amount;
  DateTime date;
  String? notes;

  /// Paid on top of the EMIs, so all of it comes off the loan.
  bool isExtra;

  LoanPayment({
    required this.id,
    required this.amount,
    required this.date,
    this.notes,
    this.isExtra = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'amount': amount,
    'date': date.toIso8601String(),
    'notes': notes,
    'isExtra': isExtra,
  };

  factory LoanPayment.fromJson(Map<String, dynamic> json) => LoanPayment(
    id: json['id'],
    amount: (json['amount'] as num).toDouble(),
    date: DateTime.parse(json['date']),
    notes: json['notes'],
    isExtra: json['isExtra'] == true,
  );
}

class Loan {
  String id;
  String name;
  String? lender;
  String? type;
  double principalAmount;

  /// Everything paid so far, interest included.
  double totalPaid;

  /// The part of [totalPaid] that came off the loan, as given by the bank.
  /// Null means it is worked out from the rate and EMI.
  double? principalPaid;

  /// Principal still owed.
  double remainingAmount;
  double emiAmount;
  double? interestRate;
  int tenureMonths;
  String status;
  DateTime startDate;
  DateTime endDate;
  DateTime nextDueDate;
  DateTime createdAt;
  DateTime? updatedAt;
  List<LoanPayment> paymentHistory;
  String? profileId;
  String? groupId;

  // Backward compatibility - map old field names
  double get principal => principalAmount;
  set principal(double value) => principalAmount = value;

  double get paidAmount => totalPaid;
  set paidAmount(double value) => totalPaid = value;

  DateTime get nextPaymentDate => nextDueDate;
  set nextPaymentDate(DateTime value) => nextDueDate = value;

  Loan({
    required this.id,
    required this.name,
    this.lender,
    this.type,
    required this.principalAmount,
    required this.totalPaid,
    this.principalPaid,
    required this.remainingAmount,
    required this.emiAmount,
    this.interestRate,
    required this.tenureMonths,
    required this.status,
    required this.startDate,
    required this.endDate,
    required this.nextDueDate,
    DateTime? createdAt,
    this.updatedAt,
    List<LoanPayment>? paymentHistory,
    this.profileId,
    this.groupId,
  }) : createdAt = createdAt ?? DateTime.now(),
       paymentHistory = paymentHistory ?? [];

  double get totalAmount => principalAmount + interestAmount;
  double get interestAmount => (emiAmount * tenureMonths) - principalAmount;
  int get paymentsCompleted => paymentHistory.length;

  bool get isActive => status == 'active';

  double get monthlyRate => interestRate != null
      ? interestRate! / 1200
      : impliedMonthlyRate(principalAmount, emiAmount, tenureMonths);

  /// The EMI, worked out from the rate and tenure when it wasn't entered.
  double get effectiveEmi => emiAmount > 0
      ? emiAmount
      : emiFor(principalAmount, monthlyRate, tenureMonths);

  /// The part of [totalPaid] that came off the loan.
  double get principalRepaid {
    if (principalPaid != null) {
      return principalPaid!.clamp(0.0, principalAmount);
    }
    if (!isActive) return totalPaid.clamp(0.0, principalAmount);
    final history = [...paymentHistory]
      ..sort((a, b) => a.date.compareTo(b.date));
    return estimatePrincipalPaid(
      principal: principalAmount,
      monthlyRate: monthlyRate,
      emi: effectiveEmi,
      totalPaid: totalPaid,
      history: [for (final p in history) (amount: p.amount, extra: p.isExtra)],
    );
  }

  double get principalLeft => principalAmount - principalRepaid;

  double get interestPaid {
    final interest = totalPaid - principalRepaid;
    return interest > 0 ? interest : 0;
  }

  /// Share of the loan itself that is paid off, 0 to 1.
  double get progress =>
      principalAmount > 0 ? principalRepaid / principalAmount : 0;

  /// The rate the payments still to come are worked out with.
  double get planRate => planningRate(principalLeft, monthlyRate, effectiveEmi);

  /// The payments still to come, optionally with extra money. Null when they
  /// never clear the loan.
  LoanPlan? plan({double once = 0, double monthly = 0, double yearly = 0}) =>
      isActive
      ? LoanPlan.of(
          balance: principalLeft,
          monthlyRate: planRate,
          emi: effectiveEmi,
          once: once,
          monthly: monthly,
          yearly: yearly,
        )
      : const LoanPlan([]);

  /// How many EMIs the money paid covers.
  int get _emisPaid {
    final extra = paymentHistory
        .where((p) => p.isExtra)
        .fold(0.0, (sum, p) => sum + p.amount);
    final emi = effectiveEmi;
    final paid = emi > 0 ? ((totalPaid - extra) / emi + 0.01).floor() : 0;
    return paid < 0 ? 0 : paid;
  }

  /// When the next EMI is due: the first one not covered by the money paid,
  /// or this month's if that has passed.
  DateTime nextEmiDate(DateTime today) {
    var months = _emisPaid + 1;
    final day = DateTime(today.year, today.month, today.day);
    while (addMonths(startDate, months).isBefore(day)) {
      months++;
    }
    return addMonths(startDate, months);
  }

  /// Sets [nextDueDate] to the first EMI the money paid doesn't cover.
  void refreshDueDate() => nextDueDate = addMonths(startDate, _emisPaid + 1);

  void refreshRemaining() => remainingAmount = principalLeft;

  /// Counts [amount] as paid, or takes it back with [undo].
  void applyPayment(double amount, {bool extra = false, bool undo = false}) {
    if (principalPaid != null) {
      final left = principalLeft;
      final emi = effectiveEmi;
      final double after;
      if (extra) {
        after = undo ? left + amount : left - amount;
      } else if (undo) {
        final share = emi > 0 && amount < emi ? amount / emi : 1.0;
        after = (left + amount) / (1 + monthlyRate * share);
      } else {
        after = afterEmi(left, monthlyRate, emi, amount);
      }
      principalPaid = (principalAmount - after).clamp(0.0, principalAmount);
    }
    totalPaid += undo ? -amount : amount;
    refreshRemaining();
  }

  /// Adds [payment]: the balance and the next EMI date follow.
  void pay(LoanPayment payment) {
    paymentHistory = [...paymentHistory, payment];
    applyPayment(payment.amount, extra: payment.isExtra);
    refreshDueDate();
  }

  /// Takes back the payment [id], of [amount] if it was never listed.
  void unpay(String id, double amount) {
    final listed = paymentWith(id);
    paymentHistory = [
      for (final p in paymentHistory)
        if (p.id != id) p,
    ];
    applyPayment(
      listed?.amount ?? amount,
      extra: listed?.isExtra ?? false,
      undo: true,
    );
    refreshDueDate();
  }

  LoanPayment? paymentWith(String id) =>
      paymentHistory.where((p) => p.id == id).firstOrNull;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lender': lender,
    'type': type,
    'principalAmount': principalAmount,
    'totalPaid': totalPaid,
    'principalPaid': principalPaid,
    'remainingAmount': remainingAmount,
    'emiAmount': emiAmount,
    'interestRate': interestRate,
    'tenureMonths': tenureMonths,
    'status': status,
    'startDate': startDate.toIso8601String().split('T')[0],
    'endDate': endDate.toIso8601String().split('T')[0],
    'nextDueDate': nextDueDate.toIso8601String().split('T')[0],
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': (updatedAt ?? DateTime.now()).toIso8601String(),
    'paymentHistory': paymentHistory.map((p) => p.toJson()).toList(),
    'profileId': profileId,
    'groupId': groupId,
  };

  factory Loan.fromJson(Map<String, dynamic> json) {
    DateTime parseDate(dynamic dateValue) {
      if (dateValue is String) {
        try {
          return DateTime.parse(dateValue);
        } catch (e) {
          try {
            final parts = dateValue.split('-');
            if (parts.length == 3) {
              return DateTime(
                int.parse(parts[0]),
                int.parse(parts[1]),
                int.parse(parts[2]),
              );
            }
          } catch (_) {}
          return DateTime.now();
        }
      }
      return DateTime.now();
    }

    // Handle both old and new field names
    final principalAmount =
        (json['principalAmount'] ?? json['principal']) as num?;
    final totalPaid = (json['totalPaid'] ?? json['paidAmount']) as num?;
    final nextDueDate = json['nextDueDate'] ?? json['nextPaymentDate'];
    final startDate = parseDate(json['startDate']);
    final tenureMonths = (json['tenureMonths'] as num?)?.toInt() ?? 0;

    final loan = Loan(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      lender: json['lender'],
      type: json['type'],
      principalAmount: principalAmount?.toDouble() ?? 0.0,
      totalPaid: totalPaid?.toDouble() ?? 0.0,
      principalPaid: (json['principalPaid'] as num?)?.toDouble(),
      remainingAmount: (json['remainingAmount'] as num?)?.toDouble() ?? 0.0,
      emiAmount: (json['emiAmount'] as num?)?.toDouble() ?? 0.0,
      interestRate: (json['interestRate'] as num?)?.toDouble(),
      tenureMonths: tenureMonths,
      status: json['status'] ?? 'active',
      startDate: startDate,
      endDate: json['endDate'] != null
          ? parseDate(json['endDate'])
          : DateTime(
              startDate.year,
              startDate.month + tenureMonths,
              startDate.day,
            ),
      nextDueDate: nextDueDate != null
          ? parseDate(nextDueDate)
          : DateTime(startDate.year, startDate.month + 1, startDate.day),
      createdAt: json['createdAt'] != null
          ? parseDate(json['createdAt'])
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? parseDate(json['updatedAt'])
          : null,
      paymentHistory: json['paymentHistory'] != null
          ? (json['paymentHistory'] as List)
                .map((p) => LoanPayment.fromJson(p))
                .toList()
          : [],
      profileId: json['profileId'],
      groupId: json['groupId'],
    );
    // Older versions stored principal minus everything paid.
    if (loan.isActive) loan.refreshRemaining();
    return loan;
  }

  // Create a copy with updated fields
  Loan copyWith({
    String? id,
    String? name,
    String? lender,
    String? type,
    double? principalAmount,
    double? totalPaid,
    double? principalPaid,
    double? remainingAmount,
    double? emiAmount,
    double? interestRate,
    int? tenureMonths,
    String? status,
    DateTime? startDate,
    DateTime? endDate,
    DateTime? nextDueDate,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<LoanPayment>? paymentHistory,
  }) {
    return Loan(
      id: id ?? this.id,
      name: name ?? this.name,
      lender: lender ?? this.lender,
      type: type ?? this.type,
      principalAmount: principalAmount ?? this.principalAmount,
      totalPaid: totalPaid ?? this.totalPaid,
      principalPaid: principalPaid ?? this.principalPaid,
      remainingAmount: remainingAmount ?? this.remainingAmount,
      emiAmount: emiAmount ?? this.emiAmount,
      interestRate: interestRate ?? this.interestRate,
      tenureMonths: tenureMonths ?? this.tenureMonths,
      status: status ?? this.status,
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      nextDueDate: nextDueDate ?? this.nextDueDate,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      paymentHistory: paymentHistory ?? this.paymentHistory,
      profileId: profileId,
      groupId: groupId,
    );
  }
}
