import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/models.dart';
import '../../utils/money_format.dart';
import '../../widgets/soft_panel.dart';
import 'transaction_details.dart';

/// Newest first; by when they were added if they have the same time, as older
/// ones saved without a time do.
int newestFirst(Transaction a, Transaction b) {
  final byDate = b.date.compareTo(a.date);
  return byDate != 0 ? byDate : b.createdAt.compareTo(a.createdAt);
}

/// [all] day by day, newest first.
List<List<Transaction>> transactionsByDay(Iterable<Transaction> all) {
  final days = <List<Transaction>>[];
  for (final t in [...all]..sort(newestFirst)) {
    if (days.isEmpty || !DateUtils.isSameDay(days.last.first.date, t.date)) {
      days.add([]);
    }
    days.last.add(t);
  }
  return days;
}

/// "Today", "Thu, 24 Dec" or, in another year, "Thu, 24 Dec 2025".
String dayName(DateTime date) {
  final now = DateTime.now();
  return DateUtils.isSameDay(date, now)
      ? 'Today'
      : DateUtils.isSameDay(date, DateTime(now.year, now.month, now.day - 1))
      ? 'Yesterday'
      : DateFormat(
          date.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM yyyy',
        ).format(date);
}

/// Above what belongs to one day.
class DayTitle extends StatelessWidget {
  final DateTime date;
  final String? amount;

  const DayTitle(this.date, {super.key, this.amount});

  @override
  Widget build(BuildContext context) {
    final style = fadedText(
      context,
      size: 12.5,
    ).copyWith(fontWeight: FontWeight.w700);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Row(
        children: [
          Expanded(child: Text(dayName(date), style: style)),
          if (amount != null) Text(amount!, style: style),
        ],
      ),
    );
  }
}

/// The transactions of one day, with what the day came to. Tapping one opens
/// it.
class TransactionDay extends StatelessWidget {
  final List<Transaction> transactions;
  final List<Category> categories;
  final MoneySources sources;
  final String currency;

  /// Whether the total beside the date leaves income out.
  final bool spentOnly;

  /// Called after one opened from here may have changed.
  final VoidCallback onChanged;

  const TransactionDay({
    super.key,
    required this.transactions,
    required this.categories,
    required this.sources,
    required this.currency,
    required this.onChanged,
    this.spentOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final net = transactions.fold(
      0.0,
      (sum, t) =>
          sum +
          switch (t.type) {
            'income' when !spentOnly => t.amount,
            'expense' => -t.amount,
            _ => 0,
          },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DayTitle(
          transactions.first.date,
          amount: net != 0 && transactions.length > 1
              ? formatMoney(net, currency, decimals: 0)
              : null,
        ),
        SoftPanel(
          margin: const EdgeInsets.only(bottom: 18),
          child: Column(
            children: [
              for (final t in transactions)
                TransactionRow(
                  transaction: t,
                  category: categoryOf(t, categories),
                  sources: sources,
                  currency: currency,
                  onTap: () async {
                    final changed = await openTransaction(
                      context,
                      t,
                      category: categoryOf(t, categories),
                      categories: categories,
                      sources: sources,
                      currency: currency,
                    );
                    if (changed) onChanged();
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}
