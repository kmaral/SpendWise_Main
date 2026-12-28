import 'package:flutter/material.dart';
import '../theme/app_colors.dart';

/// The big rounded gradient banner used for "total balance"-style hero
/// numbers (dashboard net worth, account totals, monthly summaries). Pulls
/// together the gradient-container pattern that was previously hand-copied
/// per screen.
class GradientHeroCard extends StatelessWidget {
  final String label;
  final Widget amount;
  final IconData? icon;
  final Widget? trailing;
  final List<Widget>? footer;

  /// Shown below the footer, over the full width.
  final Widget? bottom;
  final Gradient? gradient;
  final EdgeInsetsGeometry padding;

  /// Whether it casts a glow on what is below it.
  final bool glow;

  const GradientHeroCard({
    super.key,
    required this.label,
    required this.amount,
    this.icon,
    this.trailing,
    this.footer,
    this.bottom,
    this.gradient,
    this.padding = const EdgeInsets.all(24),
    this.glow = true,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        gradient: gradient ?? HeaderColors.gradientOf(context),
        borderRadius: BorderRadius.circular(28),
        boxShadow: !glow
            ? null
            : [
                BoxShadow(
                  color: cs.primary.withValues(alpha: 0.35),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  color: Colors.white.withValues(alpha: 0.85),
                  size: 18,
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 8),
          DefaultTextStyle.merge(
            style: const TextStyle(
              color: Colors.white,
              fontSize: 34,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.3,
            ),
            child: amount,
          ),
          if (footer != null) ...[
            const SizedBox(height: 18),
            Row(children: footer!),
          ],
          if (bottom != null) ...[const SizedBox(height: 16), bottom!],
        ],
      ),
    );
  }
}
