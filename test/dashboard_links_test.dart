import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/accounts/accounts_screens.dart';
import 'package:spendwise/screens/cards/cards_screens.dart';
import 'package:spendwise/screens/dashboard/net_worth_screen.dart';
import 'package:spendwise/screens/investments/investments_screen.dart';
import 'package:spendwise/screens/loans/loans_screens.dart';
import 'package:spendwise/screens/main_screen.dart';
import 'package:spendwise/screens/online/online_orders_screen.dart';
import 'package:spendwise/screens/reports/reports_screen.dart';
import 'package:spendwise/screens/transactions/transaction_group_screen.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/screens/upi/upi_reports_screen.dart';
import 'package:spendwise/theme/app_theme.dart';

import 'dashboard_sections_test.dart' show everySection;
import 'loan_report_test.dart' show loan;

void main() {
  final now = DateTime.now();
  final longAgo = DateTime(now.year - 2, 3, 4);
  Transaction t(
    String name,
    double amount, {
    String type = 'expense',
    String category = 'Food',
    String? method,
    DateTime? date,
  }) => Transaction(
    id: name,
    description: name,
    amount: amount,
    category: category,
    type: type,
    date: date ?? now,
    paymentMethodId: method,
  );

  Future<void> open(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(everySection);
    DataManager.setFirebaseMode(false);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 4000);
    addTearDown(tester.view.reset);
    await DataManager.saveCategories([
      Category(
        id: 'f',
        name: 'Food',
        icon: 'Category',
        color: '#607D8B',
        budgetLimit: 5000,
      ),
    ]);
    await DataManager.savePaymentMethods([
      for (final n in ['GPay', 'PhonePe'])
        PaymentMethod(id: n, name: n, type: 'upi'),
      PaymentMethod(id: 'cash', name: 'Cash', type: 'cash'),
    ]);
    await DataManager.saveAccounts([
      Account(id: 'a', name: 'Bank A', type: 'bank', balance: 100),
    ]);
    await DataManager.saveLoans([loan().copyWith(id: 'l', name: 'Loan A')]);
    await DataManager.saveCreditCards([
      CreditCard(id: 'c', name: 'Card A', creditLimit: 9, dueDate: now),
    ]);
    for (final n in ['FD A', 'FD B']) {
      await DataManager.saveInvestment(
        Investment(
          id: n,
          name: n,
          type: 'fd',
          investedAmount: 100,
          currentValue: 120,
          startDate: DateTime(2026),
        ),
      );
    }
    await DataManager.saveTransactions([
      t('Lunch', 101, method: 'GPay'),
      t('Dinner', 102, method: 'PhonePe'),
      t('Snack', 103, method: 'cash'),
      t('Swiggy', 104),
      t('Bus', 105, category: 'Gone'),
      t('Gift', 206, type: 'income', category: 'Gifts', method: 'GPay'),
      t('Old lunch', 107, method: 'GPay', date: longAgo),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: MainScreen(currency: '₹', onSettingsChanged: () {}),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> back(WidgetTester tester) async {
    await tester.pageBack();
    await tester.pumpAndSettle();
  }

  /// A line of a card, which has its count after the name.
  Finder line(String name, String count) => find.text('$name · $count');

  /// What the page of transactions lists.
  Set<String> listed(WidgetTester tester) => {
    for (final tile in tester.widgetList<ListTile>(
      find.descendant(
        of: find.byType(TransactionGroupScreen),
        matching: find.byType(ListTile),
      ),
    ))
      (tile.title! as Text).data!,
  };

  testWidgets('cards open their own page', (tester) async {
    await open(tester);
    for (final (text, page) in [
      ('Net Worth', NetWorthScreen),
      ('Total Assets', NetWorthScreen),
      ('Total Liabilities', NetWorthScreen),
      ('Active Loans', LoansScreen),
      ('Credit Cards', CreditCardsScreen),
      ('Investments', InvestmentsScreen),
      ('Online Orders', OnlineOrdersScreen),
      ('UPI', UpiReportsScreen),
    ]) {
      await tap(tester, find.text(text));
      expect(find.byType(page), findsOneWidget, reason: text);
      await back(tester);
    }
    // One line for each kind, not each investment.
    expect(find.text('FD B'), findsNothing);
    expect(find.text('2 investments • +20.0%'), findsOneWidget);
    await tap(tester, line('Fixed Deposit', '2'));
    expect(
      tester.widget<InvestmentsScreen>(find.byType(InvestmentsScreen)).type,
      'fd',
    );
    await back(tester);
    await tap(tester, find.text('Account Balance'));
    expect(find.byType(AccountsScreen), findsOneWidget);
  });

  testWidgets('numbers open the transactions behind them', (tester) async {
    await open(tester);
    const all = {'Lunch', 'Dinner', 'Snack', 'Swiggy', 'Bus', 'Gift'};
    for (final (what, names) in <(Finder, Set<String>)>[
      (find.text('Income').first, {'Gift'}),
      (find.text('Expense').first, all.difference({'Gift'})),
      (find.text('Balance'), all),
      (find.text('Food'), {'Lunch', 'Dinner', 'Snack', 'Swiggy'}),
      (find.text('Gone'), {'Bus'}),
      (line('Swiggy', '1 order'), {'Swiggy'}),
      (line('GPay', '1 payment'), {'Lunch'}),
      (line('PhonePe', '1 payment'), {'Dinner'}),
    ]) {
      await tap(tester, what);
      expect(listed(tester), names, reason: '$what');
      await back(tester);
    }
  });

  testWidgets('spending opens the category report of the same month', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('₹410 / ₹5,000'), findsOneWidget);
    await tap(tester, find.byTooltip('Previous month'));
    await tap(tester, find.text('Spending & Budget'));
    final report = tester.widget<ReportsScreen>(find.byType(ReportsScreen));
    expect(report.byCategory, isTrue);
    expect(report.period!.contains(DateTime(now.year, now.month, 0)), isTrue);
    expect(find.text('By category'), findsOneWidget);
    // From the bar below it starts as usual.
    await tap(tester, find.text('Dashboard'));
    await tap(tester, find.text('Reports'));
    expect(find.text('By category'), findsNothing);
  });

  testWidgets('a category over its budget comes first', (tester) async {
    await open(tester);
    await DataManager.saveCategories([
      Category(
        id: 'g',
        name: 'Gone',
        icon: 'Category',
        color: '#607D8B',
        budgetLimit: 100,
      ),
    ]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: MainScreen(currency: '₹', onSettingsChanged: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1 over budget'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Gone')).dy,
      lessThan(tester.getTopLeft(find.text('Food')).dy),
    );
  });

  testWidgets('UPI Reports lists its totals', (tester) async {
    await open(tester);
    expect(find.text('₹203'), findsOneWidget);
    expect(find.text('2 payments'), findsOneWidget);
    await tap(tester, find.text('UPI'));
    // The same as on the dashboard; the gift that came in is not in it.
    expect(find.text('PAID BY UPI'), findsOneWidget);
    expect(find.text('₹203.00'), findsOneWidget);
    expect(find.textContaining('1 payment · 1 received'), findsOneWidget);
    for (final gone in ['Income', 'Expense', 'BALANCE']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    // The transactions themselves are on the page, and so is the gift.
    for (final name in ['Lunch', 'Dinner', 'Gift']) {
      expect(find.text(name), findsOneWidget, reason: name);
    }
    expect(find.text('Snack'), findsNothing);
    await tap(tester, find.text('GPay').first);
    expect(listed(tester), {'Lunch', 'Gift'});
    expect(find.text('₹101.00'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
  });

  testWidgets('a transaction opens, and its changes show on the way back', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, find.text('UPI'));
    await tap(tester, find.text('GPay'));
    await tap(tester, find.text('Lunch'));
    expect(
      tester
          .widget<EditTransactionScreen>(find.byType(EditTransactionScreen))
          .transaction
          .id,
      'Lunch',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '333');
    await tap(tester, find.text('Update Transaction'));
    expect(listed(tester), {'Lunch', 'Gift'});
    expect(find.textContaining('333'), findsWidgets);

    // Deleted, or no longer one of these: gone from the list.
    await DataManager.saveTransactions([
      for (final x in await DataManager.getTransactions())
        if (x.id != 'Gift') x,
    ]);
    await tap(tester, find.text('Lunch'));
    await back(tester);
    expect(listed(tester), {'Lunch'});
    await back(tester);
    await back(tester);
    expect(find.text('₹333'), findsWidgets);
  });
}
