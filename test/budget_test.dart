import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/budget/budget_screen.dart';
import 'package:spendwise/screens/categories/categories_screens.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/utils/budget.dart';
import 'package:spendwise/utils/period.dart';

Category category(
  String name, {
  double? budget,
  bool yearly = false,
  String type = 'expense',
}) => Category(
  id: name,
  name: name,
  icon: 'Category',
  color: '#607D8B',
  type: type,
  budgetLimit: budget,
  budgetYearly: yearly,
);

Transaction paid(String category, double amount, DateTime date) => Transaction(
  id: '$category$amount$date',
  description: category,
  amount: amount,
  category: category,
  type: 'expense',
  date: date,
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await BudgetPlans.load();
  });
  tearDown(() async {
    SharedPreferences.setMockInitialValues({});
    await BudgetPlans.load();
  });

  Period month(int m, [int y = 2026]) =>
      Period(PeriodUnit.month, DateTime(y, m));
  Period year(int y) => Period(PeriodUnit.year, DateTime(y));
  BudgetPlan plan(int m, double amount, {bool yearly = false, int y = 2026}) =>
      BudgetPlan(from: DateTime(y, m), amount: amount, yearly: yearly);

  group('plans', () {
    test(
      'count from their month on, and for the months before the first',
      () async {
        expect(BudgetPlans.limit(month(5)), isNull);
        await BudgetPlans.put(plan(5, 1000));
        await BudgetPlans.put(plan(8, 2000));
        // As after starting the app again.
        await BudgetPlans.load();
        for (final (m, amount) in [
          (1, 1000),
          (5, 1000),
          (7, 1000),
          (8, 2000),
        ]) {
          expect(BudgetPlans.limit(month(m)), amount, reason: '$m');
        }
        expect(BudgetPlans.limit(month(1, 2028)), 2000);
        expect(BudgetPlans.limit(year(2026)), 7 * 1000 + 5 * 2000);
        expect(BudgetPlans.limit(month(8), BudgetSection.needs), 600);
        // Setting an earlier month again replaces what came after it.
        await BudgetPlans.put(plan(6, 500));
        expect(BudgetPlans.limit(month(9)), 500);
        expect(BudgetPlans.limit(month(5)), 1000);
      },
    );

    test('for one month only, the others stay as they were', () async {
      await BudgetPlans.put(plan(12, 900), only: true);
      expect(BudgetPlans.limit(month(12)), 900);
      expect(BudgetPlans.limit(month(11)), isNull);
      expect(BudgetPlans.limit(month(1, 2027)), isNull);
      expect(BudgetPlans.coverage(year(2026)), (1, 12));

      await BudgetPlans.put(plan(1, 100));
      await BudgetPlans.put(plan(3, 300));
      await BudgetPlans.put(plan(2, 777), only: true);
      expect(
        [for (var m = 1; m < 5; m++) BudgetPlans.limit(month(m))],
        [100, 777, 300, 300],
      );
      await BudgetPlans.put(plan(3, 5), only: true);
      expect(
        [for (var m = 1; m < 5; m++) BudgetPlans.limit(month(m))],
        [100, 777, 5, 300],
      );
    });

    test('for a year are spread over its months', () async {
      await BudgetPlans.put(plan(1, 100));
      await BudgetPlans.put(plan(1, 12000, yearly: true, y: 2027), only: true);
      expect(BudgetPlans.limit(year(2027)), closeTo(12000, 0.001));
      expect(BudgetPlans.limit(month(4, 2027)), 1000);
      expect(BudgetPlans.limit(month(12)), 100);
      expect(BudgetPlans.limit(month(1, 2028)), 100);
    });
  });

  test('every category starts in the section its name suggests', () {
    for (final (name, section) in [
      ('Food', BudgetSection.needs),
      ('Shopping', BudgetSection.needs),
      ('Something', BudgetSection.needs),
      ('Rent', BudgetSection.required),
      ('Home loan', BudgetSection.required),
      ('Electricity bill', BudgetSection.required),
      ('Mutual fund SIP', BudgetSection.investment),
      ('Gold', BudgetSection.investment),
    ]) {
      expect(BudgetSection.of(category(name)), section, reason: name);
    }
    final moved = category('Food').copyWith(section: 'investment');
    expect(
      BudgetSection.of(Category.fromJson(moved.toJson())),
      BudgetSection.investment,
    );
  });

  test('a yearly budget counts the whole year, also in one month', () {
    final all = [
      paid('LIC', 9000, DateTime(2026, 2, 3)),
      paid('LIC', 1000, DateTime(2026, 8, 3)),
      paid('LIC', 50, DateTime(2025, 8, 3)),
    ];
    final yearly = category('LIC', budget: 1000, yearly: true);
    for (final p in [
      month(5),
      year(2026),
      Period(PeriodUnit.day, DateTime(2026, 5)),
    ]) {
      final use = budgetUse(yearly, p, all)!;
      expect((use.limit, use.spent, use.period.label), (12000, 10000, '2026'));
    }
    final monthly = budgetUse(category('LIC', budget: 1000), month(2), all)!;
    expect((monthly.limit, monthly.spent), (1000, 9000));
    expect(budgetUse(category('LIC'), month(2), all), isNull);
  });

  Future<void> open(WidgetTester tester, Widget page, double text) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2600);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(Brightness.light), home: page),
    );
    await tester.pumpAndSettle();
  }

  for (final scale in [1.0, 1.4]) {
    testWidgets('a budget is set, divided and given to categories, x$scale', (
      tester,
    ) async {
      final now = DateTime.now();
      await DataManager.saveCategories([
        category('Food', budget: 4000),
        category('Rent'),
        category('Gold'),
        category('Salary', type: 'income'),
      ]);
      await DataManager.saveTransactions([
        paid('Food', 5000, now),
        paid('Rent', 12000, now),
        paid('Old one', 300, now),
        paid('Uncategorized', 70, now),
      ]);
      Future<void> tap(Finder what) async {
        await tester.ensureVisible(what);
        await tester.pumpAndSettle();
        await tester.tap(what);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await open(tester, const BudgetScreen(currency: '₹'), scale);
      expect(find.textContaining('No budget set'), findsOneWidget);
      for (final t in ['Needs', 'Required', 'Investment', 'Gold', 'Old one']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      expect(find.text('Salary'), findsNothing);
      expect(find.text('Not sorted yet'), findsOneWidget);
      expect(find.text('Daily'), findsNothing);

      await tap(find.text('Set a budget'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Total Budget'),
        '20000',
      );
      final needs = find.byKey(const ValueKey(BudgetSection.needs));
      await tester.enterText(needs, '40');
      await tester.pumpAndSettle();
      expect(find.text('10% too much'), findsOneWidget);
      await tap(find.text('10% too much'));
      expect(BudgetPlans.on(now), isNull);
      await tester.enterText(
        find.byKey(const ValueKey(BudgetSection.required)),
        '40',
      );
      await tester.pumpAndSettle();
      expect(find.text('₹8,000 a month'), findsNWidgets(2));
      await tap(find.text('Save Budget'));
      expect(BudgetPlans.on(now)?.monthlyFor(BudgetSection.needs), 8000);
      expect(find.text('of ₹8,000'), findsNWidgets(2));
      expect(find.text('40% · ₹2,700 left'), findsOneWidget);
      expect(find.text('40% · ₹4,000 over'), findsOneWidget);
      expect(find.text('₹5,000 of ₹4,000'), findsOneWidget);

      // A quarter of the section, for the year.
      await tap(find.text('Rent'));
      await tap(find.text('Per year'));
      await tap(find.text('As a percentage'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Share of Required'),
        '25',
      );
      await tester.pumpAndSettle();
      expect(find.text('₹24,000 a year'), findsOneWidget);
      await tap(find.text('Save'));
      expect(find.text('₹12,000 of ₹24,000 in ${now.year}'), findsOneWidget);
      var rent = (await DataManager.getCategories())[1];
      expect((rent.budgetLimit, rent.budgetYearly), (2000, true));

      // Moved to another section, without its budget.
      await tap(find.text('Rent'));
      await tap(find.text('Needs').last);
      await tap(find.text('Remove budget'));
      rent = (await DataManager.getCategories())[1];
      expect(
        (rent.budgetLimit, rent.budgetYearly, rent.section),
        (null, false, 'needs'),
      );
      expect(find.text('40% · ₹9,300 over'), findsOneWidget);
      expect((await DataManager.getTransactions()).length, 4);

      await tap(find.text('Yearly'));
      expect(find.text('of ₹96,000'), findsNWidgets(2));
    });
  }

  testWidgets('the category form keeps a yearly budget and the section', (
    tester,
  ) async {
    final lic = category('LIC', budget: 10000 / 12, yearly: true);
    await DataManager.saveCategories([lic]);
    await open(tester, EditCategoryScreen(category: lic, currency: '₹'), 1.4);
    expect(find.widgetWithText(TextFormField, '10000'), findsOneWidget);
    await tester.tap(find.text('Investment').first);
    await tester.tap(find.text('Update Category'));
    await tester.pumpAndSettle();
    final saved = (await DataManager.getCategories()).single;
    expect((saved.budgetAmount, saved.section), (10000, 'investment'));
  });
}
