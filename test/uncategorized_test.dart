import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/categories/uncategorized_screen.dart';
import 'package:spendwise/screens/reports/reports_screen.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/services/message_import_service.dart';
import 'package:spendwise/services/transaction_message_parser.dart';
import 'package:spendwise/utils/uncategorized.dart';

final now = DateTime.now();

Transaction txn(
  String id,
  String name, {
  double amount = 100,
  String type = 'expense',
  String category = kUncategorized,
}) => Transaction(
  id: id,
  description: name,
  amount: amount,
  category: category,
  type: type,
  date: now,
  notes: 'note $id',
  accountId: 'a',
);

Future<Map<String, String>> saved() async => {
  for (final t in await DataManager.getTransactions()) t.id: t.category,
};

Future<void> open(WidgetTester tester, Widget home, {double text = 1}) async {
  tester.view.physicalSize = const Size(360, 740);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(MaterialApp(home: home));
  await tester.pumpAndSettle();
}

/// Lets a save finish without waiting out the snackbar.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapCategory(WidgetTester tester, String name) async {
  final chip = find.widgetWithText(ChoiceChip, name);
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Save'));
}

/// Adds a tag in the open category sheet.
Future<void> addTag(WidgetTester tester, String name) async {
  await tester.ensureVisible(find.text('Add tags'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Add tags'));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.widgetWithText(TextField, 'Search, or type a new tag'),
    name,
  );
  await tester.pump();
  // Done also adds what was typed.
  await tester.tap(find.text('Done'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
  });

  test('groups by payee and type, but not unnamed payments', () {
    final groups = UncategorizedGroup.of([
      txn('1', 'RAHUL'),
      txn('2', 'rahul '),
      txn('3', 'RAHUL', type: 'income'),
      txn('4', 'Payment'),
      txn('5', 'Payment'),
      txn('6', 'SHELL PETROL'),
      txn('7', 'Sorted', category: 'Food'),
      txn('8', 'Move', type: 'transfer', category: ''),
    ]);
    expect(groups.first.transactions.map((t) => t.id), {'1', '2'});
    expect(groups, hasLength(5));
    expect(
      groups.firstWhere((g) => g.name == 'SHELL PETROL').suggestion,
      'Fuel',
    );
  });

  test('imports 100 unsorted, sorts once, remembers the payee', () async {
    List<ParsedMessage> messages(int from, int count) => [
      for (var i = from; i < from + count; i++)
        ParsedMessage(
          id: 'm$i',

          sender: 'BANK',
          date: now,
          amount: 10.0 + i,
          type: 'expense',
          merchant: 'PAYEE ${i % 5}',
          snippet: 'debited',
        ),
    ];
    final found = await MessageImportService.buildCandidates(messages(0, 100));
    expect(found.every((c) => c.category == null), isTrue);
    found.first.tags = ['Rent'];
    expect((await MessageImportService.addConfirmed(found)).added, 100);
    expect(
      (await DataManager.getTransactions()).where(
        (t) => t.additionalCategories.contains('Rent'),
      ),
      hasLength(1),
    );
    // The messages are kept until sorted, on the device only.
    expect(await MessageImportService.messageTexts(), hasLength(100));
    await MessageImportService.keepMessageTexts({'m1'});
    expect(await MessageImportService.messageTexts(), {'m1': 'debited'});

    final groups = UncategorizedGroup.of(await DataManager.getTransactions());
    expect(groups.map((g) => g.transactions.length), everyElement(20));
    // An unsorted payee must not teach the next import "Uncategorized".
    var next = await MessageImportService.buildCandidates(messages(100, 1));
    expect((next.single.category, next.single.suggestedCategory), (null, null));

    final payee0 = groups.firstWhere((g) => g.name == 'PAYEE 0');
    await setCategory(payee0.transactions, 'Food');
    final all = await DataManager.getTransactions();
    expect(all, hasLength(100));
    expect(all.where((t) => t.category == 'Food'), hasLength(20));
    expect(all.where(needsCategory), hasLength(80));
    next = await MessageImportService.buildCandidates(messages(100, 1));
    expect(next.single.category, 'Food');
  });

  testWidgets('sorts a group, several ticked, one of a group; undo', (
    tester,
  ) async {
    await DataManager.saveTransactions([
      txn('1', 'RAHUL'),
      txn('2', 'RAHUL', amount: 250),
      txn('3', 'CORNER SHOP'),
      txn('4', 'BOOKS'),
      txn('5', 'EMPLOYER', type: 'income'),
    ]);
    await open(tester, const UncategorizedScreen(currency: '₹'));
    expect(find.text('Expense (4)'), findsOneWidget);

    // One of a group.
    await tester.tap(find.text('RAHUL'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('₹250.00'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose category').last);
    await tester.pumpAndSettle();
    await tapCategory(tester, 'Rent');
    await settle(tester);
    expect(await saved(), {
      '1': kUncategorized,
      '2': 'Rent',
      '3': kUncategorized,
      '4': kUncategorized,
      '5': kUncategorized,
    });
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect((await saved())['2'], kUncategorized);

    // A whole group.
    await tester.tap(find.text('Choose category for all 2'));
    await tester.pumpAndSettle();
    expect(find.text('Applies to these 2 transactions.'), findsOneWidget);
    // The sheet shows what is being sorted, with what's known about it.
    expect(find.text('note 1'), findsOneWidget);
    expect(find.text('note 2'), findsOneWidget);
    await tapCategory(tester, 'Food');
    await settle(tester);
    expect((await saved())['1'], 'Food');
    expect((await saved())['2'], 'Food');

    // Everything ticked, then on to income by itself.
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose category for 2 selected'));
    await tester.pumpAndSettle();
    await tapCategory(tester, 'Shopping');
    await settle(tester);
    expect((await saved())['3'], 'Shopping');
    expect((await saved())['4'], 'Shopping');
    expect(find.text('EMPLOYER'), findsOneWidget);
    await tester.tap(find.text('Choose category'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, 'Food'), findsNothing);
    await tapCategory(tester, 'Salary');
    await settle(tester);
    expect(find.text('All sorted'), findsOneWidget);
    final all = await DataManager.getTransactions();
    expect(all.map((t) => t.notes), contains('note 5'));
    expect(all.every((t) => t.accountId == 'a'), isTrue);
  });

  testWidgets('adds tags with the category; undo brings the old ones back', (
    tester,
  ) async {
    await DataManager.saveTransactions([
      txn('1', 'RAHUL')..additionalCategories = ['Bills'],
      txn('2', 'RAHUL'),
    ]);
    Future<Map<String, List<String>>> all() async => {
      for (final t in await DataManager.getTransactions()) t.id: t.labels,
    };
    await open(tester, const UncategorizedScreen(currency: '₹'));
    await tester.tap(find.text('Choose category for all 2'));
    await tester.pumpAndSettle();
    // Nothing to save until there's a category.
    expect(find.text('Save'), findsNothing);
    await addTag(tester, 'Transport');
    await tapCategory(tester, 'Food');
    await settle(tester);
    expect(await all(), {
      '1': ['Food', 'Bills', 'Transport'],
      '2': ['Food', 'Transport'],
    });
    expect(find.text('2 added to Food · Transport'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(await all(), {
      '1': [kUncategorized, 'Bills'],
      '2': [kUncategorized],
    });

    // Choosing a tag as the category stops it being a tag as well.
    await tester.tap(find.text('Choose category for all 2'));
    await tester.pumpAndSettle();
    await addTag(tester, 'Food');
    await tapCategory(tester, 'Food');
    await settle(tester);
    expect((await all())['2'], ['Food']);
  });

  testWidgets('a new tag is created and added, after import and in the form', (
    tester,
  ) async {
    final t = txn('1', 'RAHUL')..accountId = null;
    await DataManager.saveTransactions([t]);
    Future<List<String>> tags() async =>
        (await DataManager.getTransactions()).single.additionalCategories;
    Future<int> named(String name) async =>
        (await DataManager.getCategories()).where((c) => c.name == name).length;

    Future<void> openTags(String button) async {
      await tester.ensureVisible(find.text(button));
      await tester.pumpAndSettle();
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }

    final search = find.widgetWithText(TextField, 'Search, or type a new tag');

    await open(tester, const UncategorizedScreen(currency: '₹'));
    await tester.tap(find.text('Choose category'));
    await tester.pumpAndSettle();
    await openTags('Add tags');
    await tester.enterText(search, 'Goa Trip');
    await tester.pump();
    await tester.tap(find.text('Create "Goa Trip"'));
    await tester.pumpAndSettle();
    // Closing without Done keeps it.
    await tester.tapAt(const Offset(180, 5));
    await tester.pumpAndSettle();
    expect(find.text('Goa Trip'), findsOneWidget);
    await tapCategory(tester, 'Food');
    await settle(tester);
    expect(await tags(), ['Goa Trip']);
    // A tag is not a category.
    expect(await named('Goa Trip'), 0);

    // The Edit form, with several tags.
    await tester.pumpWidget(const SizedBox());
    await open(
      tester,
      EditTransactionScreen(
        transaction: (await DataManager.getTransactions()).single,
        categories: await DataManager.getCategories(),
        currency: '₹',
      ),
    );
    await openTags('Edit tags');
    // One that exists isn't created again, whatever its case.
    await tester.enterText(search, 'goa trip');
    await tester.pump();
    expect(find.textContaining('Create "'), findsNothing);
    await tester.enterText(search, 'Family');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.enterText(search, 'Beach');
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update Transaction'));
    await settle(tester);
    expect(await tags(), ['Goa Trip', 'Family', 'Beach']);
    expect(await named('Family'), 0);
  });

  testWidgets('a payment opens with all its details, and can be edited', (
    tester,
  ) async {
    await DataManager.saveAccounts([
      Account(id: 'a', name: 'Salary', type: 'bank', balance: 1000),
    ]);
    await DataManager.saveTransactions([
      txn('1', 'RAHUL', amount: 250),
      txn('2', 'BOOKS'),
      txn('3', 'BOOKS'),
    ]);
    await MessageImportService.addMessageTexts({
      '1': 'Rs.250 debited from A/c XX1234 to RAHUL',
    });
    await open(tester, const UncategorizedScreen(currency: '₹'), text: 1.4);
    expect(find.textContaining(' · Salary'), findsOneWidget);
    await tester.tap(find.text('RAHUL'));
    await tester.pumpAndSettle();
    for (final t in ['-₹250.00', 'Paid from', 'Salary', 'Bank message']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('note 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Only looking changes nothing.
    await tester.tapAt(const Offset(180, 5));
    await tester.pumpAndSettle();
    expect((await saved())['1'], kUncategorized);

    await tester.tap(find.text('RAHUL'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '300');
    await tester.tap(find.text('Update Transaction'));
    await settle(tester);
    await tester.pumpAndSettle();
    // Back in the list, still to be sorted, with the new amount.
    expect(find.text('₹300.00'), findsOneWidget);
    expect((await DataManager.getAccounts()).single.balance, 950);
    expect((await saved())['1'], kUncategorized);

    // One of several to the same payee opens as well.
    await tester.ensureVisible(find.text('BOOKS'));
    await tester.tap(find.text('BOOKS'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('₹100.00').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('₹100.00').last);
    await tester.pumpAndSettle();
    expect(find.text('-₹100.00'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.byType(EditTransactionScreen), findsOneWidget);
  });

  testWidgets('applies suggestions that match existing categories', (
    tester,
  ) async {
    await DataManager.saveTransactions([
      txn('1', 'ZOMATO'),
      txn('2', 'AMAZON'),
      txn('3', 'RAHUL'),
    ]);
    await open(tester, const UncategorizedScreen(currency: '₹'), text: 1.4);
    await tester.tap(find.text('Use suggestions for 2'));
    await settle(tester);
    expect(await saved(), {'1': 'Food', '2': 'Shopping', '3': kUncategorized});
  });

  testWidgets('list shows a reminder; editing does not guess a category', (
    tester,
  ) async {
    final t = txn('1', 'RAHUL')..accountId = null;
    await DataManager.saveTransactions([t]);
    final categories = await DataManager.getCategories();
    await open(
      tester,
      Scaffold(
        body: TransactionsListScreen(
          transactions: [t],
          categories: categories,
          currency: '₹',
          onChanged: () {},
        ),
      ),
      text: 1.4,
    );
    expect(find.text('1 transaction needs a category'), findsOneWidget);

    await tester.tap(find.text('RAHUL'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update Transaction'));
    await settle(tester);
    // It really was saved, although it has no account.
    expect(find.text('Transaction updated'), findsOneWidget);
    expect(await saved(), {'1': kUncategorized});
  });

  testWidgets('reports include unsorted spending', (tester) async {
    await open(
      tester,
      Scaffold(
        body: ReportsScreen(
          transactions: [txn('1', 'RAHUL')],
          categories: await DataManager.getCategories(),
          currency: '₹',
        ),
      ),
    );
    await tester.tap(find.text('Categories'));
    await tester.pumpAndSettle();
    expect(find.text(kUncategorized), findsOneWidget);
  });
}
