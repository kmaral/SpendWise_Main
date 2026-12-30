import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/categories/categories_screens.dart';
import 'package:spendwise/screens/categories/category_sheet.dart';
import 'package:spendwise/screens/online/online_orders_screen.dart';
import 'package:spendwise/screens/online/online_stores_screen.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/theme/app_theme.dart';
import 'package:spendwise/utils/logos.dart';
import 'package:spendwise/utils/online_orders.dart';
import 'package:spendwise/widgets/logo_picker.dart';

Category category(String name, {String type = 'expense', String? icon}) =>
    Category(
      id: name,
      name: name,
      icon: icon ?? 'Category',
      color: '#607D8B',
      type: type,
    );

Transaction txn(String id, String title, {String category = 'Food'}) =>
    Transaction(
      id: id,
      description: title,
      amount: 100,
      category: category,
      type: 'expense',
      date: DateTime.now(),
    );

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await OnlineStores.load();
  });
  tearDown(() async {
    SharedPreferences.setMockInitialValues({});
    await OnlineStores.load();
  });

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    double text = 1,
    double height = 1600,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(400, height);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(Brightness.light), home: page),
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

  test('every logo to choose is there, and every picture is used', () {
    final offered = {for (final g in LogoPicker.groups()) ...g.logos.keys};
    for (final path in offered) {
      expect(File('assets/$path.png').existsSync(), isTrue, reason: path);
    }
    for (final f in Directory('assets/pictures').listSync()) {
      final file = f.uri.pathSegments.last;
      if (!file.endsWith('.png')) continue;
      expect(offered, contains('pictures/${file.replaceAll('.png', '')}'));
    }
  });

  test('a logo goes by the choice, then the name, then the old icon', () {
    String? of(String name, {String? icon}) =>
        Logos.of(category(name, icon: icon));
    expect(of('Amazon'), 'brands/amazon');
    expect(of('Netflix'), 'brands/netflix');
    expect(of('Petrol'), 'pictures/fuel');
    expect(of('Gas cylinder'), 'pictures/gas');
    expect(of('Home loan'), 'pictures/home_loan_emi');
    expect(of('SBI home loan'), 'pictures/home_loan');
    expect(of('Others'), 'pictures/other');
    expect(of('Appa', icon: 'GasStation'), 'pictures/fuel');
    expect(of('Appa'), isNull);
    expect(
      of('Petrol', icon: Category.iconOfLogo('brands/shell')),
      'brands/shell',
    );
    // Words within words don't count.
    expect(of('Scarce'), isNull);
    expect(of('Carpet'), isNull);
  });

  for (final scale in [1.0, 1.4]) {
    testWidgets('a new category has the same logos everywhere, x$scale', (
      tester,
    ) async {
      final groups = [for (final g in LogoPicker.groups()) g.name];
      await open(tester, const AddCategoryScreen(currency: '₹'), text: scale);
      for (final g in groups) {
        expect(find.text(g), findsOneWidget, reason: g);
      }

      // The form is given an old list; the latest has one more.
      await DataManager.saveCategories([category('Food'), category('Odd')]);
      await open(
        tester,
        AddTransactionScreen(categories: [category('Food')], currency: '₹'),
        text: scale,
      );
      await tap(tester, find.byType(CategoryField));
      expect(find.text('Odd'), findsOneWidget);
      await tap(tester, find.text('Add New Category'));
      expect(find.text('New Expense Category'), findsOneWidget);
      for (final g in groups) {
        expect(find.text(g), findsOneWidget, reason: g);
      }
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Category Name'),
        'Diesel',
      );
      await tap(tester, find.text('Stores & Services'));
      await tester.enterText(
        find.widgetWithText(TextField, 'Search logos'),
        'she',
      );
      await tester.pumpAndSettle();
      await tap(tester, find.text('Shell'));
      await tap(tester, find.text('Add'));
      final saved = (await DataManager.getCategories()).last;
      expect((saved.name, saved.logo), ('Diesel', 'brands/shell'));
    });
  }

  testWidgets('only unused categories can be removed together', (tester) async {
    await DataManager.saveCategories([
      category('Food'),
      category('Amazon'),
      category('Pets'),
      category('Trip'),
    ]);
    await DataManager.saveTransactions([
      txn('1', 'Lunch').copyWith(additionalCategories: ['Trip']),
    ]);
    await open(tester, const CategoriesScreen(currency: '₹'), text: 1.4);
    expect(find.text('Not used yet (2)'), findsOneWidget);
    await tap(tester, find.text('Remove…'));
    await tap(tester, find.text('Pets').last);
    await tap(tester, find.text('Delete 1'));
    expect(
      [for (final c in await DataManager.getCategories()) c.name],
      ['Food', 'Pets', 'Trip'],
    );
    expect(find.text('Not used yet (1)'), findsOneWidget);
  });

  test('Urban Company is a store from the start', () {
    for (final title in ['Urban Company', 'URBANCLAP TECH', 'UrbanCompany']) {
      expect(OnlineStores.of(txn('1', title))?.name, 'Urban Company');
    }
    expect(OnlineStores.called('urban company')?.logo, 'brands/urban_company');
  });

  test('stores saved by an older version are kept', () async {
    SharedPreferences.setMockInitialValues({
      'customOnlineStores': ['Corner Shop'],
    });
    await OnlineStores.load();
    expect(OnlineStores.custom.single.name, 'Corner Shop');
    await OnlineStores.add('Second');
    await OnlineStores.load();
    expect(
      [for (final s in OnlineStores.custom) s.name],
      ['Corner Shop', 'Second'],
    );
  });

  testWidgets('stores are added, changed, deleted and put back', (
    tester,
  ) async {
    await DataManager.saveTransactions([
      txn('1', 'Swiggy'),
      txn('2', 'CORNERSHOP 12'),
      txn('3', 'Corner Shop'),
    ]);
    Future<void> latest() async {
      // As after starting the app again.
      await OnlineStores.load();
    }

    await open(
      tester,
      const OnlineOrdersScreen(currency: '₹'),
      text: 1.4,
      height: 5000,
    );
    await tap(tester, find.byTooltip('Add, edit or delete stores'));
    expect(find.byType(OnlineStoresScreen), findsOneWidget);
    expect(find.text('Urban Company'), findsOneWidget);

    await tap(tester, find.text('Add store'));
    final name = find.widgetWithText(TextFormField, 'Store Name');
    await tester.enterText(name, 'swiggy');
    await tap(tester, find.text('Save Store'));
    expect(find.text('You already have Swiggy'), findsOneWidget);
    await tester.enterText(name, 'Corner Shop');
    await tap(tester, find.text('Services'));
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Other names on payments (optional)'),
      'cornershop, ',
    );
    await tap(tester, find.text('Save Store'));
    expect(find.text('2 orders'), findsOneWidget);
    await latest();
    expect(OnlineStores.called('corner shop')?.kind, StoreKind.services);

    // Past payments keep belonging to it under a new name.
    await tap(tester, find.text('Corner Shop'));
    await tap(tester, find.text('Edit'));
    await tester.enterText(name, 'Best Shop');
    await tap(tester, find.text('Update Store'));
    expect(find.text('Corner Shop'), findsNothing);
    expect(find.text('2 orders'), findsOneWidget);
    await latest();
    expect(OnlineStores.of(txn('9', 'Corner Shop'))?.name, 'Best Shop');

    // One from the start keeps its logo and how it is recognised.
    await tap(tester, find.text('Swiggy'));
    await tap(tester, find.text('Edit'));
    await tester.enterText(name, 'My food');
    await tap(tester, find.text('Update Store'));
    await latest();
    final renamed = OnlineStores.of(txn('9', 'Bundl Technologies'));
    expect((renamed?.name, renamed?.logo), ('My food', 'brands/swiggy'));

    for (final store in ['My food', 'Best Shop']) {
      await tap(tester, find.text(store));
      await tap(tester, find.text('Delete'));
      await tap(tester, find.text('Delete').last);
    }
    await latest();
    expect(OnlineStores.of(txn('9', 'Swiggy')), isNull);
    expect(OnlineStores.of(txn('9', 'Corner Shop')), isNull);
    expect((await DataManager.getTransactions()).length, 3);
    await tap(tester, find.text('Put back'));
    await latest();
    expect(OnlineStores.of(txn('9', 'Swiggy'))?.name, 'Swiggy');
    expect(OnlineStores.deleted, isEmpty);
  });
}
