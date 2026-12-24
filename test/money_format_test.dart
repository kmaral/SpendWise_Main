import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/utils/form_validators.dart';
import 'package:spendwise/utils/money_format.dart';

void main() {
  test('rupees use Indian grouping with the minus sign first', () {
    expect(formatMoney(1245300.5, '₹'), '₹12,45,300.50');
    expect(formatMoney(-1800, '₹', decimals: 0), '-₹1,800');
    expect(formatMoney(999, '₹', decimals: 0), '₹999');
    expect(formatMoney(-0.4, '₹', decimals: 0), '₹0');
    expect(formatMoney(1245300.5, r'$'), r'$1,245,300.50');
  });

  test('compact shortens only a lakh and above', () {
    expect(formatMoney(45300, '₹', compact: true), '₹45,300');
    expect(formatMoney(-1055630, '₹', compact: true), '-₹10.56L');
    expect(formatMoney(9999990, '₹', compact: true), '₹1.00Cr');
    expect(formatMoney(25000000, '₹', compact: true), '₹2.50Cr');
    expect(formatMoney(2500000, r'$', compact: true), r'$2.50M');
  });

  test('editable numbers drop needless zeros but not real ones', () {
    expect(editableNumber(500000), '500000');
    expect(editableNumber(8.5), '8.5');
    expect(editableNumber(199.99), '199.99');
    expect(editableNumber(0), '0');
    expect(editableNumber(null), '');
  });

  test('validators reject what the forms could not save', () {
    for (final bad in ['', 'abc', '1,200', '0', '-5', 'NaN', 'Infinity']) {
      expect(validateAmount(bad), isNotNull, reason: bad);
    }
    expect(validateAmount('12.5'), isNull);
    expect(validateNumber('-5'), isNull);
    expect(validateNotNegative('-5'), isNotNull);
    expect(validateNotNegative('0'), isNull);
    expect(validateOptionalNotNegative(''), isNull);
    expect(validateWholeNumber('0'), isNotNull);
    expect(validateWholeNumber('12'), isNull);
  });
}
