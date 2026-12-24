import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/reports/reports_screen.dart';

Transaction txn(
  String name,
  double amount,
  String category, {
  List<String> tags = const [],
  String type = 'expense',
}) => Transaction(
  id: name,
  description: name,
  amount: amount,
  category: category,
  additionalCategories: [...tags],
  type: type,
  date: DateTime.now(),
);

void main() {
  _openFromReport();
  for (final scale in [1.0, 1.4]) {
    testWidgets(
      'category report shows tags and their transactions, text x$scale',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        DataManager.setFirebaseMode(false);
        tester.view.physicalSize = const Size(400, 3000);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ReportsScreen(
                transactions: [
                  txn(
                    'Fuel run',
                    300,
                    'Transport',
                    tags: ['Goa Trip', 'Family'],
                  ),
                  txn('Bus', 100, 'Transport'),
                  txn('Power', 50, 'Bills'),
                  txn('Pay', 9000, 'Salary', type: 'income'),
                ],
                categories: await DataManager.getCategories(),
                currency: '₹',
              ),
            ),
          ),
        );
        await tester.tap(find.text('Categories'));
        await tester.pumpAndSettle();

        // Tags don't change category totals.
        expect(find.text('Expense by Category'), findsOneWidget);
        expect(find.text('₹450'), findsOneWidget);
        expect(find.text('₹400'), findsOneWidget);
        expect(find.text('₹50'), findsOneWidget);
        expect(find.text('Income by Category'), findsOneWidget);
        expect(find.text('Family ₹300'), findsOneWidget);

        // A tag under a category opens the transactions that have it.
        await tester.tap(find.text('Goa Trip ₹300'));
        await tester.pumpAndSettle();
        expect(find.text('Fuel run'), findsOneWidget);
        expect(find.text('Bus'), findsNothing);
        await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
        await tester.pumpAndSettle();
        expect(find.text('Bus'), findsOneWidget);
        await tester.tapAt(const Offset(200, 10));
        await tester.pumpAndSettle();

        await tester.tap(find.text('By tag'));
        await tester.pumpAndSettle();
        expect(find.text('Expense by Tag'), findsOneWidget);
        expect(find.text('Transport ₹300'), findsNWidgets(2));
        expect(find.text('Income by Tag'), findsNothing);
        await tester.tap(find.text('Family'));
        await tester.pumpAndSettle();
        expect(find.text('Fuel run'), findsOneWidget);
        expect(find.text('Bus'), findsNothing);
      },
    );
  }
}

void _openFromReport() {
  testWidgets('a transaction in a category or tag list opens itself', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    tester.view.physicalSize = const Size(500, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final list = [
      txn('Fuel run', 300, 'Transport', tags: ['Goa Trip']),
      txn('Bus', 100, 'Transport', tags: ['Goa Trip']),
    ];
    await DataManager.saveTransactions(list);
    var changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReportsScreen(
            transactions: list,
            categories: await DataManager.getCategories(),
            currency: '₹',
            onChanged: () => changes++,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Categories'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Transport'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bus'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Transaction'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Bus'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Fuel run'), findsNothing);

    // Changes show in the list on the way back.
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Bus'),
      'Night bus',
    );
    await tester.tap(find.text('Update Transaction'));
    await tester.pumpAndSettle();
    expect(find.text('Night bus'), findsOneWidget);
    expect(find.text('2 transactions'), findsWidgets);
    expect(changes, 1);
    await tester.tapAt(const Offset(200, 10));
    await tester.pumpAndSettle();

    // From a tag, and gone from the list once deleted.
    await tester.tap(find.text('By tag'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Goa Trip'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fuel run'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Fuel run'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.delete));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Fuel run'), findsNothing);
    expect(find.text('Night bus'), findsOneWidget);
  });
}
