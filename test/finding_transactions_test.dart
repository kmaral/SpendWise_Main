import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/transactions/statement_screen.dart';
import 'package:spendwise/screens/transactions/transaction_search_screen.dart';
import 'package:spendwise/services/transaction_balance_service.dart';
import 'package:spendwise/utils/balance_edits.dart';
import 'package:spendwise/utils/period.dart';
import 'package:spendwise/utils/statement.dart';
import 'package:spendwise/utils/transaction_filter.dart';
import 'package:spendwise/utils/transaction_search.dart';

Transaction txn(
  String title,
  double amount,
  DateTime date, {
  String type = 'expense',
  String? from = 'a',
  String? to,
  String? method,
  String category = 'Food',
  String? notes,
}) => Transaction(
  id: title,
  description: title,
  amount: amount,
  category: category,
  type: type,
  date: date,
  accountId: from,
  toAccountId: to,
  paymentMethodId: method,
  notes: notes,
);

final all = [
  txn('Swiggy', 1500, DateTime(2026, 10, 3), method: 'u'),
  txn('Rent', 500.5, DateTime(2026, 12, 1), notes: 'to Asha'),
  txn('Bill', 80, DateTime(2026, 12, 2), type: 'transfer', to: 'card_c'),
  txn('Shoes', 300, DateTime(2026, 12, 3), from: 'card_c'),
  txn('Salary', 9000, DateTime(2026, 12, 4), type: 'income'),
];

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await DataManager.saveAccounts([
      Account(id: 'a', name: 'HDFC', type: 'bank', balance: 10000),
      Account(id: 'b', name: 'Cash', type: 'cash', balance: 1),
    ]);
    await DataManager.saveCreditCards([
      CreditCard(
        id: 'c',
        name: 'Visa',
        creditLimit: 9000,
        outstandingAmount: 1000,
        dueDate: DateTime(2027),
      ),
    ]);
    await DataManager.savePaymentMethods([
      PaymentMethod(id: 'u', name: 'GPay', type: 'upi'),
    ]);
  });

  test('filters by type, account, method and amount', () {
    List<String> titles(TransactionFilter f) => [
      for (final t in all.where(f.matches)) t.title,
    ];
    const none = TransactionFilter();
    expect(titles(none.toggleType('income')), ['Salary']);
    expect(titles(none.toggleType('income').toggleType('transfer')), [
      'Bill',
      'Salary',
    ]);
    // Both what was spent with the card and what was paid to it.
    final card = none.toggleAccount('card_c', 'Visa');
    expect(titles(card), ['Bill', 'Shoes']);
    expect(card.toggleAccount('card_c', 'Visa').isActive, isFalse);
    expect(titles(none.toggleMethod('u', 'GPay')), ['Swiggy']);
    expect(titles(none.withAmount(300, 1500)), ['Swiggy', 'Rent', 'Shoes']);
    expect(titles(none.withAmount(1500, 300)), ['Swiggy', 'Rent', 'Shoes']);
    expect(titles(none.withAmount(null, 80)), ['Bill']);
    expect(titles(none.withAmount(9000, null)), ['Salary']);
    final many = card.withAmount(1, 100).toggleType('transfer');
    expect(titles(many), ['Bill']);
    expect(many.count, 3);
    expect(many.withAmount(null, null).count, 2);
  });

  test('searches in everything, for all of the words', () {
    final search = TransactionSearch(
      accountName: (id) => {'a': 'HDFC', 'card_c': 'Visa'}[id],
      methodName: (t) => t.paymentMethodId == 'u' ? 'GPay' : null,
    );
    List<String> found(String q) => [
      for (final t in search.find(all, q)) t.title,
    ];
    expect(found('swig'), ['Swiggy']);
    expect(found('ASHA'), ['Rent']);
    expect(found('visa'), ['Bill', 'Shoes']);
    expect(found('gpay october'), ['Swiggy']);
    expect(found('hdfc december income'), ['Salary']);
    expect(found('₹1,500'), ['Swiggy']);
    expect(found('500'), ['Rent']);
    expect(found('500.50'), ['Rent']);
    expect(found('03/12/2026'), ['Shoes']);
    expect(found('swiggy december'), isEmpty);
    expect(found('  '), hasLength(all.length));
  });

  group('statement', () {
    final december = Period(PeriodUnit.month, DateTime(2026, 12));
    Statement of(
      String id,
      double balance, {
      List<BalanceEdit> edits = const [],
    }) => Statement.of(
      id,
      balance: balance,
      transactions: all,
      edits: edits,
      period: december,
    );

    test('counts back from the balance there is now', () {
      final s = of('a', 10000);
      expect((s.closing, s.opening), (10000, 1580.5));
      expect((s.up, s.down), (9000, 580.5));
      expect(
        [for (final l in s.lines) (l.transaction!.title, l.balance)],
        [('Salary', 10000.0), ('Bill', 1000.0), ('Rent', 1080.0)],
      );
      final october = Statement.of(
        'a',
        balance: 10000,
        transactions: all,
        edits: const [],
        period: Period(PeriodUnit.month, DateTime(2026, 10)),
      );
      expect((october.closing, october.opening), (1580.5, 3080.5));
    });

    test('of a card is about what is owed', () {
      final s = of('card_c', 1000);
      expect((s.closing, s.opening, s.up, s.down), (1000, 780, 300, 80));
      expect([for (final l in s.lines) l.change], [300, -80]);
    });

    test('shows a balance that was typed over', () {
      final s = of(
        'a',
        10000,
        edits: [(at: DateTime(2026, 12, 3, 5), change: 1000)],
      );
      expect(s.opening, 580.5);
      expect(
        [for (final l in s.lines) l.transaction?.title],
        ['Salary', null, 'Bill', 'Rent'],
      );
    });

    test('agrees with how balances really move', () async {
      Future<double> now(String id) async => id == 'a'
          ? (await DataManager.getAccounts()).first.balance
          : (await DataManager.getCreditCards()).single.outstandingAmount;
      final before = [await now('a'), await now('card_c')];
      await TransactionBalanceService.update(added: all);
      for (final (i, id) in ['a', 'card_c'].indexed) {
        final s = Statement.of(
          id,
          balance: await now(id),
          transactions: all,
          edits: const [],
          period: Period(PeriodUnit.year, DateTime(2026)),
        );
        expect(s.opening, before[i], reason: id);
      }
    });
  });

  test('notes when a balance is typed over', () async {
    await BalanceEdits.note('a', 0);
    await BalanceEdits.note('a', -250);
    await BalanceEdits.note('card_c', 10);
    expect([for (final e in await BalanceEdits.of('a')) e.change], [-250]);
  });

  testWidgets('the statement page shows the balance after each', (
    tester,
  ) async {
    final now = DateTime.now();
    await DataManager.saveTransactions([
      txn('Lunch', 100, now),
      txn('Refund', 40, now, type: 'income'),
      txn('Not mine', 7, now, from: 'b'),
    ]);
    await tester.pumpWidget(
      const MaterialApp(
        home: StatementScreen(accountId: 'a', currency: '₹'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('HDFC'), findsWidgets);
    expect(find.text('₹10,060.00'), findsOneWidget);
    expect(find.text('-₹100.00'), findsOneWidget);
    expect(find.text('+₹40.00'), findsOneWidget);
    expect(find.text('Not mine'), findsNothing);
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('BALANCE AT THE END'), findsOneWidget);
    expect(find.text('₹10,060.00'), findsNWidgets(2));
  });

  testWidgets('the search page finds, filters and clears', (tester) async {
    await DataManager.saveTransactions(all);
    await tester.pumpWidget(
      MaterialApp(
        home: TransactionSearchScreen(
          transactions: all,
          categories: const [],
          currency: '₹',
          onChanged: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Search all your transactions'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'visa');
    await tester.pumpAndSettle();
    expect(find.text('2 found · Spent ₹300'), findsOneWidget);

    await tester.tap(find.byTooltip('Filter transactions'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Transfer').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Up to'), '50');
    await tester.pumpAndSettle();
    expect(find.text('Show 0 transactions'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Up to'), '90');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show 1 transaction'));
    await tester.pumpAndSettle();
    expect(find.text('Up to ₹90'), findsOneWidget);
    expect(find.text('Bill'), findsOneWidget);
    expect(find.text('Shoes'), findsNothing);
    await tester.tap(find.byTooltip('Clear'));
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing found'), findsOneWidget);
  });
}
