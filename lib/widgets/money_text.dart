import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../utils/money_format.dart';

/// How a [MoneyText] should color and sign itself.
enum MoneySign {
  /// No color/sign override — just formats the number.
  none,

  /// Green, prefixed with "+".
  income,

  /// Red/rose, prefixed with "-".
  expense,
}

/// One place that owns how a rupee amount is displayed, so every screen's
/// hand-rolled `'${currency}${amount.toStringAsFixed(2)}'` string collapses
/// into a single call — and so income/expense coloring stays consistent
/// with the [AppColors] semantic palette instead of ad hoc `Colors.green`.
class MoneyText extends StatelessWidget {
  final double amount;
  final String currency;
  final MoneySign sign;
  final TextStyle? style;

  /// Abbreviates large numbers (e.g. ₹1.25L) for tight spaces like
  /// dashboard tiles. Off by default since most places want the exact figure.
  final bool compact;
  final TextOverflow? overflow;

  const MoneyText(
    this.amount, {
    super.key,
    required this.currency,
    this.sign = MoneySign.none,
    this.style,
    this.compact = false,
    this.overflow,
  });

  static String format(
    double amount,
    String currency, {
    bool compact = false,
    MoneySign sign = MoneySign.none,
  }) {
    // An explicit sign already says which way the money went.
    return switch (sign) {
      MoneySign.income => '+${formatMoney(amount.abs(), currency, compact: compact)}',
      MoneySign.expense => '-${formatMoney(amount.abs(), currency, compact: compact)}',
      MoneySign.none => formatMoney(amount, currency, compact: compact),
    };
  }

  @override
  Widget build(BuildContext context) {
    final color = switch (sign) {
      MoneySign.income => AppColors.income(context),
      MoneySign.expense => AppColors.expense(context),
      MoneySign.none => null,
    };
    return Text(
      format(amount, currency, compact: compact, sign: sign),
      overflow: overflow,
      style: (style ?? const TextStyle()).copyWith(
        color: style?.color ?? color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}
