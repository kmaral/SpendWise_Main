import 'package:flutter/material.dart';

/// The colored toggle-pill pattern first built for the transaction category
/// tag sheet — formalized here for reuse as filter chips (transaction type,
/// account type) and category tags elsewhere, instead of each screen
/// reimplementing `Container` + `BoxDecoration` + `InkWell`.
class AppPillChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final Color color;
  final bool selected;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  const AppPillChip({
    super.key,
    required this.label,
    required this.color,
    this.icon,
    this.selected = false,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: selected ? color : color.withValues(alpha: 0.10),
        border: Border.all(
          color: selected ? color : color.withValues(alpha: 0.3),
          width: selected ? 0 : 1,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Padding(
            padding: padding,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: selected ? Colors.white : color),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : color,
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 4),
                  const Icon(Icons.check, size: 14, color: Colors.white),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
