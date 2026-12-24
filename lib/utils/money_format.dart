import 'package:intl/intl.dart';

/// The one place that turns an amount into text, so the minus sign, digit
/// grouping and abbreviations look the same on every page.
///
/// Rupees use Indian grouping (`₹12,45,300.50`) and Lakh/Crore; any other
/// currency uses thousands and millions. Negative amounts read `-₹1,800`.
///
/// [compact] shortens a lakh and above (`₹12.48L`) and drops the decimals
/// below that; [decimals] is ignored in that case.
String formatMoney(
  double amount,
  String currency, {
  int decimals = 2,
  bool compact = false,
}) {
  final indian = currency.contains('₹') || currency.startsWith('Rs');
  final value = amount.abs();
  final String body;
  if (compact && value >= (indian ? 100000 : 1000000)) {
    // 99,99,999 would round up to "100.00L", so it already counts as a crore.
    body = !indian
        ? '${(value / 1000000).toStringAsFixed(2)}M'
        : value >= 9999500
        ? '${(value / 10000000).toStringAsFixed(2)}Cr'
        : '${(value / 100000).toStringAsFixed(2)}L';
  } else {
    final places = compact ? 0 : decimals;
    body = NumberFormat(
      '${indian ? '#,##,##0' : '#,##0'}${places > 0 ? '.${'0' * places}' : ''}',
      'en_US',
    ).format(value);
  }
  // Nothing left after rounding: "-₹0" would only confuse.
  final isZero = !body.contains(RegExp('[1-9]'));
  return '${amount < 0 && !isZero ? '-' : ''}$currency$body';
}

/// An amount as it should appear in an editable field: no grouping, and no
/// trailing `.0` (`500000`, `8.5`, `199.99`).
String editableNumber(double? value) {
  if (value == null) return '';
  final text = value.toStringAsFixed(2);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}
