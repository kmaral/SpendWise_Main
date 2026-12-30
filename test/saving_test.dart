import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/accounts/accounts_screens.dart';
import 'package:spendwise/screens/cards/cards_screens.dart';
import 'package:spendwise/screens/categories/categories_screens.dart';
import 'package:spendwise/screens/loans/loans_screens.dart';
import 'package:spendwise/screens/payment_methods/payment_methods_screens.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/services/notification_service.dart';
import 'package:spendwise/utils/save_once.dart';

Category category(String id, String name, {double? budget}) => Category(
  id: id,
  name: name,
  icon: 'Category',
  color: '#607D8B',
  budgetLimit: budget,
);

Transaction txn(String id, String category, {String type = 'expense'}) =>
    Transaction(
      id: id,
      description: 'x',
      amount: 100,
      category: category,
      type: type,
      date: DateTime.now(),
      accountId: 'a',
      additionalCategories: ['Goa'],
    );

class _Saver extends StatefulWidget {
  final Future<void> Function() save;
  const _Saver(this.save);
  @override
  State<_Saver> createState() => _SaverState();
}

class _SaverState extends State<_Saver> with SaveOnce {
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => saveOnce(widget.save),
    child: const Text('Go'),
  );
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await DataManager.saveCategories([
      category('1', 'Food', budget: 500),
      category('2', 'Travel'),
    ]);
    await DataManager.saveAccounts([
      Account(id: 'a', name: 'Bank', type: 'bank', balance: 1000),
    ]);
  });

  /// Opens [page] on top of another, as in the app.
  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => page),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }

  Future<void> fill(WidgetTester tester, String label, String text) =>
      tester.enterText(find.widgetWithText(TextFormField, label).first, text);

  Future<void> press(WidgetTester tester, String text, {int times = 1}) async {
    await tester.ensureVisible(find.text(text).last);
    final at = tester.getCenter(find.text(text).last);
    for (var i = 0; i < times; i++) {
      await tester.tapAt(at);
    }
    await tester.pumpAndSettle();
  }

  testWidgets('a second tap while saving does nothing; failing says so', (
    tester,
  ) async {
    var saved = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: _Saver(() async {
            await Future<void>.delayed(const Duration(seconds: 1));
            if (++saved == 2) throw Exception('offline');
          }),
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.tap(find.text('Go'));
    await tester.pump(const Duration(seconds: 2));
    expect(saved, 1);
    await tester.tap(find.text('Go'));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.textContaining("Couldn't save"), findsOneWidget);
  });

  testWidgets('add, edit and delete a transaction keeps the balance right', (
    tester,
  ) async {
    final categories = await DataManager.getCategories();
    Future<double> balance() async =>
        (await DataManager.getAccounts()).single.balance;

    await open(
      tester,
      AddTransactionScreen(categories: categories, currency: '₹'),
    );
    await tester.enterText(find.byType(TextFormField).at(0), 'Lunch');
    await tester.enterText(find.byType(TextFormField).at(1), '100');
    await tester.tap(find.byType(DropdownButtonFormField<String>).at(0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bank').last);
    await tester.pumpAndSettle();
    await press(tester, 'Add Transaction', times: 2);
    final added = (await DataManager.getTransactions()).single;
    expect(
      (added.description, added.amount, added.accountId),
      ('Lunch', 100, 'a'),
    );
    expect(await balance(), 900);

    await open(
      tester,
      EditTransactionScreen(
        transaction: added,
        categories: categories,
        currency: '₹',
      ),
    );
    await tester.enterText(find.byType(TextFormField).at(1), '250');
    await press(tester, 'Update Transaction', times: 2);
    expect(await balance(), 750);

    await open(
      tester,
      EditTransactionScreen(
        transaction: (await DataManager.getTransactions()).single,
        categories: categories,
        currency: '₹',
      ),
    );
    await tester.tap(find.byIcon(Icons.delete));
    await tester.pumpAndSettle();
    await press(tester, 'Delete');
    expect(await DataManager.getTransactions(), isEmpty);
    expect(await balance(), 1000);
  });

  testWidgets('renaming a category takes its transactions along', (
    tester,
  ) async {
    await DataManager.saveTransactions([
      txn('1', 'Food'),
      txn('2', 'Travel'),
      txn('3', 'Food', type: 'income'),
    ]);
    final food = (await DataManager.getCategories()).first;
    await open(tester, EditCategoryScreen(category: food, currency: '₹'));

    await fill(tester, 'Category Name', ' travel ');
    await press(tester, 'Update Category');
    expect(find.textContaining('You already have a category'), findsOneWidget);
    await fill(tester, 'Category Name', '   ');
    await press(tester, 'Update Category');
    expect(find.text('Enter a name'), findsOneWidget);
    await fill(tester, 'Category Name', 'Groceries');
    await fill(tester, 'Budget Limit', 'abc');
    await press(tester, 'Update Category');
    expect(find.text('Enter a valid number'), findsOneWidget);
    await fill(tester, 'Budget Limit', '700');
    await press(tester, 'Update Category');

    final saved = (await DataManager.getCategories()).first;
    expect((saved.name, saved.budgetLimit), ('Groceries', 700));
    final all = await DataManager.getTransactions();
    expect([for (final t in all) t.category], ['Groceries', 'Travel', 'Food']);
    expect(all.first.tags, ['Goa']);
  });

  testWidgets('adds a category once, not under a name in use', (tester) async {
    await open(tester, const AddCategoryScreen(currency: '₹'));
    await fill(tester, 'Category Name', 'FOOD');
    await press(tester, 'Add Category');
    expect(find.textContaining('You already have a category'), findsOneWidget);
    await fill(tester, 'Category Name', 'Pets ');
    await press(tester, 'Add Category', times: 2);
    expect(
      [for (final c in await DataManager.getCategories()) c.name],
      ['Food', 'Travel', 'Pets'],
    );
  });

  testWidgets('adds and deletes accounts, cards and loans', (tester) async {
    await open(tester, const AddAccountScreen(currency: '₹', creditCards: []));
    await tester.enterText(find.byType(TextFormField).at(0), 'Wallet');
    await press(tester, 'Add Account', times: 2);
    expect((await DataManager.getAccounts()).length, 2);
    await open(
      tester,
      EditAccountScreen(
        account: (await DataManager.getAccounts()).last,
        currency: '₹',
        creditCards: const [],
      ),
    );
    await tester.tap(find.byIcon(Icons.delete));
    await tester.pumpAndSettle();
    await press(tester, 'Delete');
    expect((await DataManager.getAccounts()).single.name, 'Bank');

    await open(tester, const AddCreditCardScreen(currency: '₹'));
    await tester.enterText(find.byType(TextFormField).at(0), 'Visa');
    await fill(tester, 'Credit Limit', '5000');
    await press(tester, 'Add Credit Card', times: 2);
    final card = (await DataManager.getCreditCards()).single;
    expect((card.creditLimit, card.availableLimit), (5000, 5000));

    await open(tester, const AddLoanScreen(currency: '₹'));
    await tester.enterText(find.byType(TextFormField).at(0), 'Home');
    await press(tester, 'Add Loan');
    // Nothing is saved while fields are missing.
    expect(await DataManager.getLoans(), isEmpty);
  });

  testWidgets('deletes a payment method', (tester) async {
    await DataManager.savePaymentMethods([
      PaymentMethod(id: 'u', name: 'GPay', type: 'upi', upiId: 'me@bank'),
      PaymentMethod(id: 'v', name: 'PhonePe', type: 'upi', upiId: 'me@ybl'),
    ]);
    await open(
      tester,
      EditPaymentMethodScreen(
        method: (await DataManager.getPaymentMethods()).first,
        accounts: const [],
        creditCards: const [],
      ),
    );
    await tester.tap(find.byIcon(Icons.delete));
    await tester.pumpAndSettle();
    await press(tester, 'Delete');
    expect((await DataManager.getPaymentMethods()).single.name, 'PhonePe');
  });

  test('reminders come before the due day, also across a month end', () {
    int day(DateTime due, int before) =>
        NotificationService.reminderDayFor(due, before);
    expect(day(DateTime(2026, 12, 20), 3), 17);
    expect(day(DateTime(2027, 1, 2), 3), 30);
  });
}
