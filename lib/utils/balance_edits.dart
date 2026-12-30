import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// A balance the user typed over, so a statement can say where the difference
/// comes from.
typedef BalanceEdit = ({DateTime at, double change});

/// Kept only on this device.
abstract final class BalanceEdits {
  static const _key = 'balanceEdits';

  static Future<Map<String, dynamic>> _all(SharedPreferences prefs) async {
    try {
      return json.decode(prefs.getString(_key) ?? '{}') as Map<String, dynamic>;
    } on FormatException {
      return {};
    }
  }

  /// [id] is an account's, or a card's with `card_` in front; for a card
  /// [change] is in what is owed.
  static Future<void> note(String id, double change) async {
    if (change.abs() < 0.005) return;
    final prefs = await SharedPreferences.getInstance();
    final all = await _all(prefs);
    all[id] = [
      ...?all[id] as List?,
      {'at': DateTime.now().toIso8601String(), 'change': change},
    ];
    await prefs.setString(_key, json.encode(all));
  }

  static Future<List<BalanceEdit>> of(String id) async => [
    for (final e
        in (await _all(await SharedPreferences.getInstance()))[id] as List? ??
            const [])
      (
        at: DateTime.parse((e as Map)['at'] as String),
        change: (e['change'] as num).toDouble(),
      ),
  ];
}
