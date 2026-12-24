import '../data/data_manager.dart';
import '../models/models.dart';
import '../services/transaction_message_parser.dart';

/// Stored as the category of transactions the user hasn't sorted yet, so
/// totals and reports still include them. Not one of the user's categories.
const kUncategorized = 'Uncategorized';

bool needsCategory(Transaction t) =>
    t.type != 'transfer' &&
    (t.category.trim().isEmpty || t.category == kUncategorized);

/// Unsorted transactions that most likely share a category: same payee.
class UncategorizedGroup {
  final String name;
  final String type;
  final List<Transaction> transactions;

  /// A likely category name; may not be one of the user's categories.
  final String? suggestion;

  UncategorizedGroup._(this.name, this.type, this.transactions)
    : suggestion = TransactionMessageParser.suggestFor(
        type: type,
        party: '$name ${transactions.first.upiId ?? ''}',
        text: name,
      );

  double get total => transactions.fold(0, (sum, t) => sum + t.amount);

  /// Biggest groups first, then newest.
  static List<UncategorizedGroup> of(List<Transaction> all) {
    final groups = <String, List<Transaction>>{};
    final newestFirst = all.where(needsCategory).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    for (final t in newestFirst) {
      final name = t.description.trim();
      // These only mean the message didn't name anyone, so two of them have
      // nothing in common.
      final unnamed =
          name.isEmpty || name == 'Payment' || name == 'Money received';
      final key = unnamed ? 'id|${t.id}' : '${t.type}|${name.toLowerCase()}';
      groups.putIfAbsent(key, () => []).add(t);
    }
    return [
      for (final list in groups.values)
        UncategorizedGroup._(
          list.first.description.trim().isEmpty
              ? 'Payment'
              : list.first.description.trim(),
          list.first.type,
          list,
        ),
    ]..sort((a, b) {
      final bySize = b.transactions.length.compareTo(a.transactions.length);
      return bySize != 0
          ? bySize
          : b.transactions.first.date.compareTo(a.transactions.first.date);
    });
  }
}

/// Tags that every one of [transactions] has.
List<String> commonTags(List<Transaction> transactions) => [
  for (final tag in transactions.first.additionalCategories)
    if (transactions.every((t) => t.additionalCategories.contains(tag))) tag,
];

/// Saves [transactions] under [category] and returns the updated copies.
/// [tags] replaces the tags they have in common; tags only some of them have
/// are kept. Balances aren't affected by either.
Future<List<Transaction>> setCategory(
  List<Transaction> transactions,
  String category, {
  List<String>? tags,
}) async {
  final common = tags == null ? const <String>[] : commonTags(transactions);
  final updated = [
    for (final t in transactions)
      t.copyWith(
        category: category,
        additionalCategories: {
          for (final tag in t.additionalCategories)
            if (!common.contains(tag)) tag,
          ...?tags,
        }.where((tag) => tag != category).toList(),
      ),
  ];
  await DataManager.updateTransactions(updated);
  return updated;
}
