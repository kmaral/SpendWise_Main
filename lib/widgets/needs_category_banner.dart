import 'package:flutter/material.dart';

import '../screens/categories/uncategorized_screen.dart';
import 'notice_banner.dart';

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
    return Padding(
      padding: margin,
      child: NoticeBanner(
        icon: Icons.sell_outlined,
        text: count == 1
            ? '1 transaction needs a category'
            : '$count transactions need a category',
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => UncategorizedScreen(currency: currency),
            ),
          );
          onDone();
        },
      ),
    );
  }
}
