import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/cards/cards_screens.dart';
import 'package:spendwise/services/transaction_balance_service.dart';

Transaction txn(
  String type,
  double amount, {
  String? from = 'card_c',
  String? to,
}) => Transaction(
  id: 't',
  description: 't',
  amount: amount,
  category: 'Food',
  type: type,
  date: DateTime.now(),
  accountId: from,
  toAccountId: to,
);

CreditCard card({double outstanding = 1000, DateTime? due}) => CreditCard(
  id: 'c',
  name: 'Visa',
  creditLimit: 10000,
  outstandingAmount: outstanding,
  billingCycle: 30,
  dueDate: due ?? DateTime.now().add(const Duration(days: 10)),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await DataManager.saveAccounts([
      Account(id: 'a', name: 'Bank', type: 'bank', balance: 5000),
    ]);
    await DataManager.saveCreditCards([card()]);
  });

  Future<(double, double)> balances() async {
    final c = (await DataManager.getCreditCards()).single;
    return (c.outstandingAmount, c.availableLimit);
  }

  test('spend, edit and delete keep outstanding and available right', () async {
    await TransactionBalanceService.update(added: [txn('expense', 500)]);
    expect(await balances(), (1500.0, 8500.0));
    await TransactionBalanceService.update(
      removed: [txn('expense', 500)],
      added: [txn('expense', 200)],
    );
    expect(await balances(), (1200.0, 8800.0));
    await TransactionBalanceService.update(removed: [txn('expense', 200)]);
    expect(await balances(), (1000.0, 9000.0));
  });

  test('transfer from bank pays the card and undoes cleanly', () async {
    final pay = txn('transfer', 400, from: 'a', to: 'card_c');
    await TransactionBalanceService.update(added: [pay]);
    expect(await balances(), (600.0, 9400.0));
    expect((await DataManager.getAccounts()).single.balance, 4600);
    await TransactionBalanceService.update(removed: [pay]);
    expect(await balances(), (1000.0, 9000.0));
    expect((await DataManager.getAccounts()).single.balance, 5000);
  });

  test('due dates', () {
    final now = DateTime.now();
    expect(card(due: DateTime(now.year, now.month, now.day)).isOverdue, false);
    final late = card(due: now.subtract(const Duration(days: 100)));
    expect(late.isOverdue, true);
    late.recordPayment(100);
    expect(late.isOverdue, false);
    final settled = card(
      outstanding: 0,
      due: now.subtract(const Duration(days: 5)),
    )..recordExpense(50);
    expect(settled.isOverdue, false);
  });

  test('repairs saved data from older versions', () {
    final c = CreditCard.fromJson({
      ...card().toJson(),
      'availableLimit': 123,
      'status': 'overdue',
    });
    expect((c.availableLimit, c.isActive), (9000, true));
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: home));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  String text(WidgetTester tester, String label) =>
      tester.widget<TextFormField>(field(label)).controller!.text;

  testWidgets('available limit works out outstanding, and back', (
    tester,
  ) async {
    await pump(tester, const AddCreditCardScreen(currency: '₹'));
    await tester.enterText(field('Card Name'), 'New');
    await tester.enterText(field('Credit Limit'), '50000');
    expect(text(tester, 'Available Limit'), '50000');
    await tester.enterText(field('Available Limit'), '30000');
    expect(text(tester, 'Outstanding Amount'), '20000');
    await tester.enterText(field('Outstanding Amount'), '5000');
    expect(text(tester, 'Available Limit'), '45000');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add Credit Card'));
    await tester.pumpAndSettle();
    final saved = (await DataManager.getCreditCards()).last;
    expect((saved.outstandingAmount, saved.availableLimit), (5000, 45000));
  });

  testWidgets('a card with nothing owed can be added', (tester) async {
    await pump(tester, const AddCreditCardScreen(currency: '₹'));
    await tester.enterText(field('Card Name'), 'New');
    await tester.enterText(field('Credit Limit'), '50000');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add Credit Card'));
    await tester.pumpAndSettle();
    expect(await DataManager.getCreditCards(), hasLength(2));
  });

  testWidgets('PAID records the payment and refreshes the list', (
    tester,
  ) async {
    final overdue = card(due: DateTime.now().subtract(const Duration(days: 3)));
    await DataManager.saveCreditCards([overdue]);
    await pump(
      tester,
      CreditCardsScreen(cards: [overdue], currency: '₹', onChanged: () {}),
    );
    await tester.tap(find.text('PAID'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '400');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('₹600.00'), findsOneWidget);
    expect(find.text('₹9,400.00'), findsOneWidget);
    expect(find.text('OVERDUE'), findsNothing);
  });
}
