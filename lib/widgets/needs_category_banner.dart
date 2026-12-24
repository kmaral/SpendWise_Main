import 'package:flutter/material.dart';

import '../screens/categories/uncategorized_screen.dart';

/// "23 transactions need a category". Hidden when [count] is 0.
class NeedsCategoryBanner extends StatelessWidget {
  final int count;
  final String currency;
  final EdgeInsets margin;

  /// Called after the user returns from sorting.
  final VoidCallback onDone;

  const NeedsCategoryBanner({
    super.key,
    required this.count,
    required this.currency,
    required this.onDone,
    this.margin = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: margin,
      child: Material(
        color: cs.primaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => UncategorizedScreen(currency: currency),
              ),
            );
            onDone();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Row(
              children: [
                Icon(Icons.sell_outlined, size: 20, color: cs.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    count == 1
                        ? '1 transaction needs a category'
                        : '$count transactions need a category',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Icon(Icons.chevron_right, color: cs.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
