import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/sms/message_import_screen.dart';
import 'package:spendwise/services/message_import_service.dart';
import 'package:spendwise/services/transaction_message_parser.dart';

// Within the current month, which the import opens on.
final day = DateTime.now();

ParsedMessage message(
  String id, {

  double amount = 500,
  String? reference,
  String? last4 = '1234',
  String merchant = 'ZOMATO',
  int minute = 0,
}) => ParsedMessage(
  id: id,

  sender: 'BANK',
  date: day.add(Duration(minutes: minute)),
  amount: amount,
  type: 'expense',
  merchant: merchant,
  last4: last4,
  reference: reference,
  snippet: 'debited',
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await DataManager.saveAccounts([
      Account(
        id: 'a',
        name: 'Bank',
        type: 'bank',
        balance: 1000,
        accountNumber: '99991234',
      ),
    ]);
    await DataManager.saveCreditCards([
      CreditCard(
        id: 'c',
        name: 'Visa',
        creditLimit: 10000,
        outstandingAmount: 1000,
        dueDate: DateTime.now().add(const Duration(days: 9)),
        cardNumber: '4321',
      ),
    ]);
  });

  test('merges alerts for one payment, keeps separate payments', () {
    int count(List<ParsedMessage> m) =>
        MessageImportService.mergeMessages(m).length;

    expect(count([message('1'), message('2', minute: 1)]), 2);
    expect(
      count([message('1', reference: 'r'), message('2', reference: 'r')]),
      1,
    );
    expect(
      count([
        message('1', reference: 'r'),
        message('2', reference: 's'),
      ]),
      2,
    );
  });

  test('imports once and updates account and card balances', () async {
    final messages = [
      message('1', reference: 'r'),
      message('2', reference: 'r', minute: 3),
      message('3', amount: 250, last4: '4321', merchant: 'SHELL PETROL'),
    ];
    final found = await MessageImportService.buildCandidates(messages);
    expect(found, hasLength(2));
    final food = found.firstWhere((c) => c.amount == 500);
    final fuel = found.firstWhere((c) => c.amount == 250);
    expect((food.category, food.accountId), ('Food', 'a'));
    // Not one of the user's categories, so it's only a suggestion.
    expect((fuel.category, fuel.suggestedCategory), (null, 'Fuel'));
    expect(fuel.accountId, 'card_c');

    fuel.category = 'Transport';
    final result = await MessageImportService.addConfirmed(found);
    expect((result.added, result.balancesUpdated), (2, true));
    expect(await DataManager.getTransactions(), hasLength(2));
    expect((await DataManager.getAccounts()).single.balance, 500);
    final card = (await DataManager.getCreditCards()).single;
    expect((card.outstandingAmount, card.availableLimit), (1250, 8750));

    expect(await MessageImportService.buildCandidates(messages), isEmpty);
    // The second alert alone is still recognised as already imported.
    expect(await MessageImportService.buildCandidates([messages[1]]), isEmpty);
    expect((await MessageImportService.addConfirmed(found)).added, 0);
    expect((await DataManager.getAccounts()).single.balance, 500);
  });

  test('flags likely duplicates and honours ignore', () async {
    await DataManager.saveTransactions([
      Transaction(
        id: 'manual',
        description: 'Lunch',
        amount: 500,
        category: 'Food',
        type: 'expense',
        date: day,
      ),
    ]);
    final c = (await MessageImportService.buildCandidates([
      message('1'),
    ])).single;
    expect(c.possibleDuplicate, isTrue);
    await MessageImportService.ignore(c);
    expect(await MessageImportService.buildCandidates([message('1')]), isEmpty);
    await MessageImportService.undoIgnore(c);
    expect(
      await MessageImportService.buildCandidates([message('1')]),
      hasLength(1),
    );
  });

  testWidgets(
    'imports without asking for a category, then sorts it later',
    (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/permissions/methods'),
        (call) async => call.method == 'checkPermissionStatus' ? 1 : null,
      );
      Map<String, Object?> sms(int id, String body) => {
        '_id': id,
        'thread_id': id,
        'address': 'VM-HDFCBK-S',
        'body': body,
        'date': day.millisecondsSinceEpoch,
        'date_sent': day.millisecondsSinceEpoch,
        'read': 1,
      };
      messenger.setMockMethodCallHandler(
        const MethodChannel(
          'plugins.juliusgithaiga.com/querySMS',
          JSONMethodCodec(),
        ),
        (call) async => [
          sms(1, 'Rs.300 debited from A/c XX1234 to SHELL PETROL on 01-01-26'),
          sms(2, 'Rs.80 debited from A/c XX1234 to ZOMATO on 01-01-26'),
          sms(3, '123456 is your OTP for Rs 10 at X'),
          {
            ...sms(4, 'Rs.55 debited from A/c XX1234 to OLD SHOP on 01-01-26'),
            'date': DateTime(
              day.year,
              day.month - 1,
              15,
            ).millisecondsSinceEpoch,
          },
        ],
      );

      await tester.pumpWidget(
        const MaterialApp(home: MessageImportScreen(currency: '₹')),
      );
      await tester.pumpAndSettle();
      expect(find.text('New transactions (2)'), findsOneWidget);
      expect(find.text('Category later'), findsOneWidget);

      // One month at a time.
      await tester.tap(find.byTooltip('Previous month'));
      await tester.pumpAndSettle();
      expect(find.text('New transactions (1)'), findsOneWidget);
      expect(find.textContaining('1 new in '), findsOneWidget);
      expect(find.text('SHELL PETROL'), findsNothing);
      await tester.tap(find.byTooltip('Next month'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 new this month'), findsOneWidget);
      expect(find.text('New transactions (2)'), findsOneWidget);
      // The permission given on the way in is saved, and Settings knows.
      expect(await MessageImportSettings.smsEnabled(), isTrue);
      expect(MessageImportSettings.smsOn.value, isTrue);
      expect(await DataManager.getTransactions(), isEmpty);

      await tester.ensureVisible(find.text('SHELL PETROL'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('SHELL PETROL'));
      await tester.pump();
      expect(find.textContaining('You can choose it later'), findsOneWidget);
      await tester.tap(find.text('Add 1 transaction'));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        (await DataManager.getTransactions()).single.category,
        'Uncategorized',
      );
      expect((await DataManager.getAccounts()).single.balance, 700);
      expect(
        find.text('Added 1 transaction. 1 still needs a category.'),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('1 transaction needs a category'),
        -100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('1 transaction needs a category'));
      await tester.pumpAndSettle();
      expect(find.text('Choose categories'), findsOneWidget);
      await tester.tap(find.text('Add "Fuel"'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a category'), findsOneWidget);
      // On the card and in full in the sheet.
      expect(find.textContaining('Rs.300 debited from A/c'), findsNWidgets(2));
      await tester.ensureVisible(find.text('Add "Fuel"').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add "Fuel"').last);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Fuel'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      // Not pumpAndSettle: the snackbar would time out before we look.
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final saved = (await DataManager.getTransactions()).single;
      expect((saved.category, saved.amount), ('Fuel', 300));
      expect(
        (await DataManager.getCategories()).map((c) => c.name),
        contains('Fuel'),
      );
      expect((await DataManager.getAccounts()).single.balance, 700);
      expect(find.text('All sorted'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('needs a category'), findsNothing);
      expect(find.text('ZOMATO'), findsOneWidget);

      // The message below covers the last row until it goes.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Edit transaction'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
