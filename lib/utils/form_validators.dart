/// Form checks that match what the save methods need: anything these accept
/// is safe to parse as a number.
String? validateAmount(String? value) {
  if (value == null || value.trim().isEmpty) return 'Required';
  final number = double.tryParse(value.trim());
  if (number == null || !number.isFinite) return 'Enter a valid number';
  return number > 0 ? null : 'Enter more than 0';
}

/// Any number, including zero and negatives (an overdrawn account).
String? validateNumber(String? value) {
  if (value == null || value.trim().isEmpty) return 'Required';
  final number = double.tryParse(value.trim());
  return number == null || !number.isFinite ? 'Enter a valid number' : null;
}

/// A number of zero or more.
String? validateNotNegative(String? value) =>
    validateNumber(value) ??
    (double.parse(value!.trim()) < 0 ? "Can't be below 0" : null);

String? validateOptionalNotNegative(String? value) =>
    value == null || value.trim().isEmpty ? null : validateNotNegative(value);

/// A whole number of 1 or more.
String? validateWholeNumber(String? value) {
  if (value == null || value.trim().isEmpty) return 'Required';
  return (int.tryParse(value.trim()) ?? 0) > 0
      ? null
      : 'Enter a whole number, 1 or more';
}
