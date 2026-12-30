import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/accounts/accounts_screens.dart';
import 'package:spendwise/screens/auth/security_screens.dart';
import 'package:spendwise/screens/cards/cards_screens.dart';
import 'package:spendwise/screens/categories/categories_screens.dart';
import 'package:spendwise/screens/dashboard/dashboard_screen.dart';
import 'package:spendwise/screens/dashboard/net_worth_screen.dart';
import 'package:spendwise/screens/investments/investments_screen.dart';
import 'package:spendwise/screens/loans/loan_report_screen.dart';
import 'package:spendwise/screens/loans/loans_screens.dart';
import 'package:spendwise/screens/main_screen.dart';
import 'package:spendwise/screens/online/online_orders_screen.dart';
import 'package:spendwise/screens/payment_methods/payment_methods_screens.dart';
import 'package:spendwise/screens/reports/payment_method_report_screen.dart';
import 'package:spendwise/screens/reports/reports_screen.dart';
import 'package:spendwise/screens/settings/notification_settings_screen.dart';
import 'package:spendwise/screens/settings/backup_screen.dart';
import 'package:spendwise/screens/settings/settings_screen.dart';
import 'package:spendwise/screens/sms/message_import_screen.dart';
import 'package:spendwise/screens/transactions/repeating_screen.dart';
import 'package:spendwise/screens/transactions/statement_screen.dart';
import 'package:spendwise/screens/transactions/transaction_search_screen.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/screens/upi/upi_reports_screen.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/utils/repeats.dart';
import 'package:spendwise/widgets/app_logo.dart';

import 'dashboard_sections_test.dart' show everySection;

const c = '₹';
const long = 'A very long name that somebody could really type in here';

final now = DateTime.now();

List<Account> accounts() => [
  Account(
    id: 'a',
    name: long,
    type: 'bank',
    balance: 98765432.5,
    accountNumber: '99991234',
    bankName: long,
    isDefault: true,
  ),
  Account(id: 'b', name: 'Cash', type: 'cash', balance: -250),
];
List<CreditCard> cards() => [
  CreditCard(
    id: 'c',
    name: long,
    creditLimit: 500000,
    outstandingAmount: 512345.67,
    dueDate: now.subtract(const Duration(days: 3)),
    cardNumber: '4321',
    bank: long,
  ),
];
List<Loan> loans() => [
  for (final (id, left) in [('l', 9000000.0), ('m', 0.0)])
    Loan(
      id: id,
      name: long,
      principalAmount: 10000000,
      totalPaid: 1000000,
      remainingAmount: left,
      emiAmount: 123456,
      tenureMonths: 120,
      status: left == 0 ? 'completed' : 'active',
      startDate: DateTime(2024, 1, 31),
      endDate: DateTime(2034, 1, 31),
      nextDueDate: now,
      lender: long,
      interestRate: 8.75,
    ),
];
List<Investment> investments() => [
  for (final t in [
    'mutual_fund',
    'sip',
    'fd',
    'rd',
    'bonds',
    'stocks',
    'crypto',
    'gold',
  ])
    Investment(
      id: t,
      name: long,
      type: t,
      investedAmount: 1234567,
      currentValue: t == 'fd' ? 0 : 2345678,
      startDate: DateTime(2024, 2, 29),
      sipAmount: 5000,
      sipDate: 31,
      units: 12.345,
      nav: 99.1,
    ),
];
List<PaymentMethod> methods() => [
  PaymentMethod(
    id: 'u',
    name: long,
    type: 'upi',
    upiId: 'somebody.with.long@okhdfcbank',
    linkedAccountId: 'a',
  ),
  PaymentMethod(
    id: 'k',
    name: 'Card',
    type: 'credit_card',
    last4Digits: '4321',
    linkedCreditCardId: 'c',
  ),
];
List<Category> categories() => [
  Category(
    id: '1',
    name: 'Food',
    icon: 'Category',
    color: '#607D8B',
    budgetLimit: 1000,
  ),
  Category(
    id: '2',
    name: long,
    icon: 'Category',
    color: '#607D8B',
    budgetLimit: 10,
  ),
  Category(
    id: '3',
    name: 'Salary',
    icon: 'Category',
    color: '#607D8B',
    type: 'income',
  ),
];
List<Transaction> transactions() => [
  for (var i = 0; i < 40; i++)
    Transaction(
      id: '$i',
      description: i % 5 == 0 ? '$long amazon' : 'Item $i',
      amount: 1234567.89 / (i + 1),
      category: ['Food', long, 'Uncategorized', 'Deleted one'][i % 4],
      type: i % 7 == 0 ? 'income' : 'expense',
      date: now.subtract(Duration(days: i * 3)),
      accountId: ['a', 'card_c', 'loan_l', 'gone', null][i % 5],
      paymentMethodId: ['u', 'k', 'gone', null][i % 4],
      upiId: i.isEven ? 'somebody.with.long@okhdfcbank' : null,
      additionalCategories: i % 3 == 0 ? ['Goa trip', long] : [],
      notes: i % 2 == 0 ? long * 3 : null,
    ),
  Transaction(
    id: 't',
    description: 'Move',
    amount: 500,
    category: 'Transfer',
    type: 'transfer',
    date: now,
    accountId: 'a',
    toAccountId: 'card_c',
  ),
];

