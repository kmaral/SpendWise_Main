import 'dart:io';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/investments/investments_screen.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/utils/deposit_math.dart';
import 'package:spendwise/widgets/bank_field.dart';

Deposit deposit({
  bool recurring = false,
  double amount = 100000,
  Compounding compounding = Compounding.quarterly,
  DateTime? start,
  DateTime? maturity,
}) => Deposit(
  amount: amount,
  recurring: recurring,
  rate: 7,
  compounding: compounding,
  start: start ?? DateTime(2025, 1, 31),
  maturity: maturity ?? DateTime(2030, 1, 31),
);

Investment investment(String type) => Investment(
  id: type,
  name: 'My $type',
  type: type,
  investedAmount: 100000,
  currentValue: 1,
  startDate: DateTime(2025, 1, 31),
  maturityDate: DateTime(2030, 1, 31),
  sipAmount: type == 'rd' ? 5000 : null,
  interestRate: 7,
);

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

  test('an FD grows by how often interest is added', () {
    double matures(Compounding c) => deposit(compounding: c).maturityValue;
    expect(matures(Compounding.monthly), closeTo(141762.53, 0.01));
    expect(matures(Compounding.quarterly), closeTo(141477.82, 0.01));
    expect(matures(Compounding.yearly), closeTo(140255.17, 0.01));
  });

  test('days short of a full period earn simple interest', () {
    final d = deposit(maturity: DateTime(2025, 5, 10));
    // One quarter to 30 April, then ten days.
    expect(
      d.maturityValue,
      closeTo(100000 * 1.0175 * (1 + 0.07 * 10 / 365), 0.01),
    );
    expect(d.valueOn(DateTime(2025, 1, 31)), 100000);
    expect(d.valueOn(DateTime(2024)), 0);
    // Nothing more once it has matured.
    expect(d.valueOn(DateTime(2040)), d.maturityValue);
  });

  test("an RD matches the banks' formula", () {
    final d = deposit(
      recurring: true,
      amount: 5000,
      start: DateTime(2025, 1, 5),
      maturity: DateTime(2027, 1, 5),
    );
    const i = 0.07 / 4;
    final bank = 5000 * (pow(1 + i, 8) - 1) / (1 - pow(1 + i, -1 / 3));
    expect(d.maturityValue, closeTo(bank, 0.01));
    expect((d.payments, d.totalInvested), (24, 120000));
    // Paid in on the 5th: three by 5 March, still three the day before April's.
    expect(d.investedOn(DateTime(2025, 3, 5)), 15000);
    expect(d.investedOn(DateTime(2025, 4, 4)), 15000);
    expect(d.investedOn(DateTime(2030)), 120000);
  });

  test('the growth rows add up to the maturity amount', () {
    for (final recurring in [false, true]) {
      for (final (c, count) in [
        (Compounding.monthly, 60),
        (Compounding.quarterly, 20),
        (Compounding.yearly, 5),
      ]) {
        final d = deposit(recurring: recurring, compounding: c);
        final rows = d.rows;
        expect(rows.length, count);
        expect(rows.last.value, closeTo(d.maturityValue, 0.001));
        expect(rows.last.invested, d.totalInvested);
        expect(
          rows.fold(0.0, (s, r) => s + r.interest),
          closeTo(d.totalInterest, 0.001),
        );
        expect(rows.every((r) => r.interest > 0), isTrue);
      }
    }
  });

  test('saved deposits are worth what they are today', () {
    for (final type in ['fd', 'rd']) {
      final loaded = Investment.fromJson(investment(type).toJson());
      final d = loaded.deposit!;
      expect(loaded.currentValue, d.valueOn(DateTime.now()));
      expect(loaded.investedAmount, d.investedOn(DateTime.now()));
    }
    // Without a rate the amounts stay as they were typed.
    final byHand = Investment.fromJson(
      investment('fd').toJson()
        ..remove('interestRate')
        ..remove('compounding'),
    );
    expect((byHand.currentValue, byHand.deposit), (1, null));
    final stock = Investment.fromJson(investment('stocks').toJson());
    expect((stock.currentValue, stock.deposit), (1, null));
  });

  Future<void> openForm(WidgetTester tester, String type) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 1600);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: const InvestmentsScreen(currency: '₹'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, type));
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  String text(WidgetTester tester, String label) =>
      tester.widget<TextFormField>(field(label)).controller!.text;
  String money(double v) =>
      '₹${NumberFormat('#,##,##0', 'en_US').format(v)}';

  Future<void> pickMaturity(WidgetTester tester) async {
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets('an FD works itself out as the form is filled in', (
    tester,
  ) async {
    await openForm(tester, 'Fixed Deposit');
    await tester.enterText(field('Name *'), 'SBI FD');
    await tester.enterText(field('Invested Amount *'), '100000');
    await tester.enterText(field('Interest Rate (% a year)'), '7');
    await tester.pumpAndSettle();
    expect(find.text('Maturity amount'), findsNothing);
    await pickMaturity(tester);

    final today = DateTime.now();
    Deposit now(Compounding c) => deposit(
      compounding: c,
      start: today,
      maturity: today.add(const Duration(days: 365)),
    );
    expect(text(tester, 'Current Value *'), '100000');
    expect(
      find.text(money(now(Compounding.quarterly).maturityValue)),
      findsOneWidget,
    );
    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();
    expect(
      find.text(money(now(Compounding.monthly).maturityValue)),
      findsOneWidget,
    );
    await tester.tap(find.text('Monthly growth'));
    await tester.pumpAndSettle();
    expect(find.text('Value'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = (await DataManager.getInvestments()).single;
    expect((saved.interestRate, saved.compounding), (7, Compounding.monthly));
  });

  testWidgets('each kind asks who it is held with', (tester) async {
    await openForm(tester, 'Mutual Fund');
    // Funds have a broker besides their fund house.
    for (final fund in ['Mutual Fund', 'SIP']) {
      await tester.tap(find.widgetWithText(ChoiceChip, fund));
      await tester.pumpAndSettle();
      expect(field('Broker'), findsOneWidget);
      expect(field('Fund / AMC Name'), findsOneWidget);
    }
    for (final (type, label) in [
      ('Crypto', 'Exchange'),
      ('Bonds', 'Issuer'),
      ('Other', 'Company / Institution'),
    ]) {
      await tester.tap(find.widgetWithText(ChoiceChip, type));
      await tester.pumpAndSettle();
      expect(field(label), findsOneWidget);
      expect(find.byType(BankField), findsNothing);
    }
    // Brokers have a list of their own.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Stocks'));
    await tester.pumpAndSettle();
    await tester.tap(field('Broker'));
    await tester.pumpAndSettle();
    expect(find.text('Choose a broker'), findsWidgets);
    expect(find.text('Zerodha'), findsOneWidget);
    expect(find.text('State Bank of India'), findsNothing);
    await tester.tap(find.text('Groww'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Groww'), findsOneWidget);

    for (final type in [
      'Fixed Deposit',
      'Recurring Deposit',
      'PPF',
      'NPS',
      'Silver',
      'Gold',
    ]) {
      await tester.tap(find.widgetWithText(ChoiceChip, type));
      await tester.pumpAndSettle();
      expect(find.byType(BankField), findsOneWidget);
    }

    await tester.tap(find.byType(BankField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bank of Baroda'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Name *'), 'Coins');
    await tester.enterText(field('Invested Amount *'), '100');
    await tester.enterText(field('Current Value *'), '120');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      (await DataManager.getInvestments()).single.heldWith,
      'Bank of Baroda',
    );
    // And it shows on the card.
    expect(find.textContaining('Bank of Baroda'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an RD counts its own payments', (tester) async {
    await openForm(tester, 'Recurring Deposit');
    await tester.enterText(field('Name *'), 'RD');
    await tester.enterText(field('Monthly Deposit'), '5000');
    await tester.enterText(field('Interest Rate (% a year)'), '7');
    await pickMaturity(tester);
    expect(text(tester, 'Invested So Far *'), '5000');
    expect(find.text('You put in (12 months)'), findsOneWidget);
    expect(find.text('₹60,000'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final saved = (await DataManager.getInvestments()).single;
    expect((saved.sipAmount, saved.investedAmount), (5000, 5000));
  });
}
