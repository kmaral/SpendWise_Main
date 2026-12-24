class CreditCard {
  String id;
  String name;
  double creditLimit;
  double outstandingAmount;
  double minimumDue;
  int billingCycle;
  DateTime dueDate;
  String? bank;
  String? cardNumber;
  int rewardPoints;
  String status;
  DateTime createdAt;
  String? profileId;
  String? groupId;

  CreditCard({
    required this.id,
    required this.name,
    required this.creditLimit,
    double? outstandingAmount,
    double? minimumDue,
    int? billingCycle,
    required this.dueDate,
    this.bank,
    this.cardNumber,
    int? rewardPoints,
    String? status,
    DateTime? createdAt,
    this.profileId,
    this.groupId,
  }) : outstandingAmount = outstandingAmount ?? 0.0,
       minimumDue = minimumDue ?? 0.0,
       billingCycle = billingCycle ?? 1,
       rewardPoints = rewardPoints ?? 0,
       status = status ?? 'active',
       createdAt = createdAt ?? DateTime.now();

  /// What can still be spent. Always derived from the outstanding amount, so
  /// the two can never disagree.
  double get availableLimit => creditLimit - outstandingAmount;

  // Legacy compatibility
  double get outstanding => outstandingAmount;
  double get available => availableLimit;
  double get minimumPayment => minimumDue;
  DateTime get statementDate => dueDate.subtract(Duration(days: billingCycle));
  double get lastPayment => 0.0;

  double get utilizationPercent => creditLimit > 0
      ? (outstandingAmount / creditLimit * 100).clamp(0, 100)
      : 0.0;

  /// Overdue from the day after the due date while money is still owed.
  bool get isOverdue => outstandingAmount > 0 && _dueDatePassed;
  bool get _dueDatePassed => !DateTime.now().isBefore(
    DateTime(dueDate.year, dueDate.month, dueDate.day + 1),
  );
  bool get isActive => status.toLowerCase() == 'active';

  /// Money spent on the card: outstanding goes up, available goes down.
  void recordExpense(double amount) {
    // Nothing was owed, so an old due date belongs to a settled bill.
    if (outstandingAmount <= 0) _moveDueDateForward();
    adjustOutstanding(amount);
  }

  /// A payment to the card: outstanding goes down, available goes up. Paying
  /// an overdue bill moves the due date on to the next one.
  void recordPayment(double amount) {
    if (isOverdue) _moveDueDateForward();
    adjustOutstanding(-amount);
  }

  void adjustOutstanding(double change) {
    // Round to paise so repeated edits don't leave 0.0000001 owed.
    outstandingAmount =
        ((outstandingAmount + change) * 100).roundToDouble() / 100;
    final owed = outstandingAmount < 0 ? 0.0 : outstandingAmount;
    if (minimumDue > owed) minimumDue = owed;
  }

  void _moveDueDateForward() {
    final cycle = billingCycle > 0 ? billingCycle : 30;
    while (_dueDatePassed) {
      dueDate = DateTime(dueDate.year, dueDate.month, dueDate.day + cycle);
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'creditLimit': creditLimit,
    'availableLimit': availableLimit,
    'outstandingAmount': outstandingAmount,
    'minimumDue': minimumDue,
    'billingCycle': billingCycle,
    'dueDate': dueDate.toIso8601String(),
    'profileId': profileId,
    'groupId': groupId,
    if (bank != null) 'bank': bank,
    if (cardNumber != null) 'cardNumber': cardNumber,
    'rewardPoints': rewardPoints,
    'status': status,
    'createdAt': createdAt.toIso8601String(),
  };

  factory CreditCard.fromJson(Map<String, dynamic> json) {
    final creditLimit = (json['creditLimit'] as num?)?.toDouble() ?? 0.0;
    final outstandingAmount =
        (json['outstandingAmount'] as num?)?.toDouble() ??
        (json['outstanding'] as num?)?.toDouble() ??
        creditLimit -
            ((json['availableLimit'] as num?)?.toDouble() ?? creditLimit);

    return CreditCard(
      id: json['id'] ?? '',
      name: json['name'] ?? 'Unknown Card',
      creditLimit: creditLimit,
      outstandingAmount: outstandingAmount,
      minimumDue:
          (json['minimumDue'] as num?)?.toDouble() ??
          (json['minimumPayment'] as num?)?.toDouble() ??
          (outstandingAmount * 0.05),
      billingCycle: (json['billingCycle'] as num?)?.toInt() ?? 45,
      dueDate: json['dueDate'] != null
          ? DateTime.parse(json['dueDate'])
          : DateTime.now().add(const Duration(days: 30)),
      bank: json['bank'],
      cardNumber: json['cardNumber'],
      rewardPoints: (json['rewardPoints'] as num?)?.toInt() ?? 0,
      // Overdue is worked out from the due date. Older versions also saved it
      // as the status, which hid the card from totals.
      status: json['status'] == null || json['status'] == 'overdue'
          ? 'active'
          : json['status'],
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'])
          : DateTime.now(),
      profileId: json['profileId'],
      groupId: json['groupId'],
    );
  }

  CreditCard copyWith({
    String? id,
    String? name,
    double? creditLimit,
    double? outstandingAmount,
    double? minimumDue,
    int? billingCycle,
    DateTime? dueDate,
    String? bank,
    String? cardNumber,
    int? rewardPoints,
    String? status,
    DateTime? createdAt,
  }) {
    return CreditCard(
      id: id ?? this.id,
      name: name ?? this.name,
      creditLimit: creditLimit ?? this.creditLimit,
      outstandingAmount: outstandingAmount ?? this.outstandingAmount,
      minimumDue: minimumDue ?? this.minimumDue,
      billingCycle: billingCycle ?? this.billingCycle,
      dueDate: dueDate ?? this.dueDate,
      bank: bank ?? this.bank,
      cardNumber: cardNumber ?? this.cardNumber,
      rewardPoints: rewardPoints ?? this.rewardPoints,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      profileId: profileId,
      groupId: groupId,
    );
  }
}
