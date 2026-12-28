import 'package:flutter/material.dart';

import 'brand_logo.dart';

/// Loans or cards with the same bank.
class BankGroup<T> {
  /// The same for "HDFC Bank" and "hdfc bank"; empty without a bank.
  final String key;
  final String title;
  final List<T> items = [];

  BankGroup._(this.key, this.title);

  bool get hasBank => key.isNotEmpty;

  /// Groups [items] in the order their banks first come up, so the page's own
  /// order still counts. Those without a bank come last.
  static List<BankGroup<T>> of<T>(
    Iterable<T> items,
    String? Function(T) bankOf,
  ) {
    final groups = <String, BankGroup<T>>{};
    for (final item in items) {
      final bank = bankOf(item)?.trim() ?? '', key = bank.toLowerCase();
      groups
          .putIfAbsent(
            key,
            () => BankGroup._(key, bank.isEmpty ? 'No bank added' : bank),
          )
          .items
          .add(item);
    }
    final none = groups.remove('');
    return [...groups.values, ?none];
  }
}

/// Picks one bank to show, or all of them. Takes no room when there is
/// nothing to choose between.
class BankFilterChips extends StatelessWidget {
  final List<BankGroup<Object>> groups;

  /// The chosen group's key; null for all.
  final String? selected;
  final ValueChanged<String?> onChanged;

  const BankFilterChips({
    super.key,
    required this.groups,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (groups.length < 2) return const SizedBox.shrink();
    Widget chip(String label, String? key, {String? brand}) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        showCheckmark: false,
        avatar: brand == null
            ? null
            : BrandLogo.small(
                brand,
                icon: Icons.account_balance,
                color: Theme.of(context).colorScheme.primary,
              ),
        label: Text(label),
        selected: selected == key,
        onSelected: (_) => onChanged(key),
      ),
    );
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
        child: Row(
          children: [
            chip('All banks', null),
            for (final g in groups)
              chip(
                '${g.title} (${g.items.length})',
                g.key,
                brand: g.hasBank ? Brands.named(g.title) : null,
              ),
          ],
        ),
      ),
    );
  }
}
