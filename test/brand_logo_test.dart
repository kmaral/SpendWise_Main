import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/brands.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/data/indian_banks.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/accounts/accounts_screens.dart';
import 'package:spendwise/screens/cards/cards_screens.dart';
import 'package:spendwise/screens/main_screen.dart';
import 'package:spendwise/screens/payment_methods/payment_methods_screens.dart';
import 'package:spendwise/screens/reports/payment_method_report_screen.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/utils/online_orders.dart';
import 'package:spendwise/widgets/brand_logo.dart';
import 'package:spendwise/widgets/online_store.dart';

void main() {
  PaymentMethod upi(String name, {String? id, String? bank}) => PaymentMethod(
    id: name,
    name: name,
    type: 'upi',
    upiId: id,
    bankName: bank,
  );

  group('whose logo', () {
    test('every brand has its picture, and no picture is unused', () {
      final files = {
        for (final f in Directory('assets/brands').listSync())
          if (f.path.endsWith('.png'))
            f.uri.pathSegments.last.replaceAll('.png', ''),
      };
      expect(files, {
        ...brandNames.keys,
        ...storeLogos.values,
        ...serviceLogos.values,
      });
      expect(brandNames.keys, containsAll(ifscBanks.values));
      expect(brandNames.keys, containsAll(paymentApps));
      expect(
        storeLogos.keys.toSet(),
        OnlineStores.builtIn.map((s) => s.name).toSet(),
      );
    });

    test('names are told apart', () {
      for (final (name, brand) in [
        ('BHIM', 'bhim'),
        ('BHIM UPI', 'bhim'),
        ('GPay', 'google_pay'),
        ('Google Pay - HDFC', 'google_pay'),
        ('phone pe', 'phonepe'),
        ('SBI', 'state_bank_of_india'),
        ('My sbi savings', 'state_bank_of_india'),
        ('South Indian Bank', 'south_indian_bank'),
        ('Indian Bank', 'indian_bank'),
        ('Union Bank of India', 'union_bank'),
        ('City Union Bank', 'city_union_bank'),
        ('Jammu & Kashmir Bank', 'jk_bank'),
        ('Jammu and Kashmir Grameen Bank', null),
        ('Punjab State Co-operative Bank', null),
        ('Tumkur District Central Bank', null),
        ('Jan Dhan account', null),
        ('Dhan', 'dhan'),
        ('Paytm Money', 'paytm_money'),
        ('Motilal Oswal', 'motilal_oswal'),
        ('YES Securities', 'yes_bank'),
        ('Credit', null),
        ('Cash', null),
        ('', null),
        (null, null),
      ]) {
        expect(Brands.named(name), brand, reason: name);
      }
    });

    test('the big banks of the list all have one', () {
      for (final kind in [
        'Public sector banks',
        'Private sector banks',
        'Payments banks',
        'Foreign banks',
      ]) {
        final without = indianBanks[kind]!.where(
          (n) => Brands.named(n) == null,
        );
        if (kind == 'Foreign banks') {
          expect(Brands.named('HSBC'), 'hsbc');
        } else {
          expect(without, isEmpty, reason: kind);
        }
      }
    });

    test('a UPI app goes by its name, then its ID, then its bank', () {
      expect(Brands.ofMethod(upi('BHIM', id: 'me@ybl')), 'bhim');
      expect(Brands.ofMethod(upi('Mine', id: 'me@okaxis')), 'google_pay');
      expect(Brands.ofMethod(upi('Mine', id: 'me@YBL')), 'phonepe');
      expect(
        Brands.ofMethod(upi('Mine', id: 'me@x', bank: 'Axis Bank')),
        'axis_bank',
      );
      expect(Brands.ofMethod(upi('Mine')), isNull);
      expect(
        Brands.ofMethod(
          upi('Mine')..linkedAccountId = 'a',
          accounts: [Account(id: 'a', name: 'SBI', type: 'bank', balance: 0)],
        ),
        'state_bank_of_india',
      );
    });
  });

  test('an account without a bank name goes by its IFSC code', () {
    Account account(String? ifsc) => Account(
      id: 'a',
      name: 'Mine',
      type: 'bank',
      balance: 0,
      ifscCode: ifsc,
    );
    expect(Brands.ofAccount(account('hdfc0001234')), 'hdfc_bank');
    expect(Brands.ofAccount(account('ZZZZ0001234')), isNull);
    expect(Brands.ofAccount(account(null)), isNull);
  });

  testWidgets('the report counts cards used without a payment method', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    Transaction paid(String id, double amount, {String? by, String? from}) =>
        Transaction(
          id: id,
          description: id,
          amount: amount,
          category: 'Food',
          type: 'expense',
          date: DateTime.now(),
          paymentMethodId: by,
          accountId: from,
        );
    await DataManager.saveCreditCards([
      CreditCard(
        id: 'c',
        name: 'Regalia',
        bank: 'HDFC Bank',
        creditLimit: 9000,
        dueDate: DateTime.now(),
      ),
    ]);
    await DataManager.savePaymentMethods([upi('BHIM')]);
    await DataManager.saveTransactions([
      paid('Tea', 10, by: 'BHIM', from: 'card_c'),
      paid('Shoes', 700, from: 'card_c'),
      paid('Rent', 5000, from: 'a'),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: const PaymentMethodReportScreen(currency: '₹'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('₹710.00'), findsOneWidget);
    // The kind, and the one app or card of that kind.
    expect(find.text('₹10.00'), findsNWidgets(2));
    expect(find.text('₹700.00'), findsNWidgets(2));
    await tester.tap(find.text('Regalia'));
    await tester.pumpAndSettle();
    expect(find.text('Shoes'), findsOneWidget);
    expect(find.text('Tea'), findsNothing);
  });

  group('online order in a transaction', () {
    final categories = [
      for (final name in ['Travel', 'Food', 'Shopping'])
        Category(id: name, name: name, icon: 'Category', color: '#607D8B'),
    ];

    Future<void> open(WidgetTester tester, Widget page) async {
      SharedPreferences.setMockInitialValues({});
      DataManager.setFirebaseMode(false);
      await DataManager.saveAccounts([
        Account(id: 'a', name: 'Bank', type: 'bank', balance: 500),
      ]);
      await DataManager.saveCategories(categories);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 2000);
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

    Finder field(String label) => find.widgetWithText(TextFormField, label);
    String title(WidgetTester tester) =>
        tester.widget<TextFormField>(field('Title')).controller!.text;

    testWidgets('asks for the store and fills in title and category', (
      tester,
    ) async {
      await open(
        tester,
        AddTransactionScreen(categories: categories, currency: '₹'),
      );
      await tap(tester, find.text('Online order'));
      await tap(tester, find.widgetWithText(InputChip, 'Swiggy'));
      expect(title(tester), 'Swiggy');
      expect(find.text('Food'), findsWidgets);

      // Another store, now with something typed after the first one.
      await tester.enterText(field('Title'), 'Swiggy - Shoes');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Online order · tap to change'));
      await tap(tester, find.widgetWithText(InputChip, 'Amazon'));
      expect(title(tester), 'Amazon - Shoes');
      await tester.enterText(field('Amount'), '250');
      await tap(tester, find.text('Add Transaction').last);
      final saved = (await DataManager.getTransactions()).single;
      expect((saved.title, saved.category), ('Amazon - Shoes', 'Shopping'));
      expect(OnlineStores.of(saved)?.name, 'Amazon');
    });

    testWidgets('leaves a chosen category alone, and can be undone', (
      tester,
    ) async {
      await open(
        tester,
        AddTransactionScreen(categories: categories, currency: '₹'),
      );
      await tap(tester, find.text('Travel').first);
      await tap(tester, find.text('Shopping').last);
      await tester.enterText(field('Title'), 'Dinner');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Online order'));
      await tap(tester, find.widgetWithText(InputChip, 'Zomato'));
      expect(title(tester), 'Zomato - Dinner');
      expect(find.text('Shopping'), findsWidgets);
      expect(find.text('Food'), findsNothing);
      await tap(tester, find.byTooltip('Not an online order'));
      expect(title(tester), 'Dinner');
      expect(find.text('Online order'), findsOneWidget);
    });

    testWidgets('is recognised in a transaction added before', (tester) async {
      final old = Transaction(
        id: 'o',
        description: 'FLIPKART INTERNET',
        amount: 90,
        category: 'Shopping',
        type: 'expense',
        date: DateTime.now(),
      );
      await open(
        tester,
        EditTransactionScreen(
          transaction: old,
          categories: categories,
          currency: '₹',
        ),
      );
      expect(find.text('Online order · tap to change'), findsOneWidget);

      await open(
        tester,
        Scaffold(
          body: TransactionsListScreen(
            transactions: [old],
            categories: categories,
            currency: '₹',
            onChanged: () {},
          ),
        ),
      );
      expect(
        tester
            .widget<BrandLogo>(
              find.descendant(
                of: find.byType(TransactionLogo),
                matching: find.byType(BrandLogo),
              ),
            )
            .brand,
        'flipkart',
      );
    });
  });

  testWidgets('the dashboard and transactions have one Add button', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: MainScreen(currency: '₹', onSettingsChanged: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add transaction'), findsOneWidget);
    await tester.tap(find.byTooltip('Add transaction'));
    await tester.pumpAndSettle();
    expect(find.byType(AddTransactionScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transactions'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Add transaction'), findsOneWidget);
  });

  group('payment methods page', () {
    final accounts = [
      Account(
        id: 'a',
        name: 'Salary',
        type: 'bank',
        balance: 500,
        bankName: 'HDFC Bank',
        accountNumber: '1234 5678',
      ),
      Account(id: 'b', name: 'Village', type: 'bank', balance: 60),
    ];
    final cards = [
      CreditCard(
        id: 'c',
        name: 'Millennia',
        bank: 'HDFC Bank',
        cardNumber: '4111 1111 1111 9876',
        creditLimit: 9000,
        outstandingAmount: 1000,
        dueDate: DateTime.now(),
      ),
    ];

    Future<void> open(WidgetTester tester, List<PaymentMethod> methods) async {
      SharedPreferences.setMockInitialValues({});
      DataManager.setFirebaseMode(false);
      await DataManager.saveAccounts(accounts);
      await DataManager.saveCreditCards(cards);
      await DataManager.savePaymentMethods(methods);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 1800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: PaymentMethodsScreen(
            accounts: accounts,
            creditCards: cards,
            currency: '₹',
            onChanged: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, Finder what) async {
      await tester.tap(what);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('lists every account and credit card, used or not', (
      tester,
    ) async {
      await open(tester, [
        upi('BHIM', id: 'me@upi')..linkedAccountId = 'a',
        PaymentMethod(
          id: 'd',
          name: 'Debit one',
          type: 'debit_card',
          last4Digits: '4321',
          linkedAccountId: 'a',
        ),
        PaymentMethod(id: 'w', name: 'Wallet', type: 'cash'),
      ]);
      for (final text in [
        'UPI apps (1)',
        'Credit cards (1)',
        'Accounts (2)',
        'Other cards and cash (1)',
        'Pays from Salary',
        'HDFC Bank · •••• 5678',
        'Village',
        'Wallet',
        // With its account only.
        'Debit one',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.textContaining('HDFC Bank · •••• 9876 · Due'), findsOne);

      await tap(tester, find.text('Debit one'));
      expect(find.byType(EditPaymentMethodScreen), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      await tap(tester, find.text('Village'));
      await tap(tester, find.text('Edit'));
      expect(find.byType(EditAccountScreen), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      await tap(tester, find.text('Millennia'));
      expect(find.text('₹8,000.00'), findsWidgets);
      await tap(tester, find.text('Edit'));
      expect(find.byType(EditCreditCardScreen), findsOneWidget);
    });

    testWidgets('a card becomes a payment method, filled in', (tester) async {
      await open(tester, []);
      // The card, then the two accounts.
      expect(find.text('Add a way to pay'), findsNWidgets(3));
      await tap(tester, find.text('Add a way to pay').first);
      await tap(tester, find.text('Add Payment Method').last);
      final saved = (await DataManager.getPaymentMethods()).single;
      expect(
        (
          saved.name,
          saved.type,
          saved.bankName,
          saved.last4Digits,
          saved.linkedCreditCardId,
        ),
        ('Millennia', 'credit_card', 'HDFC Bank', '9876', 'c'),
      );
      expect(find.text('Add a way to pay'), findsNWidgets(2));
      // The card itself, and its new payment method.
      expect(find.text('Millennia'), findsNWidgets(2));
    });
  });
}
