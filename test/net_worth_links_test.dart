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
import 'package:spendwise/theme/app_theme.dart';

import 'loan_report_test.dart' show loan;

void main() {
  testWidgets('each row opens its own account, loan or card', (tester) async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 3000);
    addTearDown(tester.view.reset);

    final accounts = [
      for (final n in ['Bank A', 'Bank B'])
        Account(id: n, name: n, type: 'bank', balance: 100),
    ];
    final loans = [
      for (final n in ['Loan A', 'Loan B']) loan().copyWith(id: n, name: n),
    ];
    final cards = [
      for (final n in ['Card A', 'Card B'])
        CreditCard(
          id: n,
          name: n,
          creditLimit: 5000,
          outstandingAmount: 100,
          dueDate: DateTime(2027),
        ),
    ];
    await DataManager.saveAccounts(accounts);
    await DataManager.saveLoans(loans);
    await DataManager.saveCreditCards(cards);
    final investments = [
      for (final (id, type) in [('Gold A', 'gold'), ('FD A', 'fd'), ('FD B', 'fd')])
        Investment(
          id: id,
          name: id,
          type: type,
          investedAmount: 100,
          currentValue: 120,
          startDate: DateTime(2026),
        ),
    ];
    for (final i in investments) {
      await DataManager.saveInvestment(i);
    }
    var changed = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: NetWorthScreen(
          accounts: accounts,
          investments: investments,
          loans: loans,
          creditCards: cards,
          currency: '₹',
          onChanged: () => changed++,
        ),
      ),
    );
    for (final group in [
      'Bank & Cash Accounts',
      'Active Loans',
      'Credit Cards',
      'Investments',
    ]) {
      await tester.tap(find.text(group));
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    Future<void> edit(String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
    }

    // The total is said once, at the top.
    expect(find.text('NET WORTH'), findsOneWidget);
    expect(find.text('Net Worth'), findsNothing);
    await edit('Loan B');
    final page = tester.widget<EditLoanScreen>(find.byType(EditLoanScreen));
    expect(page.loan.id, 'Loan B');
    await tester.tap(find.byTooltip('Report & calculator'));
    await tester.pumpAndSettle();
    expect(find.text('Loan Report'), findsOneWidget);
    await back();
    await back();

    await edit('Card B');
    expect(
      tester
          .widget<EditCreditCardScreen>(find.byType(EditCreditCardScreen))
          .card
          .id,
      'Card B',
    );
    await back();

    await edit('Bank B');
    expect(
      tester
          .widget<EditAccountScreen>(find.byType(EditAccountScreen))
          .account
          .id,
      'Bank B',
    );
    // A kind of investment opens only its own holdings.
    await back();
    await tester.tap(find.text('Fixed Deposit'));
    await tester.pumpAndSettle();
    expect(find.byType(InvestmentsScreen), findsOneWidget);
    expect(find.text('Fixed Deposit'), findsWidgets);
    expect(find.textContaining('FD A'), findsWidgets);
    expect(find.textContaining('FD B'), findsWidgets);
    expect(find.textContaining('Gold'), findsNothing);
    // A new one starts as the same kind.
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('Interest Rate (% a year)'), findsOneWidget);
    await back();
    await back();
    await edit('Bank B');

    // What is changed there shows here, with the group still open.
    await DataManager.saveAccount(
      Account(id: 'Bank B', name: 'Renamed', type: 'bank', balance: 7),
    );
    await back();
    expect(find.text('Renamed'), findsOneWidget);
    expect(find.text('Bank B'), findsNothing);
    expect(changed, 5);
  });
}
