import 'package:flutter/material.dart';

import '../data/ready_categories.dart';
import '../models/models.dart';
import 'logo_image.dart';
import 'soft_panel.dart';

/// A category the app knows but the user doesn't have yet, with a plus.
class ReadyCategoryRow extends StatelessWidget {
  final ReadyCategory category;

  /// The user's own category for the same thing, which is mentioned.
  final Category? alike;
  final VoidCallback? onTap;

  const ReadyCategoryRow(
    this.category, {
    super.key,
    this.alike,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
      child: Row(
        children: [
          LogoImage(
            category.logo,
            name: category.name,
            color: Color(category.color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  category.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14.5,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  alike == null ? category.hint : 'You have "${alike!.name}"',
                  style: fadedText(context),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            Icons.add_circle_outline,
            size: 22,
            color: Theme.of(context).colorScheme.primary,
          ),
        ],
      ),
    ),
  );
}
