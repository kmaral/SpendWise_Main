import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/transactions/bulk_update_screen.dart';
import 'package:spendwise/services/bulk_update_service.dart';
import 'package:spendwise/utils/uncategorized.dart';

final now = DateTime.now();

Transaction txn(
  String id, {
  String name = 'RAHUL',
  double amount = 100,
  String type = 'expense',
  String category = kUncategorized,
  String? account,
  DateTime? date,
}) => Transaction(
  id: id,
  description: name,
  amount: amount,
  category: category,
  type: type,
  date: date ?? now,
  accountId: account,
);

final methods = [
  PaymentMethod(id: 'upi', name: 'GPay', type: 'upi', linkedAccountId: 'a'),
  PaymentMethod(id: 'cash', name: 'Cash', type: 'cash'),
  PaymentMethod(id: 'credit', name: 'Visa', type: 'credit_card'),
  PaymentMethod(
    id: 'other',
    name: 'Other debit',
    type: 'debit_card',
    linkedAccountId: 'b',
  ),
];

Future<Map<String, double>> balances() async => {
  for (final a in await DataManager.getAccounts()) a.id: a.balance,
};

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await DataManager.saveAccounts([
      Account(id: 'a', name: 'First', type: 'bank', balance: 1000),
      Account(id: 'b', name: 'Second', type: 'bank', balance: 500),
    ]);
    await DataManager.savePaymentMethods(methods);
  });

  test('never picks credit cards; keeps payees consistent', () async {
    final account = (await DataManager.getAccounts()).first;
    final usable = BulkUpdateService.methodsFor(account, methods);
    expect(usable.map((m) => m.id), ['upi', 'cash']);

    final categories = await DataManager.getCategories();
    final list = [
      for (var i = 0; i < 100; i++) txn('$i', name: 'PAYEE ${i % 4}'),
      txn('z', name: 'ZOMATO'),
      txn('s', name: 'EMPLOYER', type: 'income'),
      txn('k', name: 'KEPT', category: 'Rent'),
    ];
    List<TransactionChange> plan({bool replace = false}) =>
        BulkUpdateService.plan(
          transactions: list,
          history: list,
          account: account,
          methods: usable,
          categories: categories,
          replaceCategories: replace,
          random: Random(1),
        );
    final result = {for (final c in plan()) c.after.id: c.after};
    expect(result.values.every((t) => t.accountId == 'a'), isTrue);
    expect(result.values.map((t) => t.paymentMethodId).toSet(), {
      'upi',
      'cash',
    });
    expect(result['0']!.category, result['4']!.category);
    expect(result.values.any(needsCategory), isFalse);
    expect(result['z']!.category, 'Food');
    expect(result['k']!.category, 'Rent');
    for (final t in result.values) {
      expect(categories.firstWhere((c) => c.name == t.category).type, t.type);
    }
    // The originals aren't touched by planning.
    expect(list.first.accountId, isNull);
  });

  testWidgets('previews, updates after confirming, and undoes', (tester) async {
    final august = DateTime(now.month >= 8 ? now.year : now.year - 1, 8);
    await DataManager.saveTransactions([
      txn('1', amount: 100),
      txn('2', amount: 50, account: 'b', category: 'Rent', date: august),
      txn('july', date: august.subtract(const Duration(days: 1))),
      txn('card', account: 'card_c'),
      txn('move', type: 'transfer', account: 'b'),
    ]);
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      const MaterialApp(home: BulkUpdateScreen(currency: '₹')),
    );
    await tester.pumpAndSettle();
    expect(find.text('What will change (2)'), findsOneWidget);
    expect(find.textContaining('2 left alone'), findsOneWidget);
    expect(find.text('First: ₹1,000.00 → ₹850.00'), findsOneWidget);
    expect(find.text('Second: ₹500.00 → ₹550.00'), findsOneWidget);

    Future<Map<String, String?>> accounts() async => {
      for (final t in await DataManager.getTransactions()) t.id: t.accountId,
    };
    final before = await accounts();
    await tester.tap(find.text('Update 2 transactions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await accounts(), before);

    await tester.tap(find.text('Update 2 transactions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(await accounts(), {
      '1': 'a',
      '2': 'a',
      'july': null,
      'card': 'card_c',
      'move': 'b',
    });
    expect(await balances(), {'a': 850, 'b': 550});

    // Updated ones aren't listed again, even when replacing categories.
    expect(find.text('All up to date'), findsOneWidget);
    expect(find.text('2 already updated, not listed'), findsOneWidget);
    expect(find.text('RAHUL'), findsNothing);
    expect(find.text('Update 2 transactions'), findsNothing);
    await tester.tap(find.text('Replace categories already chosen'));
    await tester.pumpAndSettle();
    expect(find.text('All up to date'), findsOneWidget);
    await tester.tap(find.text('Replace categories already chosen'));
    await tester.pumpAndSettle();

    // One edited since is left alone by undo.
    final edited = (await DataManager.getTransactions()).firstWhere(
      (t) => t.id == '1',
    );
    await DataManager.saveTransaction(
      edited.copyWith(updatedAt: now.add(const Duration(minutes: 5))),
    );
    await tester.tap(find.text('Undo last update (2)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect((await accounts())['1'], 'a');
    expect((await accounts())['2'], 'b');
    expect(await balances(), {'a': 900, 'b': 500});
    expect(find.textContaining('Undo last update'), findsNothing);
    // The restored one can be updated again.
    expect(find.text('What will change (1)'), findsOneWidget);
  });
}
