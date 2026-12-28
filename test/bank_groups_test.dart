import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/cards/cards_screens.dart';
import 'package:spendwise/screens/loans/loans_screens.dart';
import 'package:spendwise/screens/reports/payment_method_report_screen.dart';
import 'package:spendwise/screens/transactions/transaction_group_screen.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/screens/upi/upi_reports_screen.dart';
import 'package:spendwise/theme/app_theme.dart';

import 'loan_report_test.dart' show loan;

Loan bankLoan(
  String name,
  String? bank,
  double left, {
  String status = 'active',
}) => Loan(
  id: name,
  name: name,
  lender: bank,
  principalAmount: 10000,
  totalPaid: 10000 - left,
  principalPaid: 10000 - left,
  remainingAmount: left,
  emiAmount: 100,
  interestRate: loan().interestRate,
  tenureMonths: 60,
  status: status,
  startDate: DateTime(2025),
  endDate: DateTime(2030),
  nextDueDate: DateTime(2027),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
  });

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(Brightness.light), home: page),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  void shows(List<String> yes, List<String> no) {
    for (final t in yes) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    for (final t in no) {
      expect(find.text(t), findsNothing, reason: t);
    }
  }

  testWidgets('loans go by bank, fold away and can be filtered', (
    tester,
  ) async {
    await show(
      tester,
      LoansScreen(
        loans: [
          bankLoan('Home', 'HDFC Bank', 5000),
          bankLoan('Friend', null, 300),
          bankLoan('Car', 'Axis Bank', 2000),
          bankLoan('Bike', ' hdfc bank', 1000),
          bankLoan('Old', 'Canara Bank', 0, status: 'closed'),
        ],
        currency: '₹',
        onChanged: () {},
      ),
    );
    shows(['HDFC Bank', '2 loans', '₹6,000', 'No bank added'], ['Canara Bank']);
    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(y('Home') < y('Axis Bank') && y('Bike') < y('Axis Bank'), isTrue);
    expect(y('Friend') > y('Car'), isTrue);

    await tap(tester, find.text('HDFC Bank'));
    shows(['Car', 'Friend'], ['Home', 'Bike']);
    // Choosing the bank shows its loans even though they were folded away,
    // and the totals above are its own.
    await tap(tester, find.text('HDFC Bank (2)'));
    shows(['Home', 'Bike', '₹6,000', '2 active loans'], ['Car', 'Friend']);

    // It has no closed loans, so that tab shows what there is.
    await tap(tester, find.text('Closed'));
    shows(['Old', 'Canara Bank'], ['Home']);
    await tap(tester, find.text('Active'));
    shows(['Home', 'Bike'], ['Car']);
    await tap(tester, find.text('All banks'));
    shows(['Car', 'Friend'], ['Home']);
  });

  testWidgets('without banks there is nothing to group or filter', (
    tester,
  ) async {
    await show(
      tester,
      LoansScreen(
        loans: [bankLoan('Home', null, 5000), bankLoan('Car', '', 10)],
        currency: '₹',
        onChanged: () {},
      ),
    );
    shows(['Home', 'Car'], ['No bank added', 'All banks']);
  });

  testWidgets('credit cards go by bank, fold away and can be filtered', (
    tester,
  ) async {
    CreditCard card(String name, String? bank, double owed) => CreditCard(
      id: name,
      name: name,
      bank: bank,
      creditLimit: 9000,
      outstandingAmount: owed,
      dueDate: DateTime(2090),
    );
    await show(
      tester,
      CreditCardsScreen(
        cards: [
          card('Visa', 'HDFC Bank', 100),
          card('Rupay', 'Axis Bank', 250),
          card('Diners', 'HDFC Bank', 300),
        ],
        currency: '₹',
        onChanged: () {},
      ),
    );
    shows(['HDFC Bank', '2 cards', '₹400', 'Axis Bank', '1 card'], []);
    await tap(tester, find.text('Axis Bank'));
    shows(['Visa', 'Diners'], ['Rupay']);
    await tap(tester, find.text('Axis Bank (1)'));
    shows(['Rupay'], ['Visa', 'Diners']);
    await tap(tester, find.text('Rupay'));
    await tap(tester, find.text('Edit'));
    expect(find.byType(EditCreditCardScreen), findsOneWidget);
  });

  Future<List<Transaction>> payments() async {
    final list = [
      for (final (name, method) in [
        ('Lunch', 'gpay'),
        ('Dinner', 'gpay'),
        ('Taxi', 'phonepe'),
        ('Milk', 'cash'),
      ])
        Transaction(
          id: name,
          description: name,
          amount: 100,
          category: 'Food',
          type: 'expense',
          date: DateTime.now(),
          paymentMethodId: method,
        ),
    ];
    await DataManager.saveTransactions(list);
    await DataManager.savePaymentMethods([
      PaymentMethod(id: 'gpay', name: 'GPay', type: 'upi'),
      PaymentMethod(id: 'phonepe', name: 'PhonePe', type: 'upi'),
      PaymentMethod(id: 'cash', name: 'Wallet', type: 'cash'),
    ]);
    return list;
  }

  /// Opens Lunch from its list, makes it [amount], and goes back twice.
  Future<void> change(WidgetTester tester, String amount) async {
    expect(find.byType(TransactionGroupScreen), findsOneWidget);
    shows(['Lunch', 'Dinner'], ['Taxi', 'Milk']);
    await tap(tester, find.text('Lunch'));
    if (find.text('Edit').evaluate().isNotEmpty) {
      await tap(tester, find.text('Edit'));
    }
    expect(
      tester
          .widget<EditTransactionScreen>(find.byType(EditTransactionScreen))
          .transaction
          .id,
      'Lunch',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount'),
      amount,
    );
    await tap(tester, find.text('Update Transaction'));
    expect(find.byType(TransactionGroupScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
  }

  testWidgets('UPI Reports opens the transactions of an app', (tester) async {
    var changed = 0;
    await show(
      tester,
      UpiReportsScreen(
        transactions: await payments(),
        currency: '₹',
        onChanged: () => changed++,
      ),
    );
    await tap(tester, find.text('GPay'));
    await change(tester, '900');
    // The report counts the new amount: 900 + 100 and 100.
    expect(find.text('-₹1,100.00'), findsOneWidget);
    expect(changed, 1);
  });

  testWidgets('Payment Method Report opens them too', (tester) async {
    await payments();
    await show(tester, const PaymentMethodReportScreen(currency: '₹'));
    // Each app is listed below the total of its kind.
    expect(find.text('Net Banking'), findsNothing);
    await tap(tester, find.text('GPay'));
    await change(tester, '900');
    expect(find.text('₹1,200.00'), findsOneWidget);
    await tap(tester, find.text('UPI'));
    shows(['Lunch', 'Dinner', 'Taxi'], ['Milk']);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.text('Cash'));
    shows(['Milk'], ['Lunch', 'Taxi']);
  });
}
