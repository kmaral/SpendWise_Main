import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/services/budget_warnings.dart';
import 'package:spendwise/services/notification_service.dart';
import 'package:spendwise/utils/budget.dart';

import 'budget_test.dart' show category, paid;

final now = DateTime(2026, 12, 15);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final shown = <(String, String)>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await BudgetPlans.load();
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dexterous.com/flutter/local_notifications'),
          (call) async {
            if (call.method == 'show') {
              final a = call.arguments as Map;
              shown.add((a['title'] as String, a['body'] as String));
            }
            return call.method == 'initialize' ? true : null;
          },
        );
    await NotificationService.initialize();
    shown.clear();
  });

  Future<void> check(
    List<Category> categories,
    List<Transaction> transactions, {
    DateTime? at,
  }) => BudgetWarnings.check(
    categories,
    transactions,
    currency: '₹',
    now: at ?? now,
  );

  test('says it once when nearly used up, and once when over', () async {
    final food = [category('Food', budget: 1000)];
    await check(food, [paid('Food', 790, now)]);
    expect(shown, isEmpty);
    await check(food, [paid('Food', 850, now)]);
    await check(food, [paid('Food', 900, now)]);
    expect(shown, [('Food: 85% used', '₹150 left of ₹1,000')]);
    await check(food, [paid('Food', 1200, now)]);
    await check(food, [paid('Food', 1300, now)]);
    await check(food, [paid('Food', 900, now)]);
    expect(shown.skip(1), [
      ('Food: over budget', '₹200 over the ₹1,000 budget'),
    ]);
    // A new month starts again.
    final january = DateTime(2027, 1, 9);
    await check(food, [paid('Food', 990, january)], at: january);
    expect(shown, hasLength(3));
  });

  test('puts several together, and leaves investments out', () async {
    await BudgetPlans.put(BudgetPlan(from: DateTime(2026, 12), amount: 1000));
    await check(
      [category('Food'), category('Rent'), category('Investment', budget: 10)],
      [
        paid('Food', 290, now),
        paid('Rent', 510, now),
        paid('Investment', 250, now),
      ],
    );
    expect(shown.single.$1, '3 budgets need a look');
    expect(shown.single.$2.split('\n'), [
      'Your budget: ₹50 over the ₹1,000 budget',
      'Required: ₹10 over the ₹500 budget',
      'Needs: ₹10 left of ₹300',
    ]);
  });

  test('a yearly budget counts the whole year, once', () async {
    final trips = [category('Travel', budget: 100, yearly: true)];
    final list = [
      paid('Travel', 900, DateTime(2026, 3)),
      paid('Travel', 200, DateTime(2026, 11)),
    ];
    await check(trips, list, at: DateTime(2026, 11, 20));
    await check(trips, list);
    expect(shown, [('Travel: 91% used', '₹100 left of ₹1,200')]);
  });

  test('can be switched off or come earlier', () async {
    final food = [category('Food', budget: 1000)];
    await BudgetWarnings.save(on: false, at: 70);
    await check(food, [paid('Food', 2000, now)]);
    expect(shown, isEmpty);
    await BudgetWarnings.save(on: true, at: 70);
    await check(food, [paid('Food', 700, now)]);
    expect(shown.single.$1, 'Food: 70% used');
  });
}
