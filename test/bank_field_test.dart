import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/data/indian_banks.dart';
import 'package:spendwise/data/stock_brokers.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/accounts/accounts_screens.dart';
import 'package:spendwise/screens/cards/cards_screens.dart';
import 'package:spendwise/screens/loans/loans_screens.dart';
import 'package:spendwise/screens/payment_methods/payment_methods_screens.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/widgets/bank_field.dart';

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

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
  });

  test('the list has every kind of bank, each bank once', () {
    final all = [for (final banks in indianBanks.values) ...banks];
    expect(all.length, greaterThan(1200));
    expect({for (final b in all) b.toLowerCase()}.length, all.length);
    expect(all.where((b) => b.trim() != b || b.isEmpty), isEmpty);
    expect(indianBanks['Public sector banks']!.length, 12);
    expect(indianBanks['Regional rural banks']!.length, 28);
  });

  test('search takes part of a name or its initials', () {
    String first(String query) => searchBanks(query).values.first.first;
    expect(first('sbi'), 'State Bank of India');
    expect(first('PNB'), 'Punjab National Bank');
    expect(first('bob'), 'Bank of Baroda');
    expect(first('hdfc'), 'HDFC Bank');
    expect(first('saraswat cooperative'), 'Saraswat Co-operative Bank');
    expect(first('jammu and kashmir'), 'Jammu & Kashmir Bank');
    expect(searchBanks('  '), indianBanks);
    expect(searchBanks('zzzz'), isEmpty);
  });

  test('brokers are listed once each, and found by the name of the app', () {
    final all = [for (final names in stockBrokers.values) ...names];
    expect(stockBrokers['Biggest brokers']!.length, 50);
    expect(all.length, greaterThan(1200));
    expect({for (final b in all) b.toLowerCase()}.length, all.length);
    expect(all.where((b) => b.trim() != b || b.length < 3), isEmpty);
    for (final (query, name) in [
      ('grow', 'Groww'),
      ('zerodha', 'Zerodha'),
      ('dhan', 'Dhan'),
      ('mstock', 'm.Stock (Mirae Asset)'),
      ('shoonya', 'Shoonya (Finvasia)'),
      ('tradejini', 'Tradejini Financial Services'),
    ]) {
      expect(searchNames(stockBrokers, query).values.first.first, name);
    }
  });

  Future<void> show(WidgetTester tester, Widget page, {double scale = 1}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildAppTheme(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.ensureVisible(find.byType(BankField));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BankField));
    await tester.pumpAndSettle();
  }

  testWidgets('every form with a bank offers the list', (tester) async {
    final account = Account(id: 'a', name: 'A', type: 'bank', balance: 1);
    final card = CreditCard(
      id: 'c',
      name: 'C',
      creditLimit: 1,
      outstandingAmount: 0,
      dueDate: DateTime(2027),
    );
    final loan = Loan(
      id: 'l',
      name: 'L',
      principalAmount: 1000,
      totalPaid: 0,
      remainingAmount: 1000,
      emiAmount: 100,
      tenureMonths: 12,
      status: 'active',
      startDate: DateTime(2026),
      endDate: DateTime(2027),
      nextDueDate: DateTime(2026, 2),
    );
    final method = PaymentMethod(id: 'm', name: 'M', type: 'upi');
    for (final page in <Widget>[
      const AddAccountScreen(currency: '₹', creditCards: []),
      EditAccountScreen(account: account, currency: '₹', creditCards: const []),
      const AddCreditCardScreen(currency: '₹'),
      EditCreditCardScreen(card: card, currency: '₹'),
      const AddLoanScreen(currency: '₹'),
      EditLoanScreen(loan: loan, currency: '₹'),
      const AddPaymentMethodScreen(accounts: [], creditCards: []),
      EditPaymentMethodScreen(
        method: method,
        accounts: const [],
        creditCards: const [],
      ),
    ]) {
      await show(tester, page, scale: 1.4);
      if (page is AddAccountScreen) {
        // It starts as cash, which has no bank.
        await tester.tap(find.text('Cash').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bank Account').last);
        await tester.pumpAndSettle();
      }
      await open(tester);
      expect(find.text('State Bank of India'), findsOneWidget);
      await tester.tap(find.text('State Bank of India'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(TextFormField, 'State Bank of India'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a name that is not listed can be typed', (tester) async {
    await show(tester, const AddLoanScreen(currency: '₹'));
    await open(tester);
    final search = find.widgetWithText(
      TextField,
      'Search, or type another name',
    );
    await tester.enterText(search, 'hdfc bank');
    await tester.pumpAndSettle();
    expect(find.text('Use "hdfc bank"'), findsNothing);
    await tester.enterText(search, 'Bajaj Finance');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use "Bajaj Finance"'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Bajaj Finance'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear bank'));
    await tester.pumpAndSettle();
    expect(find.text('Bajaj Finance'), findsNothing);
    // Closing without choosing changes nothing.
    await open(tester);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear bank'), findsNothing);
  });
}
