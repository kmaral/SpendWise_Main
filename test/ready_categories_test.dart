import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/data/ready_categories.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/categories/categories_screens.dart';
import 'package:spendwise/screens/categories/category_picker_sheet.dart';
import 'package:spendwise/screens/categories/category_sheet.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/services/message_import_service.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/utils/budget.dart';
import 'package:spendwise/utils/logos.dart';
import 'package:spendwise/utils/online_orders.dart';
import 'package:spendwise/utils/uncategorized.dart';

Category category(String name, {String type = 'expense', double? budget}) =>
    Category(
      id: name,
      name: name,
      icon: 'Category',
      color: '#607D8B',
      type: type,
      budgetLimit: budget,
    );

Transaction txn(String id, String category) => Transaction(
  id: id,
  description: 'Lunch',
  amount: 100,
  category: category,
  type: 'expense',
  date: DateTime.now(),
);

Future<List<String>> names() async => [
  for (final c in await DataManager.getCategories()) c.name,
];

void main() {
  final all = [for (final g in readyCategories) ...g.categories];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await OnlineStores.load();
  });

  Future<void> open(WidgetTester tester, Widget page, {double text = 1}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(380, 3600);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildAppTheme(Brightness.light),
        home: page,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  test('each has its own name, picture and part of the budget', () {
    expect(readyCategories, hasLength(7));
    // With the one for what isn't sorted yet, there are 40.
    expect(all, hasLength(39));
    expect({for (final r in all) r.name.toLowerCase()}, hasLength(39));
    expect({for (final r in all) r.picture}, hasLength(39));
    for (final r in all) {
      expect(File('assets/${r.logo}.png').existsSync(), isTrue, reason: r.name);
      expect(r.expense || r.income, isTrue, reason: r.name);
      expect(Logos.named(r.name), r.logo);
      final made = r.create(r.expense ? 'expense' : 'income', id: '1');
      expect(Logos.of(made), r.logo);
      // Also after saving, and under another name.
      final again = Category.fromJson(made.toJson()).copyWith(name: 'Zz');
      expect(Logos.of(again), r.logo);
      expect(again.colorData.toARGB32(), r.color);
      if (r.expense) {
        expect(BudgetSection.of(again).name, r.section);
        expect(BudgetSection.of(category(r.name)).name, r.section);
      }
    }
    expect(Logos.named(kUncategorized), 'pictures/uncategorized');
    expect(Logos.named(kUncategorizedLabel), 'pictures/uncategorized');
  });

  test('a shorter name means one category only', () {
    for (final type in ['expense', 'income']) {
      final seen = <String>{};
      for (final r in all.where((r) => r.isFor(type))) {
        for (final word in {...r.also.map((a) => a.toLowerCase())}) {
          expect(seen.add(word), isTrue, reason: '$word ($type)');
        }
      }
    }
  });

  test('bank messages are sorted under them', () {
    String? found(List<Category> own, String name, [String type = 'expense']) =>
        MessageImportService.findCategory(own, name, type)?.name;
    final dining = category('Dining, Coffee & Delivery');
    expect(found([dining], 'Food'), dining.name);
    // Their own "Food" comes first.
    expect(found([dining, category('Food')], 'Food'), 'Food');
    expect(found([dining], 'Shopping'), isNull);
    expect(found([dining], 'Food', 'income'), isNull);
    expect(
      found([category('ATM Cash Withdrawal')], 'Cash Withdrawal'),
      'ATM Cash Withdrawal',
    );
    expect(
      found([category('Salary & Payroll', type: 'income')], 'Salary', 'income'),
      'Salary & Payroll',
    );
  });

  for (final scale in [1.0, 1.4]) {
    testWidgets('they can be added in Manage Categories, x$scale', (
      tester,
    ) async {
      await DataManager.saveCategories([
        category('Food', budget: 900),
        category('Salary', type: 'income'),
      ]);
      await DataManager.saveTransactions([txn('1', 'Food')]);
      await open(tester, const CategoriesScreen(currency: '₹'), text: scale);
      expect(find.text('More categories (34)'), findsOneWidget);

      await tap(tester, find.text('Cards'));
      await tap(tester, find.text('Forex & Travel Cards'));
      expect(await names(), ['Food', 'Salary', 'Forex & Travel Cards']);
      expect(find.text('More categories (33)'), findsOneWidget);
      await tap(tester, find.text('Undo'));
      expect(await names(), ['Food', 'Salary']);

      // One that is there under another name is renamed, not doubled.
      await tap(tester, find.text('Day-to-Day & Bills'));
      expect(find.text('You have "Food"'), findsOneWidget);
      await tap(tester, find.text('Dining, Coffee & Delivery'));
      await tap(tester, find.text('Rename'));
      expect(await names(), ['Dining, Coffee & Delivery', 'Salary']);
      final renamed = (await DataManager.getCategories()).first;
      expect((renamed.budgetLimit, renamed.logo), (900, 'pictures/dining'));
      expect(
        (await DataManager.getTransactions()).single.category,
        'Dining, Coffee & Delivery',
      );

      await tap(tester, find.text('Add all'));
      expect(await names(), hasLength(2 + 33));
      expect({
        for (final c in await DataManager.getCategories()) c.id,
      }, hasLength(35));
      expect(find.text('More categories (0)'), findsOneWidget);

      await tap(tester, find.text('Income (1)'));
      expect(find.text('More categories (9)'), findsOneWidget);
      await tap(tester, find.text('Add all'));
      // "Salary" is there already.
      expect(find.text('Income (9)'), findsOneWidget);
      expect(await names(), isNot(contains('Salary & Payroll')));
    });

    testWidgets('a transaction can have one straight away, x$scale', (
      tester,
    ) async {
      await DataManager.saveCategories([category('Food')]);
      await open(
        tester,
        AddTransactionScreen(categories: [category('Food')], currency: '₹'),
        text: scale,
      );
      expect(find.text('Food'), findsOneWidget);
      await tap(tester, find.byType(CategoryField));
      for (final g in readyCategories) {
        expect(
          find.text(g.name),
          g.name == 'Income & Refunds' ? findsNothing : findsOneWidget,
        );
      }
      await tester.enterText(
        find.widgetWithText(TextField, 'Search categories'),
        'fastag',
      );
      await tester.pumpAndSettle();
      expect(find.text('Food'), findsOneWidget, reason: 'only in the form');
      await tap(tester, find.text('Fuel, Metro & FASTag'));
      expect(find.text('Fuel, Metro & FASTag'), findsOneWidget);
      expect(await names(), ['Food', 'Fuel, Metro & FASTag']);

      // Own money moved is better a transfer.
      await tap(tester, find.byType(CategoryField));
      await tap(tester, find.text('Credit Card Bill Payment'));
      expect(find.textContaining('choose Transfer above'), findsOneWidget);

      // Or decided later.
      await tap(tester, find.byType(CategoryField));
      await tap(tester, find.text(kUncategorizedLabel));
      expect(find.text(kUncategorized), findsOneWidget);
      await tester.enterText(find.widgetWithText(TextFormField, 'Title'), 'X');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Amount'),
        '50',
      );
      await tap(tester, find.widgetWithText(ElevatedButton, 'Add Transaction'));
      final saved = (await DataManager.getTransactions()).single;
      expect(needsCategory(saved), isTrue);
    });

    testWidgets('sorting offers them too, x$scale', (tester) async {
      CategoryChoice? choice;
      final made = <String>[];
      await open(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => choice = await showCategoryPicker(
              context,
              type: 'expense',
              categories: [category('Odd')],
              transactions: [
                PickerTransaction(name: 'A', amount: 1, date: DateTime(2026)),
              ],
              currency: '₹',
              missing: 'Groceries',
              onCreated: (c) => made.add(c.name),
            ),
            child: const Text('Open'),
          ),
        ),
        text: scale,
      );
      await tap(tester, find.text('Open'));
      await tap(tester, find.text('Add "Groceries & Kirana"'));
      expect(find.text('Add "Groceries & Kirana"'), findsNothing);
      await tap(tester, find.text('More categories'));
      expect(find.text(kUncategorizedLabel), findsNothing);
      await tap(tester, find.text('Home Loan'));
      await tap(tester, find.text('Save'));
      expect(choice?.category.name, 'Home Loan');
      expect(made, ['Groceries & Kirana', 'Home Loan']);
    });
  }
}
