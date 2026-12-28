import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/investments/investments_screen.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/utils/deposit_math.dart';

Deposit deposit(
  double amount, {
  bool recurring = false,
  DateTime? start,
  List<AddedAmount> added = const [],
}) => Deposit(
  amount: amount,
  recurring: recurring,
  rate: 7,
  compounding: Compounding.quarterly,
  start: start ?? DateTime(2025, 1, 15),
  maturity: DateTime(2028, 1, 15),
  added: added,
);

AddedAmount extra(double amount, DateTime date, [double? units]) =>
    (date: date, amount: amount, units: units);

void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final aYearAgo = DateTime(now.year - 1, now.month, 1);
  final inTwoYears = DateTime(now.year + 2, now.month, 1);

  Investment holding(String type) => Investment(
    id: type,
    name: 'My $type',
    type: type,
    investedAmount: 100000,
    currentValue: 120000,
    startDate: aYearAgo,
    maturityDate: type == 'fd' || type == 'rd' ? inTwoYears : null,
    interestRate: type == 'fd' || type == 'rd' ? 7 : null,
    sipAmount: type == 'rd' ? 5000 : null,
    units: type == 'stocks' ? 100 : null,
    avgBuyPrice: type == 'stocks' ? 1000 : null,
  );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
  });

  test('extra money in an FD grows like a deposit of its own', () {
    final on = DateTime(2025, 9, 3);
    final alone = deposit(100000), top = deposit(20000, start: on);
    final both = deposit(100000, added: [extra(20000, on)]);
    for (final day in [on, DateTime(2026, 5, 20), DateTime(2028, 1, 15)]) {
      expect(
        both.valueOn(day),
        closeTo(alone.valueOn(day) + top.valueOn(day), 0.001),
      );
    }
    expect(both.valueOn(DateTime(2025, 9, 2)), alone.valueOn(DateTime(2025, 9, 2)));
    expect(both.investedOn(DateTime(2025, 9, 2)), 100000);
    expect(both.investedOn(on), 120000);
    expect(both.totalInvested, 120000);
  });

  test('the growth rows still add up with extra amounts', () {
    for (final recurring in [false, true]) {
      final d = deposit(
        5000,
        recurring: recurring,
        added: [
          extra(700, DateTime(2025, 2, 2)),
          // On the day of a row, on the last day, and outside the term.
          extra(800, DateTime(2025, 4, 15)),
          extra(900, DateTime(2028, 1, 15)),
          extra(50, DateTime(2024)),
          extra(60, DateTime(2030)),
        ],
      );
      final rows = d.rows;
      expect(rows.last.invested, d.totalInvested);
      expect(rows.last.value, closeTo(d.maturityValue, 0.001));
      expect(
        rows.fold(0.0, (s, r) => s + r.interest),
        closeTo(d.totalInterest, 0.001),
      );
      expect(rows.every((r) => r.interest > 0), isTrue);
    }
  });

  test('adding and removing are saved, and undo each other', () {
    for (final type in ['fd', 'rd', 'stocks', 'gold', 'ppf', 'mutual_fund']) {
      final before = Investment.fromJson(holding(type).toJson());
      final more = extra(5000, today, type == 'stocks' ? 10 : null);
      final after = Investment.fromJson(before.adding(more).toJson());
      expect(after.added, [more], reason: type);
      expect(after.investedAmount, before.investedAmount + 5000, reason: type);
      expect(
        after.currentValue,
        closeTo(before.currentValue + 5000, 0.001),
        reason: type,
      );
      if (type == 'stocks') {
        expect(after.units, 110);
        expect(after.avgBuyPrice, closeTo(105000 / 110, 0.00001));
      }
      final undone = after.removing(more);
      expect(undone.added, isEmpty);
      expect(undone.investedAmount, before.investedAmount);
      expect(undone.currentValue, closeTo(before.currentValue, 0.001));
      expect(undone.units, before.units);
      if (type == 'stocks') expect(undone.avgBuyPrice, closeTo(1000, 0.001));
    }
  });

  test('investments saved before extra amounts still load', () {
    final old = Investment.fromJson(holding('fd').toJson()..remove('added'));
    expect(old.added, isEmpty);
    expect(old.deposit!.amount, 100000);
  });

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> open(WidgetTester tester, Investment investment) async {
    await DataManager.saveInvestment(investment);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 2200);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: const InvestmentsScreen(currency: '₹'),
      ),
    );
    await tester.pumpAndSettle();
  }

  final addButton = find.ancestor(
    of: find.text('Add'),
    matching: find.bySubtype<FilledButton>(),
  );
  Finder field(String label) => find.widgetWithText(TextFormField, label);
  String text(WidgetTester tester, String label) =>
      tester.widget<TextFormField>(field(label)).controller!.text;
  Future<Investment> saved() async =>
      (await DataManager.getInvestments()).single;

  testWidgets('adding to a stock from its menu', (tester) async {
    await open(tester, holding('stocks'));
    await tap(tester, find.text('My stocks'));
    await tap(tester, find.text('Add Amount'));
    // Nothing is saved without an amount.
    await tap(tester, addButton);
    expect(find.text('Required'), findsWidgets);

    await tester.enterText(field('Extra Amount *'), '15000');
    await tester.pumpAndSettle();
    expect(text(tester, 'Current Value After This *'), '135000');
    await tester.enterText(field('Quantity / Units Bought'), '10');
    await tester.enterText(field('Current Value After This *'), '165000');
    // Typed by hand, it stays.
    await tester.enterText(field('Extra Amount *'), '16000');
    await tester.pumpAndSettle();
    expect(text(tester, 'Current Value After This *'), '165000');
    expect(find.textContaining('₹1,16,000'), findsOneWidget);
    await tap(tester, addButton);

    final after = await saved();
    expect(
      (after.investedAmount, after.currentValue, after.units),
      (116000, 165000, 110),
    );
    expect(after.avgBuyPrice, closeTo(116000 / 110, 0.00001));
    expect(after.added.single.date, today);
    await tap(tester, find.text('My stocks'));
    expect(find.text('Added later'), findsOneWidget);
    expect(find.text('+₹16,000'), findsOneWidget);
  });

  testWidgets('an FD takes extra amounts on its own page', (tester) async {
    await open(tester, holding('fd'));
    final before = await saved();
    await tap(tester, find.text('My fd'));
    await tap(tester, find.text('Edit'));
    await tap(tester, find.text('Add Extra Amount'));
    // It works itself out, so there is no value to ask for.
    expect(field('Current Value After This *'), findsNothing);
    await tester.enterText(field('Extra Amount *'), '25000');
    await tester.pumpAndSettle();
    expect(find.text('Maturity amount'), findsWidgets);
    await tap(tester, addButton);

    expect(text(tester, 'Invested Amount *'), '125000');
    expect(find.text('With ₹25,000 added later'), findsOneWidget);
    expect(find.text('Of which added later'), findsOneWidget);
    // Not below what was added.
    await tester.enterText(field('Invested Amount *'), '20000');
    await tap(tester, find.text('Save'));
    expect(find.text('Less than was added later'), findsOneWidget);
    await tester.enterText(field('Invested Amount *'), '125000');
    await tap(tester, find.text('Save'));

    var after = await saved();
    expect(after.investedAmount, 125000);
    expect(after.deposit!.amount, 100000);
    expect(after.currentValue, closeTo(before.currentValue + 25000, 0.01));
    expect(
      after.deposit!.maturityValue,
      greaterThan(before.deposit!.maturityValue + 25000),
    );

    await tap(tester, find.text('My fd'));
    await tap(tester, find.text('Edit'));
    await tap(tester, find.byTooltip('Remove this amount'));
    expect(text(tester, 'Invested Amount *'), '100000');
    await tap(tester, find.text('Save'));
    after = await saved();
    expect((after.investedAmount, after.added.length), (100000, 0));
    expect(
      after.deposit!.maturityValue,
      closeTo(before.deposit!.maturityValue, 0.01),
    );
  });

  testWidgets('an RD counts extra amounts with its payments', (tester) async {
    await open(tester, holding('rd'));
    final before = await saved();
    await tap(tester, find.text('My rd'));
    expect(find.text('Buy again'), findsNothing);
    await tap(tester, find.text('Add Amount'));
    await tester.enterText(field('Extra Amount *'), '3000');
    await tester.pumpAndSettle();
    await tap(tester, addButton);
    final after = await saved();
    expect(after.investedAmount, before.investedAmount + 3000);
    expect(after.currentValue, closeTo(before.currentValue + 3000, 0.01));
  });
}