void main() {
  setUpAll(() async {
    // The test font is twice as wide as real text.
    var dir = File(Platform.resolvedExecutable).parent;
    while (!Directory(
          '${dir.path}/bin/cache/artifacts/material_fonts',
        ).existsSync() &&
        dir.parent.path != dir.path) {
      dir = dir.parent;
    }
    final fonts = '${dir.path}/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final n in ['Regular', 'Medium', 'Bold', 'Black']) {
      roboto.addFont(
        File(
          '$fonts/Roboto-$n.ttf',
        ).readAsBytes().then((b) => ByteData.view(b.buffer)),
      );
    }
    await roboto.load();
  });
  for (final full in [true, false]) {
    final t = full ? transactions() : <Transaction>[];
    final cat = categories();
    final a = full ? accounts() : <Account>[];
    final cc = full ? cards() : <CreditCard>[];
    final l = full ? loans() : <Loan>[];
    final inv = full ? investments() : <Investment>[];
    final pm = full ? methods() : <PaymentMethod>[];
    Widget tab(Widget w) => Scaffold(body: w);

    final pages = <String, Widget Function()>{
      'main': () => MainScreen(currency: c, onSettingsChanged: () {}),
      'dashboard': () => tab(
        DashboardScreen(
          transactions: t,
          categories: cat,
          paymentMethods: pm,
          creditCards: cc,
          loans: l,
          accounts: a,
          investments: inv,
          currency: c,
        ),
      ),
      'transactions': () => tab(
        TransactionsListScreen(
          transactions: t,
          categories: cat,
          currency: c,
          onChanged: () {},
        ),
      ),
      'add transaction': () =>
          AddTransactionScreen(categories: cat, currency: c),
      if (full)
        'edit transaction': () => EditTransactionScreen(
          transaction: t[3],
          categories: cat,
          currency: c,
        ),
      if (full)
        'edit transfer': () => EditTransactionScreen(
          transaction: t.last,
          categories: cat,
          currency: c,
        ),
      'accounts': () => tab(
        AccountsScreen(
          accounts: a,
          currency: c,
          onChanged: () {},
          creditCards: cc,
        ),
      ),
      'add account': () => AddAccountScreen(currency: c, creditCards: cc),
      if (full)
        'edit account': () =>
            EditAccountScreen(account: a[0], currency: c, creditCards: cc),
      'reports': () =>
          tab(ReportsScreen(transactions: t, categories: cat, currency: c)),
      'net worth': () => NetWorthScreen(
        accounts: a,
        investments: inv,
        loans: l,
        creditCards: cc,
        currency: c,
      ),
      'investments': () => const InvestmentsScreen(currency: c),
      'cards': () =>
          CreditCardsScreen(cards: cc, currency: c, onChanged: () {}),
      'add card': () => const AddCreditCardScreen(currency: c),
      if (full)
        'edit card': () => EditCreditCardScreen(card: cc[0], currency: c),
      'loans': () => LoansScreen(loans: l, currency: c, onChanged: () {}),
      'add loan': () => const AddLoanScreen(currency: c),
      if (full) 'loan report': () => LoanReportScreen(loan: l[0], currency: c),
      if (full) 'edit loan': () => EditLoanScreen(loan: l[0], currency: c),
      'online': () => const OnlineOrdersScreen(currency: c),
      'import': () => const MessageImportScreen(currency: c),
      'methods': () => PaymentMethodsScreen(
        accounts: a,
        creditCards: cc,
        currency: c,
        onChanged: () {},
      ),
      'add method': () => AddPaymentMethodScreen(accounts: a, creditCards: cc),
      if (full)
        'edit method': () => EditPaymentMethodScreen(
          method: pm[0],
          accounts: a,
          creditCards: cc,
        ),
      'categories': () => const CategoriesScreen(currency: c),
      'add category': () => const AddCategoryScreen(currency: c),
      'edit category': () => EditCategoryScreen(category: cat[1], currency: c),
      'upi': () => UpiReportsScreen(transactions: t, currency: c),
      'method report': () => const PaymentMethodReportScreen(currency: c),
      'notifications': () =>
          NotificationSettingsScreen(loans: l, creditCards: cc, currency: c),
      'settings': () => const SettingsScreen(currency: c),
      'backup': () => const BackupScreen(currency: c),
      'repeating': () => const RepeatingScreen(currency: c),
      'repeat': () => AddTransactionScreen(
        categories: cat,
        currency: c,
        repeatOnly: true,
      ),
      'search': () => TransactionSearchScreen(
        transactions: t,
        categories: cat,
        currency: c,
        onChanged: () {},
      ),
      'statement': () => const StatementScreen(accountId: 'a', currency: c),
      if (full)
        'card statement': () =>
            const StatementScreen(accountId: 'card_c', currency: c),
      'security': () => const SecuritySettingsScreen(),
      'set pin': () => const SetPinScreen(),
      'lock': () => AppLockScreen(onAuthenticated: () {}),
    };
    for (final (scale, mode) in [
      (1.0, Brightness.light),
      (1.4, Brightness.dark),
    ]) {
      for (final MapEntry(key: name, value: page) in pages.entries) {
        testWidgets('$name ${full ? 'full' : 'empty'} x$scale', (tester) async {
          SharedPreferences.setMockInitialValues(
            name == 'dashboard' ? everySection : {},
          );
          DataManager.setFirebaseMode(false);
          await DataManager.saveTransactions(t);
          await DataManager.saveCategories(cat);
          await DataManager.saveAccounts(a);
          await DataManager.saveCreditCards(cc);
          await DataManager.saveLoans(l);
          await DataManager.savePaymentMethods(pm);
          for (final i in inv) {
            await DataManager.saveInvestment(i);
          }
          await Repeats.load();
          for (final (i, x) in t.take(6).indexed) {
            await Repeats.save(
              Repeat(
                id: '$i',
                template: x,
                every: RepeatEvery.values[i % 4],
                start: now.add(Duration(days: i - 1)),
                auto: i > 1,
                paused: i == 5,
              ),
            );
          }
          tester.view.physicalSize = const Size(360, 740);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final errors = <String>[];
          final old = FlutterError.onError;
          FlutterError.onError = (d) {
            final text = '$d';
            final at = RegExp(
              r'lib/[\w/]+\.dart:\d+|package:spendwise/[\w/]+\.dart:\d+',
            ).firstMatch(text)?.group(0);
            final m = '${d.exceptionAsString().split('\n').first} @ $at';
            if (!errors.contains(m)) errors.add(m);
          };
          addTearDown(() => FlutterError.onError = old);
          await tester.pumpWidget(
            MaterialApp(
              theme: buildAppTheme(mode),
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(
                  ctx,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: page(),
            ),
          );
          for (var i = 0; i < 12; i++) {
            await tester.pump(const Duration(milliseconds: 200));
          }
          if (name == 'search') {
            await tester.enterText(find.byType(TextField), 'e');
            await tester.pump(const Duration(milliseconds: 200));
          } else if (find.byType(AppBar).evaluate().isNotEmpty) {
            expect(find.byType(LogoTitle), findsOneWidget);
          }
          // Scroll through everything.
          for (var i = 0; i < 14; i++) {
            final s = find.byWidgetPredicate(
              (w) =>
                  w is Scrollable &&
                  axisDirectionToAxis(w.axisDirection) == Axis.vertical,
            );
            if (s.evaluate().isEmpty) break;
            await tester.drag(
              s.first,
              const Offset(0, -500),
              warnIfMissed: false,
            );
            await tester.pump(const Duration(milliseconds: 300));
          }
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 1));
          FlutterError.onError = old;
          expect(errors, isEmpty);
        });
      }
    }
  }
}
