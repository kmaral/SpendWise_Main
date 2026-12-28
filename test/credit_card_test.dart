import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/accounts/accounts_screens.dart';
import 'package:spendwise/screens/cards/cards_screens.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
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

  testWidgets('a card shows all its details, and no payment button', (
    tester,
  ) async {
    final overdue = card(due: DateTime.now().subtract(const Duration(days: 3)));
    await DataManager.saveCreditCards([overdue]);
    await pump(
      tester,
      CreditCardsScreen(cards: [overdue], currency: '₹', onChanged: () {}),
    );
    expect(find.text('Record payment'), findsNothing);
    expect(find.textContaining('Overdue since'), findsOneWidget);
    await tester.tap(find.text('Visa'));
    await tester.pumpAndSettle();
    for (final t in ['Available', '₹9,000.00', 'Credit limit', '10.0%']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    expect(find.textContaining('3 days ago'), findsOneWidget);
    expect(find.textContaining('ayment'), findsNothing);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.byType(EditCreditCardScreen), findsOneWidget);
  });

  testWidgets('cards are listed as accounts and open there', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    var changes = 0;
    await pump(
      tester,
      Scaffold(
        body: AccountsScreen(
          accounts: const [],
          creditCards: [card()],
          currency: '₹',
          onChanged: () => changes++,
        ),
      ),
    );
    expect(find.text('10% used'), findsOneWidget);
    expect(find.text('Pay'), findsNothing);
    await tester.tap(find.text('Visa'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10)); // Only looked at.
    await tester.pumpAndSettle();
    expect(changes, 0);
    await tester.tap(find.text('Visa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(changes, 1);
  });

  testWidgets('Credit Card is an account type and opens the card form', (
    tester,
  ) async {
    await pump(tester, const AddAccountScreen(currency: '₹', creditCards: []));
    Future<void> choose() async {
      await tester.tap(find.text('Cash'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Credit Card').last);
      await tester.pumpAndSettle();
      expect(find.byType(AddCreditCardScreen), findsOneWidget);
    }

    await choose();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await choose(); // Back on Cash after changing one's mind.
  });

  testWidgets('spending on a used-up card from the form', (tester) async {
    await DataManager.saveCreditCards([card(outstanding: 10000)]);
    await pump(
      tester,
      AddTransactionScreen(
        categories: await DataManager.getCategories(),
        currency: '₹',
        initialTitle: 'Dinner',
      ),
    );
    await tester.enterText(field('Amount'), '250');
    await tester.tap(find.text('Bank'));
    await tester.pumpAndSettle();
    expect(find.text('₹0 left'), findsOneWidget);
    await tester.tap(find.text('Visa').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'Add Transaction'));
    await tester.pumpAndSettle();
    expect(await balances(), (10250.0, -250.0));
    expect((await DataManager.getAccounts()).single.balance, 5000);
  });
}
