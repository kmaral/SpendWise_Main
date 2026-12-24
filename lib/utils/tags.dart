import '../data/data_manager.dart';
import '../models/models.dart';

/// Tags are free-form labels under a transaction's category, such as "Goa
/// Trip" under Food. They aren't categories: they have no budget, and don't
/// change category totals. A tag exists for as long as something uses it.
class KnownTags {
  KnownTags._();

  /// Picked in this session but maybe not saved with a transaction yet.
  static final Map<String, Set<String>> _recent = {};

  static void remember(String category, String tag) =>
      (_recent[category] ??= {}).add(tag);

  /// Tags already used with [category], then all others; most used first.
  static Future<({List<String> here, List<String> others})> forCategory(
    String category,
  ) async {
    final transactions = await DataManager.getTransactions();
    final here = <String, int>{}, others = <String, int>{};
    void count(Transaction t) {
      final target = t.category == category ? here : others;
      for (final tag in t.tags) {
        target[tag] = (target[tag] ?? 0) + 1;
      }
    }

    transactions.forEach(count);
    _recent.forEach((c, tags) {
      for (final tag in tags) {
        (c == category ? here : others).putIfAbsent(tag, () => 0);
      }
    });
    List<String> sorted(Map<String, int> counts) => counts.keys.toList()
      ..sort((a, b) {
        final byUse = counts[b]!.compareTo(counts[a]!);
        return byUse != 0 ? byUse : a.toLowerCase().compareTo(b.toLowerCase());
      });
    others.removeWhere((tag, _) => here.containsKey(tag));
    return (here: sorted(here), others: sorted(others));
  }
}

/// Tidies a typed tag. Commas separate tags in the Excel export.
String cleanTag(String text) =>
    text.replaceAll(',', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
