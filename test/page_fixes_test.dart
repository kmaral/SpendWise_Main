import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/accounts/accounts_screens.dart';
import 'package:spendwise/screens/loans/loans_screens.dart';
import 'package:spendwise/screens/reports/reports_screen.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/theme/app_theme.dart';

final now = DateTime.now();

Transaction txn(String id, String type, double amount, String category) =>
    Transaction(
      id: id,
      description: 'txn $id',
      amount: amount,
      category: category,
      type: type,
      date: DateTime(now.year, now.month, 1, 10),
    );

Loan loan() => Loan(
  id: 'l',
  name: 'Home loan',
  lender: 'SBI',
  principalAmount: 100000,
  totalPaid: 10000,
  remainingAmount: 90000,
  emiAmount: 5000,
  interestRate: 8.5,
  tenureMonths: 20,
  status: 'active',
  startDate: DateTime(2026, 1, 31),
  endDate: DateTime(2027, 9, 30),
  nextDueDate: DateTime(2027, 1, 31),
  profileId: 'me',
  groupId: 'g',
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
  });

  Future<void> show(WidgetTester tester, Widget page) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildAppTheme(Brightness.light),
        home: const SizedBox(),
      ),
    );
    // Pushed, as in the app, so that saving can pop it.
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(MaterialPageRoute<void>(builder: (_) => page));
    await tester.pumpAndSettle();
  }

  test('single transactions are kept in on-device storage', () async {
    await DataManager.saveTransaction(txn('1', 'expense', 10, 'Food'));
    await DataManager.saveTransaction(txn('2', 'expense', 20, 'Food'));
    await DataManager.saveTransaction(txn('1', 'expense', 15, 'Food'));
    var all = await DataManager.getTransactions();
    expect(all.map((t) => (t.id, t.amount)), [('1', 15.0), ('2', 20.0)]);
    await DataManager.deleteTransaction('1');
    all = await DataManager.getTransactions();
    expect(all.single.id, '2');
  });

  test('built-in categories have their own icons', () async {
    final generic = (await DataManager.getCategories()).where(
      (c) => c.iconData == Icons.category,
    );
    expect(generic.map((c) => c.name), isEmpty);
  });

  testWidgets('a recorded loan payment is saved without pressing Update', (
    tester,
  ) async {
    await DataManager.saveLoans([loan()]);
    await show(tester, EditLoanScreen(loan: loan(), currency: '₹'));

    await tester.scrollUntilVisible(
      find.text('Record Payment'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Record Payment'));
    await tester.pumpAndSettle();

    // An empty amount used to crash.
    final amount = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(TextFormField, 'Amount'),
    );
    await tester.enterText(amount, '');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.enterText(amount, '5000');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final saved = (await DataManager.getLoans()).single;
    expect((saved.paidAmount, saved.remainingAmount), (15000.0, 85000.0));
    expect(saved.paymentHistory.single.amount, 5000);
    // 31 Jan plus a month stays in February.
    expect(saved.nextPaymentDate, DateTime(2027, 2, 28));
    expect((saved.profileId, saved.groupId), ('me', 'g'));
  });

  testWidgets('closed loans show only the total taken', (
    tester,
  ) async {
    Loan closed(String id, double principal, double paid, double emi) =>
        loan().copyWith(
          id: id,
          status: 'closed',
          principalAmount: principal,
          totalPaid: paid,
          remainingAmount: principal - paid,
          emiAmount: emi,
        );
    await show(
      tester,
      LoansScreen(
        loans: [
          loan(),
          closed('x', 200000, 200000, 7000),
          closed('y', 50000, 49000, 1500),
        ],
        currency: '₹',
        onChanged: () {},
      ),
    );
    // Active and All stay as they were.
    expect(find.text('Total Loan Amount Taken'), findsNothing);
    expect(find.text('Outstanding'), findsOneWidget);
    // The filter keeps its size whichever button is selected.
    Rect filter() => tester.getRect(find.byType(SegmentedButton<String>));
    final size = filter();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(filter(), size);
    expect(find.text('Total Loan Amount Taken'), findsNothing);

    await tester.tap(find.text('Closed'));
    await tester.pumpAndSettle();
    expect(find.text('Total Loan Amount Taken'), findsOneWidget);
    expect(find.text('₹2,50,000'), findsOneWidget);
    expect(find.text('Outstanding'), findsNothing);
    expect(filter(), size);
    expect(find.text('Total EMI'), findsNothing);
  });

  testWidgets('loans sort by each option, separately in every tab', (
    tester,
  ) async {
    Loan make(String name, DateTime start, double amount, int tenure) =>
        loan().copyWith(
          id: name,
          name: name,
          startDate: start,
          principalAmount: amount,
          tenureMonths: tenure,
        );
    await show(
      tester,
      LoansScreen(
        loans: [
          make('bike', DateTime(2025, 3), 300, 12),
          make('Car', DateTime(2026, 2), 200, 36),
          make('Apple', DateTime(2025, 11), 100, 24),
        ],
        currency: '₹',
        onChanged: () {},
      ),
    );
    tester.view.physicalSize = const Size(400, 2400);
    await tester.pumpAndSettle();
    List<String> order() {
      final names = ['bike', 'Car', 'Apple'];
      double y(String n) => tester.getTopLeft(find.text(n)).dy;
      return names..sort((a, b) => y(a).compareTo(y(b)));
    }

    Future<void> sortBy(String option) async {
      await tester.tap(find.byTooltip('Sort loans'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    // By year and then month, newest first, unless changed.
    expect(order(), ['Car', 'Apple', 'bike']);
    await tester.tap(find.text('Newest first'));
    await tester.pumpAndSettle();
    expect(order(), ['bike', 'Apple', 'Car']);
    await sortBy('Name');
    expect(order(), ['Apple', 'bike', 'Car']);
    await sortBy('Month');
    expect(order(), ['Car', 'bike', 'Apple']);
    await sortBy('Loan amount');
    expect(order(), ['bike', 'Car', 'Apple']);
    await sortBy('Tenure');
    expect(order(), ['Car', 'Apple', 'bike']);

    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.text('Sort: Year'), findsOneWidget);
    await tester.tap(find.text('Active'));
    await tester.pumpAndSettle();
    expect(find.text('Sort: Tenure'), findsOneWidget);
  });

  testWidgets('clearing an optional loan or account field sticks', (
    tester,
  ) async {
    await DataManager.saveLoans([loan()]);
    await show(tester, EditLoanScreen(loan: loan(), currency: '₹'));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Lender / Bank Name'),
      '',
    );
    await tester.tap(find.text('Update Loan Details'));
    await tester.pumpAndSettle();
    final savedLoan = (await DataManager.getLoans()).single;
    expect((savedLoan.lender, savedLoan.interestRate), (null, 8.5));

    final account = Account(
      id: 'a',
      name: 'Main',
      type: 'bank',
      balance: 100,
      bankName: 'HDFC',
      profileId: 'me',
    );
    await DataManager.saveAccounts([account]);
    await show(
      tester,
      EditAccountScreen(account: account, currency: '₹', creditCards: const []),
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'HDFC'), '');
    await tester.tap(find.text('Update Account'));
    await tester.pumpAndSettle();
    final savedAccount = (await DataManager.getAccounts()).single;
    expect((savedAccount.bankName, savedAccount.profileId), (null, 'me'));
  });

  testWidgets('yearly report does not count transfers as spending', (
    tester,
  ) async {
    await show(
      tester,
      Scaffold(
        body: ReportsScreen(
          transactions: [
            txn('1', 'expense', 300, 'Food'),
            txn('2', 'transfer', 7000, 'Transfer'),
          ],
          categories: const [],
          currency: '₹',
        ),
      ),
    );
    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yearly'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('₹300').first,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('7,300'), findsNothing);
  });

  testWidgets('a deleted category does not borrow another one\'s icon', (
    tester,
  ) async {
    await show(
      tester,
      Scaffold(
        body: TransactionsListScreen(
          transactions: [txn('1', 'expense', 300, 'Deleted one')],
          categories: [
            Category(id: 'r', name: 'Rent', icon: 'Home', color: '#ff0000'),
          ],
          currency: '₹',
          onChanged: () {},
        ),
      ),
    );
    expect(find.byIcon(Icons.home), findsNothing);
    expect(find.byIcon(Icons.category), findsOneWidget);
  });
}
