import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/accounts/accounts_screens.dart';
import 'package:spendwise/screens/cards/cards_screens.dart';
import 'package:spendwise/screens/categories/categories_screens.dart';
import 'package:spendwise/screens/investments/investments_screen.dart';
import 'package:spendwise/screens/loans/loans_screens.dart';
import 'package:spendwise/screens/payment_methods/payment_methods_screens.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/theme/app_theme.dart';

const c = '₹';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
  });

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: const Scaffold(body: Text('the list')),
      ),
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(MaterialPageRoute<void>(builder: (_) => page));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  /// Copies what [page] shows: refused as it is, saved once [label] is
  /// changed, and then back at the list.
  Future<void> copies(
    WidgetTester tester,
    Widget page, {
    required String title,
    required String save,
    required String label,
    required String value,
    required Future<int> Function() count,
  }) async {
    final before = await count();
    await open(tester, page);
    await tap(tester, find.byTooltip('Copy'));
    expect(find.text(title), findsOneWidget);

    await tap(tester, find.text(save));
    expect(find.textContaining('already'), findsOneWidget);
    expect(await count(), before);

    await tester.enterText(field(label), value);
    await tap(tester, find.text(save));
    expect(await count(), before + 1);
    expect(find.text('the list'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  testWidgets('an account', (tester) async {
    final account = Account(
      id: 'a',
      name: 'Savings',
      type: 'bank',
      balance: 5000,
      bankName: 'HDFC Bank',
      accountNumber: '123',
      isDefault: true,
    );
    await DataManager.saveAccounts([account]);
    await copies(
      tester,
      EditAccountScreen(account: account, currency: c, creditCards: const []),
      title: 'Copy Account',
      save: 'Add Account',
      label: 'Account Number',
      value: '456',
      count: () async => (await DataManager.getAccounts()).length,
    );
    final [old, copy] = await DataManager.getAccounts();
    expect((old.balance, old.accountNumber), (5000, '123'));
    expect(
      (copy.name, copy.bankName, copy.accountNumber, copy.balance),
      ('Savings', 'HDFC Bank', '456', 0),
    );
    expect(copy.isDefault, isFalse);
  });

  testWidgets('a credit card', (tester) async {
    final card = CreditCard(
      id: 'c',
      name: 'Visa',
      bank: 'Axis Bank',
      cardNumber: '1111',
      creditLimit: 90000,
      outstandingAmount: 700,
      dueDate: DateTime(2027, 1, 5),
    );
    await DataManager.saveCreditCards([card]);
    await copies(
      tester,
      EditCreditCardScreen(card: card, currency: c),
      title: 'Copy Credit Card',
      save: 'Add Credit Card',
      label: 'Last 4 Digits (Optional)',
      value: '2222',
      count: () async => (await DataManager.getCreditCards()).length,
    );
    final copy = (await DataManager.getCreditCards()).last;
    expect(
      (copy.bank, copy.creditLimit, copy.outstandingAmount, copy.dueDate),
      ('Axis Bank', 90000, 0, DateTime(2027, 1, 5)),
    );
  });

  testWidgets('a loan', (tester) async {
    final loan = Loan(
      id: 'l',
      name: 'Car',
      lender: 'SBI',
      type: 'car',
      principalAmount: 100000,
      totalPaid: 5000,
      principalPaid: 4000,
      remainingAmount: 96000,
      emiAmount: 5000,
      interestRate: 9.5,
      tenureMonths: 24,
      status: 'active',
      startDate: DateTime(2026, 1, 10),
      endDate: DateTime(2028, 1, 10),
      nextDueDate: DateTime(2026, 3, 10),
    );
    await DataManager.saveLoans([loan]);
    await copies(
      tester,
      EditLoanScreen(loan: loan, currency: c),
      title: 'Copy Loan',
      save: 'Add Loan',
      label: 'Loan Name',
      value: 'Second car',
      count: () async => (await DataManager.getLoans()).length,
    );
    final copy = (await DataManager.getLoans()).last;
    expect(
      (copy.lender, copy.type, copy.interestRate, copy.tenureMonths),
      ('SBI', 'car', 9.5, 24),
    );
    expect((copy.totalPaid, copy.remainingAmount), (0, 100000));
  });

  testWidgets('a payment method', (tester) async {
    final method = PaymentMethod(
      id: 'm',
      name: 'GPay',
      type: 'upi',
      upiId: 'me@bank',
      linkedAccountId: 'deleted',
    );
    await DataManager.savePaymentMethods([method]);
    await copies(
      tester,
      EditPaymentMethodScreen(
        method: method,
        accounts: const [],
        creditCards: const [],
      ),
      title: 'Copy Payment Method',
      save: 'Add Payment Method',
      label: 'UPI ID',
      value: 'me@other',
      count: () async => (await DataManager.getPaymentMethods()).length,
    );
  });

  testWidgets('a category', (tester) async {
    final category = Category(
      id: 'k',
      name: 'Pets',
      icon: 'Category',
      color: '#607D8B',
      budgetLimit: 900,
    );
    await DataManager.saveCategories([category]);
    await copies(
      tester,
      EditCategoryScreen(category: category, currency: c),
      title: 'Copy Category',
      save: 'Add Category',
      label: 'Category Name',
      value: 'Vet',
      count: () async => (await DataManager.getCategories()).length,
    );
    final copy = (await DataManager.getCategories()).last;
    expect((copy.name, copy.budgetLimit), ('Vet', 900));
  });

  final categories = [
    for (final n in ['Food', 'Rent'])
      Category(id: n, name: n, icon: 'Category', color: '#607D8B'),
  ];
  Transaction rent(DateTime date, {String account = 'b'}) => Transaction(
    id: 't',
    description: 'Flat',
    amount: 900,
    category: 'Rent',
    type: 'expense',
    date: date,
    accountId: account,
    additionalCategories: ['Home'],
    notes: 'monthly',
  );
  Future<void> seed(Transaction t) async {
    await DataManager.saveCategories(categories);
    await DataManager.saveAccounts([
      for (final id in ['a', 'b'])
        Account(id: id, name: id, type: 'cash', balance: 5000),
    ]);
    await DataManager.saveTransactions([t]);
  }

  testWidgets('a transaction of today, only once changed', (tester) async {
    final t = rent(DateTime.now());
    await seed(t);
    await copies(
      tester,
      EditTransactionScreen(
        transaction: t,
        categories: categories,
        currency: c,
      ),
      title: 'Copy Transaction',
      save: 'Add Transaction',
      label: 'Amount',
      value: '950',
      count: () async => (await DataManager.getTransactions()).length,
    );
    final copy = (await DataManager.getTransactions()).firstWhere(
      (x) => x.id != 't',
    );
    expect(
      (copy.category, copy.accountId, copy.amount, copy.notes),
      ('Rent', 'b', 950, 'monthly'),
    );
    expect(copy.tags, ['Home']);
    // Only the copy's money moved, and from the account that was copied.
    final [a, b] = await DataManager.getAccounts();
    expect((a.balance, b.balance), (5000, 4050));
  });

  testWidgets('an older transaction, as it is, for today', (tester) async {
    final t = rent(DateTime.now().subtract(const Duration(days: 40)));
    await seed(t);
    await open(
      tester,
      EditTransactionScreen(
        transaction: t,
        categories: categories,
        currency: c,
      ),
    );
    await tap(tester, find.byTooltip('Copy'));
    await tap(tester, find.text('Add Transaction'));
    final all = await DataManager.getTransactions();
    expect(all.length, 2);
    expect(
      DateUtils.isSameDay(
        all.firstWhere((x) => x.id != 't').date,
        DateTime.now(),
      ),
      isTrue,
    );
  });

  testWidgets('a transaction whose account is gone asks for one', (
    tester,
  ) async {
    final t = rent(DateTime(2026), account: 'loan_closed');
    await seed(t);
    await open(
      tester,
      AddTransactionScreen(categories: categories, currency: c, copyFrom: t),
    );
    expect(tester.takeException(), isNull);
    await tap(tester, find.text('Add Transaction'));
    expect((await DataManager.getTransactions()).length, 1);
  });

  testWidgets('an investment, from its details or its page', (tester) async {
    final fd = Investment(
      id: 'i',
      name: 'My FD',
      type: 'fd',
      heldWith: 'Canara Bank',
      investedAmount: 1000,
      currentValue: 1000,
      interestRate: 7,
      startDate: DateTime(2026, 1, 5),
      maturityDate: DateTime(2028, 1, 5),
    );
    await DataManager.saveInvestment(fd);
    Future<List<Investment>> all() => DataManager.getInvestments();
    await open(tester, const InvestmentsScreen(currency: c));

    await tap(tester, find.text('My FD'));
    await tap(tester, find.text('Copy'));
    expect(find.text('Copy Investment'), findsOneWidget);
    await tap(tester, find.text('Save'));
    expect(find.textContaining('already exists'), findsOneWidget);
    expect((await all()).length, 1);
    await tester.enterText(field('Name *'), 'Second FD');
    await tap(tester, find.text('Save'));
    final copy = (await all()).last;
    expect(
      (copy.name, copy.heldWith, copy.interestRate, copy.maturityDate),
      ('Second FD', 'Canara Bank', 7, DateTime(2028, 1, 5)),
    );

    await tap(tester, find.text('Second FD'));
    await tap(tester, find.text('Edit'));
    await tap(tester, find.byTooltip('Copy'));
    await tester.enterText(field('Name *'), 'Third FD');
    await tap(tester, find.text('Save'));
    expect((await all()).length, 3);
    expect(find.text('Third FD'), findsOneWidget);
    expect(find.text('Edit Investment'), findsNothing);
  });
}
