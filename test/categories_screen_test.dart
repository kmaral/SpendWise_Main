import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/categories/categories_screens.dart';
import 'package:spendwise/theme/app_customization.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/utils/period.dart';
import 'package:spendwise/utils/logos.dart';

Category category(String name, {String type = 'expense', double? budget}) =>
    Category(
      id: name,
      name: name,
      icon: 'Category',
      color: '#607D8B',
      type: type,
      budgetLimit: budget,
    );

void main() {
  test('only names of companies get a logo', () async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    expect(Logos.company('Amazon'), isNotNull);
    expect(Logos.company('Swiggy'), isNotNull);
    for (final c in await DataManager.getCategories()) {
      expect(Logos.company(c.name), isNull, reason: c.name);
    }
  });

  for (final scale in [1.0, 1.4]) {
    testWidgets('every category is in the tab it belongs to, x$scale', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      DataManager.setFirebaseMode(false);
      AppCustomization.activeViews[PeriodArea.dashboard]!.value =
          PeriodUnit.month;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 1400);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await DataManager.saveCategories([
        category('Food', budget: 1000),
        category('Amazon'),
        category('Odd one', type: ''),
        category('Salary', type: 'Income'),
      ]);
      Transaction txn(String id, String title, double amount, DateTime date) =>
          Transaction(
            id: id,
            description: title,
            amount: amount,
            category: 'Food',
            type: 'expense',
            date: date,
            additionalCategories: ['Trip'],
          );
      final now = DateTime.now();
      await DataManager.saveTransactions([
        txn('1', 'Swiggy', 700, now),
        txn('2', 'Lunch', 500, now),
        txn('3', 'Old', 90, DateTime(now.year - 1, now.month)),
      ]);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(Brightness.light),
          home: const CategoriesScreen(currency: '₹'),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder what) async {
        await tester.tap(what);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      expect(find.text('Expense (3)'), findsOneWidget);
      expect(find.text('Income (1)'), findsOneWidget);
      for (final t in ['Food', 'Amazon', 'Odd one', '2 transactions']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      expect(find.text('Salary'), findsNothing);

      await tap(find.text('Food'));
      for (final t in ['Over budget', '₹200', 'Trip', 'Swiggy', '3']) {
        expect(find.text(t), findsWidgets, reason: t);
      }
      await tap(find.text('Edit'));
      expect(find.byType(EditCategoryScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Each view counts its own days; a day's budget is still the month's.
      expect(find.text('₹1,200'), findsWidgets);
      await tap(find.text('Daily'));
      expect(find.text('₹1,200'), findsWidgets);
      expect(find.textContaining('₹1,200 of ₹1,000 in '), findsOneWidget);
      await tap(find.byTooltip('Previous day'));
      expect(find.text('2 transactions'), findsNothing);
      await tap(find.text('Yearly'));
      await tap(find.byTooltip('Previous year'));
      expect(find.textContaining('1 transaction'), findsOneWidget);
      expect(find.text('of ₹12,000'), findsOneWidget);
      await tap(find.text('Weekly'));
      await tap(find.text('Monthly'));
      await tap(find.byTooltip('Back to current month'));
      expect(find.text('2 transactions'), findsOneWidget);

      await tap(find.text('Income (1)'));
      expect(find.text('Salary'), findsOneWidget);
      await tap(find.text('Salary'));
      await tap(find.text('Delete'));
      await tap(find.text('Delete').last);
      expect((await DataManager.getCategories()).map((c) => c.name), [
        'Food',
        'Amazon',
        'Odd one',
      ]);
    });
  }
}
