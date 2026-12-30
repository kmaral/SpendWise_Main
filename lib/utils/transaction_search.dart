import 'package:intl/intl.dart';

import '../models/models.dart';
import 'money_format.dart';

/// Finds transactions by the words in them: name, notes, category, tags,
/// amount, date, UPI ID, and what they were paid with.
class TransactionSearch {
  /// The name of an account, card or loan by its id, and of a payment method.
  final String? Function(String? id) accountName;
  final String? Function(Transaction) methodName;

  TransactionSearch({required this.accountName, required this.methodName});

  /// What there is to find in each, by its id.
  final _texts = <String, String>{};

  static final _number = RegExp(r'^[^a-z0-9]*\d[\d,.]*$');

  String _textOf(Transaction t) => _texts.putIfAbsent(
    t.id,
    () => [
      t.description,
      t.notes,
      t.category,
      ...t.tags,
      t.type,
      t.upiId,
      accountName(t.accountId),
      if (t.type == 'transfer') accountName(t.toAccountId),
      methodName(t),
      editableNumber(t.amount),
      t.amount.toStringAsFixed(2),
      DateFormat('d MMMM yyyy EEEE').format(t.date),
      DateFormat('dd/MM/yyyy').format(t.date),
    ].nonNulls.join(' ').toLowerCase(),
  );

  /// Those that have every word of [query] in them. All without one.
  List<Transaction> find(Iterable<Transaction> all, String query) {
    final words = [
      for (final word in query.toLowerCase().split(RegExp(r'\s+')))
        if (_number.hasMatch(word))
          // ₹1,500 is 1500. A number counts from its start: 50 is no 1500.
          word.replaceAll(RegExp('[^0-9.]'), '')
        else if (word.isNotEmpty)
          word,
    ];
    bool has(String text, String word) {
      if (!RegExp(r'^\d').hasMatch(word)) return text.contains(word);
      for (var i = text.indexOf(word); i >= 0; i = text.indexOf(word, i + 1)) {
        if (i == 0 || !'0123456789.'.contains(text[i - 1])) return true;
      }
      return false;
    }

    return [
      for (final t in all)
        if (words.every((w) => has(_textOf(t), w))) t,
    ];
  }
}
