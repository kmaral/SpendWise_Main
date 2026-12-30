import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/dashboard/dashboard_screen.dart';
import 'package:spendwise/screens/reports/payment_method_report_screen.dart';
import 'package:spendwise/screens/reports/reports_screen.dart';
import 'package:spendwise/screens/transactions/transaction_group_screen.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/theme/app_customization.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/utils/period.dart';

/// A day or a week shows what was spent; income is for months and years. Only
/// an account has a balance, not a UPI app or a report.
void main() {
  final now = DateTime.now();
  Transaction t(String name, double amount, String type) => Transaction(
    id: name,
    description: name,
    amount: amount,
    category: type == 'income' ? 'Salary' : 'Food',
    type: type,
    date: now,
  );
  final all = [
    t('Lunch', 100, 'expense'),
    t('Dinner', 250, 'expense'),
    t('Pay', 9000, 'income'),
    t('To savings', 70, 'transfer'),
  ];

  Future<void> open(WidgetTester tester, Widget page) async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    for (final view in AppCustomization.activeViews.values) {
      view.value = PeriodUnit.month;
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Scaffold(body: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget dashboard(List<Transaction> transactions) => DashboardScreen(
    transactions: transactions,
    categories: const [],
    paymentMethods: const [],
    creditCards: const [],
    loans: const [],
    accounts: const [],
    investments: const [],
    currency: '₹',
  );

  Widget list(List<Transaction> transactions) => TransactionsListScreen(
    transactions: transactions,
    categories: const [],
    currency: '₹',
    onChanged: () {},
  );

  Widget reports(List<Transaction> transactions) => ReportsScreen(
    transactions: transactions,
    categories: const [],
    currency: '₹',
  );

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('dashboard', (tester) async {
    await open(tester, dashboard(all));
    for (final view in ['Daily', 'Weekly']) {
      await tap(tester, find.text(view));
      expect(find.text('Spent'), findsOneWidget, reason: view);
      expect(find.text('₹350'), findsOneWidget, reason: view);
      expect(find.text('2 expenses'), findsOneWidget, reason: view);
      for (final gone in ['Balance', 'Income', 'Expense']) {
        expect(find.text(gone), findsNothing, reason: '$view $gone');
      }
      expect(find.textContaining('of your income'), findsNothing);
    }
    await tap(tester, find.text('Spent'));
    expect(find.byType(TransactionGroupScreen), findsOneWidget);
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text('Dinner'), findsOneWidget);
    expect(find.text('Pay'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    for (final view in ['Monthly', 'Yearly']) {
      await tap(tester, find.text(view));
      for (final shown in ['Balance', 'Income', 'Expense', '₹8,650']) {
        expect(find.text(shown), findsOneWidget, reason: '$view $shown');
      }
      expect(find.text('Spent'), findsNothing, reason: view);
    }
  });

  testWidgets('dashboard on a day with income only', (tester) async {
    await open(tester, dashboard([all[2]]));
    await tap(tester, find.text('Daily'));
    expect(find.text('₹0'), findsOneWidget);
    expect(find.text('No expenses today'), findsOneWidget);
  });

  testWidgets('transactions', (tester) async {
    await open(tester, list(all));
    // The total beside the date follows along.
    expect(find.text('₹8,650'), findsOneWidget);
    for (final view in ['Daily', 'Weekly']) {
      await tap(tester, find.text(view));
      expect(find.text('SPENT'), findsOneWidget, reason: view);
      expect(find.text('₹350.00'), findsOneWidget, reason: view);
      expect(find.text('4 transactions'), findsOneWidget, reason: view);
      expect(find.text('-₹350'), findsOneWidget, reason: view);
      for (final gone in ['BALANCE', 'Income', 'Expense', '₹8,650']) {
        expect(find.text(gone), findsNothing, reason: '$view $gone');
      }
      // Income is still in the list.
      expect(find.text('Pay'), findsOneWidget, reason: view);
    }
    await tap(tester, find.text('Monthly'));
    expect(find.text('BALANCE'), findsOneWidget);
    expect(find.text('₹8,650.00'), findsOneWidget);
    expect(find.text('₹9,000.00'), findsOneWidget);
  });

  testWidgets('reports', (tester) async {
    await open(tester, reports(all));
    void check(Map<String, Matcher> texts, String view) {
      for (final MapEntry(key: text, value: matcher) in texts.entries) {
        expect(find.text(text), matcher, reason: '$view: $text');
      }
    }

    for (final view in ['Monthly', 'Yearly']) {
      await tap(tester, find.text(view));
      check({
        'SPENT': findsOneWidget,
        '₹350.00': findsOneWidget,
        'BALANCE': findsNothing,
        // On the card and below the chart.
        'Income': findsNWidgets(2),
        'Income sources': findsOneWidget,
      }, view);
    }
    for (final view in ['Weekly', 'Daily']) {
      await tap(tester, find.text(view));
      check({
        'SPENT': findsOneWidget,
        '₹350.00': findsOneWidget,
        'BALANCE': findsNothing,
        'Income': findsNothing,
        'Income sources': findsNothing,
      }, view);
    }
    await tap(tester, find.text('Categories'));
    check({
      'Expense by Category': findsOneWidget,
      'Income by Category': findsNothing,
    }, 'Categories');

    // One day of the week, from its own line.
    await tap(tester, find.text('Overview'));
    await tap(tester, find.text('Weekly'));
    await tap(tester, find.textContaining('4 transactions').last);
    check({
      'Net': findsNothing,
      'Income': findsNothing,
      'Pay': findsOneWidget,
    }, 'day');
  });

  testWidgets('reports still show income to someone filtering for it', (
    tester,
  ) async {
    await open(tester, reports(all));
    await tap(tester, find.text('Weekly'));
    await tap(tester, find.byIcon(Icons.filter_list));
    await tap(tester, find.widgetWithText(FilterChip, 'Income'));
    await tap(tester, find.textContaining('Show'));
    expect(find.text('INCOME'), findsOneWidget);
    expect(find.text('₹9,000.00'), findsWidgets);
    expect(find.text('Income sources'), findsOneWidget);
  });

  testWidgets('payment method report counts only what was paid', (
    tester,
  ) async {
    Transaction by(String method, String name, double amount, String type) =>
        t(name, amount, type)..paymentMethodId = method;
    await open(tester, const SizedBox());
    await DataManager.savePaymentMethods([
      PaymentMethod(id: 'g', name: 'GPay', type: 'upi'),
      PaymentMethod(id: 'p', name: 'PhonePe', type: 'upi'),
    ]);
    final items = [
      by('g', 'Lunch', 100, 'expense'),
      by('g', 'Refund', 5000, 'income'),
      by('p', 'Gift', 70, 'income'),
    ];
    await DataManager.saveTransactions(items);
    await tester.pumpWidget(
      const MaterialApp(home: PaymentMethodReportScreen(currency: '₹')),
    );
    await tester.pumpAndSettle();
    // In total, for UPI and for GPay.
    expect(find.text('TOTAL PAID'), findsOneWidget);
    expect(find.text('₹100.00'), findsNWidgets(3));
    expect(find.text('1 payment · 2 received'), findsOneWidget);
    expect(find.text('1 payment · 1 received'), findsOneWidget);
    expect(find.text('1 received'), findsOneWidget);
    expect(find.text('₹0.00'), findsOneWidget);
    await tap(tester, find.text('GPay'));
    expect(find.text('Refund'), findsOneWidget);
    expect(find.text('₹100.00'), findsOneWidget);
    expect(find.text('₹4,900.00'), findsNothing);

    // Filtered down to one app, a month has no balance either.
    for (final page in [list(items), reports(items)]) {
      await tester.pumpWidget(
        MaterialApp(key: UniqueKey(), home: Scaffold(body: page)),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byIcon(Icons.filter_list));
      await tester.ensureVisible(find.widgetWithText(FilterChip, 'GPay'));
      await tap(tester, find.widgetWithText(FilterChip, 'GPay'));
      await tap(tester, find.textContaining('Show'));
      expect(find.text('SPENT'), findsOneWidget);
      expect(find.text('₹100.00'), findsWidgets);
      expect(find.text('BALANCE'), findsNothing);
      expect(find.text('Income'), findsNothing);
    }
  });

  testWidgets('a filter for income still adds it up', (tester) async {
    await open(tester, list(all));
    await tap(tester, find.text('Daily'));
    await tap(tester, find.byIcon(Icons.filter_list));
    await tap(tester, find.widgetWithText(FilterChip, 'Income'));
    await tap(tester, find.textContaining('Show'));
    expect(find.text('INCOME'), findsOneWidget);
    expect(find.text('₹9,000.00'), findsOneWidget);
    expect(find.text('SPENT'), findsNothing);
  });
}
