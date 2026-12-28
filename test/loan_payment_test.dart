import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:spendwise/data/data_manager.dart';
import 'package:spendwise/models/models.dart';
import 'package:spendwise/screens/transactions/transactions_screens.dart';
import 'package:spendwise/services/transaction_balance_service.dart';
import 'package:spendwise/theme/app_theme.dart';

import 'loan_report_test.dart' show loan;

const emi = 21696.0;

Transaction pays(
  String id,
  double amount, {
  String type = 'transfer',
  bool extra = false,
}) => Transaction(
  id: id,
  description: id,
  amount: amount,
  category: 'Transfer',
  type: type,
  date: DateTime(2026, 12, 20),
  accountId: type == 'transfer' ? 'a' : 'loan_l',
  toAccountId: type == 'transfer' ? 'loan_l' : null,
  extraPayment: extra,
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    DataManager.setFirebaseMode(false);
    await DataManager.saveAccounts([
      Account(id: 'a', name: 'Bank', type: 'bank', balance: 500000),
    ]);
    await DataManager.saveLoans([loan()]);
  });

  Future<Loan> saved() async => (await DataManager.getLoans()).single;
  Future<double> bank() async =>
      (await DataManager.getAccounts()).single.balance;
  Future<void> update({Transaction? from, Transaction? to}) =>
      TransactionBalanceService.update(removed: [?from], added: [?to]);

  test('an EMI lowers the loan and moves the next date, and back', () async {
    for (final type in ['transfer', 'expense', 'income']) {
      final t = Transaction.fromJson(pays('t', emi, type: type).toJson());
      await update(to: t);
      var l = await saved();
      expect(l.principalLeft, closeTo(959536 * 1.00875 - emi, 0.01));
      expect(l.remainingAmount, l.principalLeft);
      expect(l.totalPaid, 86784 + emi);
      expect(l.nextDueDate, DateTime(2027, 2, 5));
      expect(l.nextEmiDate(DateTime(2026, 12, 28)), DateTime(2027, 2, 5));
      expect(l.paymentHistory.single.amount, emi);
      expect(await bank(), type == 'transfer' ? 500000 - emi : 500000);

      await update(from: t);
      l = await saved();
      expect(l.principalLeft, closeTo(959536, 0.01), reason: type);
      expect((l.totalPaid, l.paymentHistory.length), (86784, 0));
      expect(l.nextDueDate, DateTime(2027, 1, 5));
      expect(await bank(), 500000);
    }
  });

  test('an extra payment all comes off the loan, the date stays', () async {
    final t = Transaction.fromJson(pays('t', 50000, extra: true).toJson());
    expect(t.extraPayment, isTrue);
    await update(to: t);
    var l = await saved();
    expect(l.principalLeft, closeTo(909536, 0.01));
    expect(l.nextDueDate, DateTime(2027, 1, 5));

    // It was an EMI and a smaller one after all.
    final emiInstead = pays('t', emi);
    await update(from: t, to: emiInstead);
    l = await saved();
    expect(l.principalLeft, closeTo(959536 * 1.00875 - emi, 0.01));
    expect(l.nextDueDate, DateTime(2027, 2, 5));
    expect(l.paymentHistory.single.isExtra, isFalse);
  });

  test('halves of an EMI move the date once both are paid', () async {
    await update(to: pays('1', emi / 2));
    expect((await saved()).nextDueDate, DateTime(2027, 1, 5));
    await update(to: pays('2', emi / 2));
    expect((await saved()).nextDueDate, DateTime(2027, 2, 5));
    await update(to: pays('3', emi * 2));
    expect((await saved()).nextDueDate, DateTime(2027, 4, 5));
  });

  test('payments from before this are not counted twice', () async {
    // An expense on a loan used to leave it alone.
    final old = pays('old', emi, type: 'expense');
    await update(
      from: old,
      to: old.copyWith(description: 'New title'),
    );
    expect((await saved()).totalPaid, 86784);
    await update(from: old);
    expect((await saved()).totalPaid, 86784);
    // A transfer was counted, but not listed.
    final transfer = pays('was', emi);
    await update(
      from: transfer,
      to: transfer.copyWith(description: 'x'),
    );
    final l = await saved();
    expect((l.totalPaid, l.paymentHistory.length), (86784, 1));
  });

  test('a transfer from a loan does not pay it', () async {
    final t = pays('t', 100)
      ..accountId = 'loan_l'
      ..toAccountId = 'a';
    await update(to: t);
    expect((await saved()).totalPaid, 86784);
    await update(to: pays('u', 100)..accountId = 'loan_l');
    expect((await saved()).totalPaid, 86884);
  });

  testWidgets('choosing a loan fills in its EMI and can be extra', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 1200);
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: AddTransactionScreen(
          categories: await DataManager.getCategories(),
          currency: '₹',
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder what) async {
      await tester.tap(what);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    expect(find.text('Extra payment'), findsNothing);
    await tap(find.text('Transfer'));
    await tap(find.text('To Account / Card / Loan'));
    await tap(find.text('Personal').last);
    expect(find.widgetWithText(TextFormField, 'Personal EMI'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '21696'), findsOneWidget);
    expect(find.textContaining('moves the next EMI date'), findsOneWidget);
    await tap(find.byType(Switch));
    expect(find.textContaining('The next EMI date stays'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount'),
      '30000',
    );
    await tap(find.widgetWithText(ElevatedButton, 'Add Transaction'));

    final t = (await DataManager.getTransactions()).single;
    expect((t.paidLoanId, t.extraPayment), ('loan_l', true));
    final l = await saved();
    expect((l.principalPaid, l.paymentHistory.single.id), (79880, t.id));
    expect(l.nextDueDate, DateTime(2027, 1, 5));
  });
}
