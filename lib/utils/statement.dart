import '../models/models.dart';
import 'balance_edits.dart';
import 'period.dart';

/// Something that changed a balance.
class StatementLine {
  final DateTime at;

  /// What it did to the balance, and what that was afterwards. For a card
  /// that is what is owed.
  final double change;
  final double balance;

  /// Null when the balance was typed over.
  final Transaction? transaction;

  const StatementLine(this.at, this.change, this.balance, this.transaction);
}

/// What happened to one account or card in a period, and what was in it
/// before and after.
class Statement {
  /// Newest first.
  final List<StatementLine> lines;
  final double opening;
  final double closing;

  const Statement(this.lines, this.opening, this.closing);

  double get up =>
      lines.fold(0, (sum, l) => l.change > 0 ? sum + l.change : sum);
  double get down =>
      lines.fold(0, (sum, l) => l.change < 0 ? sum - l.change : sum);

  /// What [t] does to the balance of the account, or to what is owed on the
  /// card, with this [id].
  static double changeBy(Transaction t, String id) {
    var money = 0.0;
    if (t.accountId == id) money += t.type == 'income' ? t.amount : -t.amount;
    if (t.type == 'transfer' && t.toAccountId == id) money += t.amount;
    return id.startsWith('card_') ? -money : money;
  }

  /// Counts back from [balance], what there is now, as nothing says what
  /// there was at the start.
  factory Statement.of(
    String id, {
    required double balance,
    required Iterable<Transaction> transactions,
    required Iterable<BalanceEdit> edits,
    required Period period,
  }) {
    final all = <({DateTime at, double change, Transaction? t})>[
      for (final t in transactions)
        if (t.accountId == id || t.type == 'transfer' && t.toAccountId == id)
          (at: t.date, change: changeBy(t, id), t: t),
      for (final e in edits) (at: e.at, change: e.change, t: null),
    ];
    all.sort((a, b) {
      final byDate = b.at.compareTo(a.at);
      if (byDate != 0 || a.t == null || b.t == null) return byDate;
      return b.t!.createdAt.compareTo(a.t!.createdAt);
    });
    double paise(double v) => (v * 100).roundToDouble() / 100;

    var left = balance;
    double? closing;
    final lines = <StatementLine>[];
    for (final e in all) {
      if (e.at.isBefore(period.start)) break;
      if (e.at.isBefore(period.end)) {
        closing ??= paise(left);
        lines.add(StatementLine(e.at, e.change, paise(left), e.t));
      }
      left -= e.change;
    }
    return Statement(lines, paise(left), closing ?? paise(left));
  }
}
